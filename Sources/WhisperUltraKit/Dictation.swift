import AVFoundation
import Foundation
import Synchronization
#if os(iOS)
import os
#endif

/// Where the sound comes from. The microphone in the app; a file played in real time in the checks.
public protocol SoundSource: AnyObject {
    var onSound: ((UnsafeBufferPointer<Float>, Double) -> Void)? { get set }
    var deviceName: String { get }
    func start(_ wanted: [String], done: @escaping (Result<Double, Error>) -> Void)
    func stop()
    /// Lets go of a microphone that misbehaves; the next start opens it afresh.
    func renew()
    /// How long, in ms, it may take until the first sound arrives.
    var patience: Double { get }
}
public extension SoundSource {
    var patience: Double { 1800 }
    var deviceName: String { "Microphone" }
    func renew() {}
}
#if os(macOS)
extension Microphone: SoundSource {}
#endif

/// From key down to finished text. All state lives on `queue`; the model runs on the speech thread.
/// The key works again the moment it comes up: a new dictation can be recorded while the last one is still being worked out.
public final class Dictation: @unchecked Sendable {
    public struct Result: Sendable {
        public var text: String, seconds: Double, words: Int
        public var releasedAt: Double, readyAt: Double     // ms, like nowMs()
        public var reused: Bool, sound: [Float]
        public var heard: String?                          // all of it, when a self-correction took part of it back
        public var missing: String?                        // set when words at the end may be missing, and why
        public var recording: SoundBuffer? = nil           // the sound, when it is to be kept
        public var raw: [LiveTranscript.Word] = []         // as the model heard it, before `Polish`
        public var contextID: UUID?                        // links back to the ScreenContext captured at key down
        public var oneLine: String? = nil                  // the same without line breaks, when `text` holds a list
        public var others = 0.0                            // seconds left out, because somebody else said them
        public var whole: SoundBuffer? = nil               // then: everything that was recorded, to put it back
        public var loud = false                            // read from only the owner's voice, because of loud music or people
        public var said: Date? = nil                       // when it began
        public var soundIsKept = false                     // its sound went to `keepSound` meanwhile: delete it there once this text is safe
        public init(text: String, seconds: Double, words: Int, releasedAt: Double, readyAt: Double, reused: Bool, sound: [Float], heard: String? = nil,
                    missing: String? = nil, recording: SoundBuffer? = nil, raw: [LiveTranscript.Word] = [], contextID: UUID? = nil) {
            self.text = text; self.seconds = seconds; self.words = words; self.releasedAt = releasedAt; self.readyAt = readyAt; self.reused = reused; self.sound = sound
            self.heard = heard; self.missing = missing; self.recording = recording; self.raw = raw; self.contextID = contextID
        }
    }
    public enum Event: Sendable {
        case started(warm: Bool, sessionID: UUID), live(Double, String)     // microphone on, ms after the key press, device name
        case level(Float), words([LiveTranscript.Word]), locked, finishing
        case finished(Result), unsure(Result), nothingHeard(Result? = nil), cancelled, problem(String)
        case stranger(Result)                              // only somebody else spoke; the text holds what they said
        case drowned(Result?)                              // it is so loud that nothing of the owner could be heard; the text holds what was
        case wordless(Result, String)                      // comes just before `nothingHeard` or `problem`: a recording without text, and why
    }
    public struct About: Sendable {
        public var test: Bool                       // this one was the microphone test in Settings
        public var recording: Bool                  // a newer dictation is being recorded right now
        public var sessionID: UUID?                 // which dictation session this event belongs to
        public init(test: Bool, recording: Bool, sessionID: UUID?) { self.test = test; self.recording = recording; self.sessionID = sessionID }
    }
    /// The last pass, begun while the microphone still listens for a last sound. It counts only if nothing more was said.
    private final class Head: Sendable { let at: Int; let abort = Atomic<Bool>(false); init(at: Int) { self.at = at } }
    private final class Session: @unchecked Sendable {
        let id = UUID()
        let sound = SoundBuffer(), pressed: Double, said = Date(), test: Bool, raw: Bool
        let abort = Atomic<Bool>(false), ended = Atomic<Bool>(false)
        var transcript: LiveTranscript?             // speech thread only
        var locked = false, firstPress = true       // still the press that began it
        var busy = false, lastPass = 0.0, lastCount = 0
        var saidAll = false                         // it had been quiet for a while when the finger came down
        var released: Double?, quietSince: Double?, head: Head?, heardAnything = false, gotSound = false
        var noiseFloor: Float = 0, voicePeak: Float = 0
        var recentLevels: [Float] = [], levelFrames = 0
        var broken = 0.0                            // for so many ms it has not been quiet, inside a pause
        var talkedAt = -Double.infinity             // when the voice was last clearly there
        var isTalking: Bool { stamp - talkedAt < 300 }
        var midWord: Bool?                          // was the voice still there as the key came up?
        var crackled = false                        // this pause has a click in it
        var stamp = 0.0, delay = Double.infinity    // of the newest sound, and the shortest time any of it took to get here
        /// The Mac was stuck for a moment: what was said before the finger came up is still on its way.
        func isBehind(_ released: Double) -> Bool { gotSound && stamp + delay < released }
        var polish: Polish, language: String, among: [String], cleanMode: Bool
        var cutOff: String?                         // why it ended before the person did
        let kept = Atomic<Int>(0)                   // so much of its sound went to `keepSound`
        let isOut = Atomic<Bool>(false)             // its text, or that there is none, was told: its sound is not needed any more
        var keptAt = 0.0                            // when that was last looked at
        var openedAt: Double?                       // when its microphone was on
        var looked = 0.0                            // when the memory was looked at
        var contextID: UUID?, screen: [String] = [], own: [String] = []
        var follower: OwnVoice.Follower?
        var filter: VoiceFilter.Run?, filtered: LiveTranscript?     // where it is loud: only the owner's voice, and what is read from it
        var live = LongLive()                       // speech thread only
        /// Leaves out what is known to come from somebody else. Speech thread only; small changes at the edges are not worth another pass.
        func leaveOut(_ v: WhoSpeaks.Verdict) {
            let new = v.onlyOthers && released != nil ? [] : v.others, old = sound.muted
            guard new != old else { return }
            if SoundBuffer.apart(new, old) > 2400 { sound.muted = new }
        }
        init(pressed: Double, polish: Polish, language: String, among: [String], cleanMode: Bool, test: Bool, raw: Bool) {
            self.raw = raw; self.pressed = pressed; self.polish = polish; self.language = language; self.among = among; self.cleanMode = cleanMode; self.test = test
        }
        func updateFloorAndPeak() {
            guard !recentLevels.isEmpty else { return }
            let sorted = recentLevels.sorted()
            noiseFloor = sorted[sorted.count * 15 / 100]
            voicePeak = sorted[sorted.count * 92 / 100]
        }
    }
    /// Changed on the main thread while `queue` reads it.
    public var onEvent: ((Event, About) -> Void)? { get { eventLock.withLock { eventTo } } set { eventLock.withLock { eventTo = newValue } } }
    private let eventLock = NSLock()
    private var eventTo: ((Event, About) -> Void)?
    /// Gets the sound of what the model could not read, of everything said while it is not in memory yet, and of long dictations:
    /// the system may end a keyboard at any moment, and a Mac can be shut down.
    /// Set it before the first dictation.
    public var keepSound: KeptSounds?
    private let keeping = DispatchQueue(label: "whisper-ultra.keeping", qos: .userInitiated)

    private let queue = DispatchQueue(label: "whisper-ultra.dictation", qos: .userInteractive)
    private let engine: SpeechEngine, mic: SoundSource, voice: OwnVoice?
    private var settings: Settings, polish: Polish
    private var session: Session?                  // the one being recorded
    private var finishing: [Session] = []          // recorded, their text is on its way, oldest first
    private var timer: DispatchSourceTimer?
    private var micOff: DispatchWorkItem?
    private var before: [Float] = []               // the last 0.3 s while no dictation is running
    private var own: [String] = []                 // see `OwnWords`
    private var levelSent = 0.0, levelPeak: Float = 0
    private var micOn = false, isAway = false      // `isAway`: the Mac is locked or asleep, so the microphone stays off
    private var lostAt = -Double.infinity, warmedAt = -Double.infinity
    private var tapEndedAt = -Double.infinity, heldFrom: Double?
    static let doubleTap = 400.0
    /// Read by the keyboard thread: is Escape ours right now?
    public let isActive = Atomic<Bool>(false)

    public init(engine: SpeechEngine, mic: SoundSource, settings: Settings, voice: OwnVoice? = nil) {
        self.engine = engine; self.mic = mic; self.voice = voice; self.settings = settings; polish = Polish(settings: settings)
        mic.onSound = { [weak self] p, stamp in
            guard let self else { return }
            let x = Array(p)
            queue.async { self.heard(x, stamp) }
        }
    }
    public func update(_ s: Settings) {
        queue.async { [self] in
            let reconfigure = s.dictionary != settings.dictionary || s.language != settings.language
            let keepChanged = s.keepMicReady != settings.keepMicReady
            settings = s; polish = Polish(settings: s)
            if reconfigure { engine.thread.run { [engine] in engine.configure(s) } }
            if keepChanged, session == nil {
                if s.keepMicReady < 0 { startWarmIfNeeded() } else if micOn { rest() }
            }
        }
    }
    /// The names and unusual words this person says again and again.
    public func listen(for words: [String]) { queue.async { [self] in own = words } }
    /// When `keepMicReady < 0` ("Always"), keeps the microphone running with a rolling 0.4 s pre-roll even before the first press.
    public func keepWarmIfNeeded() {
        queue.async { [self] in
            if settings.keepMicReady < 0, session == nil { startWarmIfNeeded() }
        }
    }
    /// The screen is unlocked again: "Always ready" holds from now on.
    public func back() { queue.async { [self] in isAway = false; if settings.keepMicReady < 0, session == nil { startWarmIfNeeded() } } }
    private func startWarmIfNeeded() {
        guard !micOn, !isAway else { return }
        micOff?.cancel(); micOff = nil
        mic.start(settings.microphones) { [weak self] r in
            self?.queue.async { [weak self] in
                guard let self, case .success = r else { return }
                if isAway, session == nil { mic.stop() } else { micOn = true; if session == nil, settings.keepMicReady >= 0 { rest() } }     // switched off while it was starting
            }
        }
    }
    /// "Always ready", but it went away: tried once more, and not again and again with one that keeps failing.
    private func warmAgain() {
        guard settings.keepMicReady < 0, nowMs() - warmedAt > 10_000 else { return }
        warmedAt = nowMs()
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in if let self, settings.keepMicReady < 0, session == nil { startWarmIfNeeded() } }
    }
    /// Supplies on-screen vocabulary for a specific recording session (called from main thread right after `started`).
    public func applyContext(sessionID: UUID, extraTerms: [String]) {
        queue.async { [self] in
            guard let s = session, s.id == sessionID, !s.test, s.contextID == nil else { return }
            s.contextID = sessionID
            guard !extraTerms.isEmpty else { return }
            s.polish = Polish(settings: settings, extraTerms: extraTerms)
            s.screen = extraTerms
        }
    }
    private func emit(_ e: Event, _ s: Session?) { onEvent?(e, About(test: s?.test ?? false, recording: session != nil && session !== s, sessionID: s?.id)) }

    // MARK: The key

    public func keyDown(_ t: Double) {
        queue.async { [self] in
            #if os(macOS)
            // The second half of a double tap: neither ends what the first one began, nor begins anew what it ended.
            if let s = session, s.locked, !s.test, s.released == nil, t - s.pressed < Self.doubleTap { return }
            if t - tapEndedAt < Self.doubleTap {
                tapEndedAt = -.infinity
                guard settings.shortcutMode == .auto else { return }
                // Unless the key stays down: then somebody goes on talking.
                heldFrom = t
                queue.asyncAfter(deadline: .now() + settings.holdMs / 1000) { [self] in
                    guard heldFrom == t else { return }
                    heldFrom = nil
                    if let s = session { if s.released != nil { close(s) } else { return } }
                    begin(t, test: false)
                }
                return
            }
            #endif
            if let s = session {
                if s.test { end(s); emit(.cancelled, s) }                   // the key is for dictating, not for ending a test
                else if s.released != nil { close(s) }                      // pressed again at once: a new one starts
                else { if s.locked { finish(s, t); tapEndedAt = t }; return }
            }
            #if os(macOS)
            // Meant to end the one that has just ended by itself, because its microphone went away.
            if session == nil, t - lostAt < 700 { return }
            #endif
            begin(t, test: false)
            if settings.shortcutMode == .toggle { lock() }
        }
    }
    /// Only ever ends the one being recorded. A press of the key would begin a new one if it has just ended by itself.
    public func stop(_ t: Double) {
        queue.async { [self] in if let s = session, s.released == nil { finish(s, t) } }
    }
    public func keyUp(_ t: Double) {
        queue.async { [self] in
            heldFrom = nil
            guard let s = session, s.released == nil, !s.test else { return }
            s.firstPress = false
            if s.locked { return }
            if settings.shortcutMode == .auto, t - s.pressed < settings.holdMs { lock(); return }
            finish(s, t)
        }
    }
    /// Escape: takes back the one being recorded, or else the one whose text has not come yet.
    public func cancel() {
        queue.async { [self] in
            guard let s = session ?? finishing.last else { return }
            end(s); forget(s); emit(.cancelled, s)
        }
    }
    /// Another key came right after ours: the press was a shortcut such as ⌥E. A talk that was already running is never thrown away.
    public func wasShortcut() {
        queue.async { [self] in
            heldFrom = nil
            guard let s = session, s.firstPress, s.released == nil, !s.test else { return }
            end(s); forget(s); emit(.cancelled, s)
        }
    }
    /// The microphone was unplugged in the middle: use what was said until then.
    public func microphoneLost(_ name: String) {
        queue.async { [self] in
            micOn = false
            guard let s = session else { warmAgain(); return }
            Log.write("microphone: \(name) went away during a dictation")
            if s.released == nil {
                s.cutOff = later("The microphone was disconnected, so anything you said after that is missing.")
                if s.locked { lostAt = nowMs() }
                finish(s, nowMs())
            }
            close(s)
        }
    }
    /// Uses what was said until this moment, without listening for a last syllable: the iPhone's keyboard is being put away, or the Mac goes to sleep.
    /// `nothing` comes when no text is on its way any more: it has been reported already, or there was none.
    public func finishNow(_ t: Double = nowMs(), nothing: (@Sendable () -> Void)? = nil) {
        queue.async { [self] in
            if let s = session {
                if s.released == nil { finish(s, t) }
                close(s)
            } else if finishing.isEmpty { nothing?() }
            // Nobody is there for another try.
            guard session == nil else { return }
            #if os(macOS)
            isAway = settings.keepMicReady < 0
            // `micOff` stays: one that was just being turned on may say so only after this.
            mic.stop(); micOn = false; before = []
            #else
            // The keyboard turns its microphone off itself, and may have given it to a newer dictation.
            micOff?.cancel(); micOff = nil
            #endif
        }
    }
    /// For the checks: the model takes this long, in s, before anything else is read.
    public func engineIsBusy(for s: Double) { engine.thread.run { usleep(UInt32(s * 1e6)) } }
    private func lock() { if let s = session { s.locked = true; emit(.locked, s) } }

    public func startTest() { queue.async { [self] in if session == nil { begin(nowMs(), test: true); lock() } } }
    public func finishTest() { queue.async { [self] in if let s = session, s.test, s.released == nil { finish(s, nowMs()) } } }
    public func cancelTest() { queue.async { [self] in if let s = session ?? finishing.last, s.test { end(s); emit(.cancelled, s) } } }

    // MARK: Recording

    private func begin(_ t: Double, test: Bool) {
        if settings.smartEdits || settings.lists { DispatchQueue.global(qos: .utility).async { Tidy.shared.open() } }
        let s = Session(pressed: t, polish: polish, language: settings.language, among: settings.among, cleanMode: settings.removeFillers, test: test, raw: settings.rawAudio)
        s.own = own
        session = s; isAway = false
        isActive.store(true, ordering: .relaxed)
        micOff?.cancel(); micOff = nil
        let warm = micOn
        if warm {
            s.sound.append(before)
            // Seed the ambient noise floor from the rolling pre-roll so café silence detection works from the first word.
            var idx = 0
            while idx + 160 <= before.count {
                let rms = before[idx..<(idx + 160)].withUnsafeBufferPointer { Loudness.rms($0.baseAddress!, $0.count) }
                s.recentLevels.append(rms)
                idx += 160
            }
            s.updateFloorAndPeak()
        }
        before = []
        emit(.started(warm: warm, sessionID: s.id), s)
        let set = settings
        if !set.rawAudio {
            if set.onlyMyVoice { voice?.wake(); s.follower = voice?.follow(s.sound); if s.follower != nil { s.filter = voice?.filter.run(s.sound) } }
            engine.thread.run { [self] in
                // Wakes a sleeping model and the Neural Engine while the first word is being said.
                if engine.recognizer == nil {
                    if SpeechEngine.isDownloaded(set.model) { engine.load(set) }
                    #if os(iOS)
                    // There is no Try Again in a keyboard, and somebody is talking already.
                    if engine.recognizer == nil, !s.ended.load(ordering: .relaxed), SpeechEngine.isDownloaded(set.model) { engine.load(set) }
                    #endif
                }
                else { engine.warm(aborted: { s.abort.load(ordering: .relaxed) }) }
                guard engine.recognizer == nil else { return }
                // Said at once, not after the person has spoken.
                let why = notReady
                queue.async { [self] in
                    guard !s.ended.load(ordering: .relaxed) else { return }
                    end(s)
                    let r = result(s, "", 0)
                    if r.recording != nil { emit(.wordless(r, later("The speech model was not ready")), s) }
                    guard keepSound != nil else { emit(.problem(why), s); return }
                    keeping.async { [self] in putAside(s, over: true); queue.async { [self] in emit(.problem(why), s) } }
                }
            }
        }
        mic.start(settings.microphones) { [weak self] r in
            self?.queue.async {
                guard let self else { return }
                switch r {
                case .success:
                    // The screen was locked, or the keyboard put away, while it was still opening.
                    if self.isAway, self.session == nil { self.mic.stop(); return }
                    self.micOn = true; s.openedAt = nowMs()
                case .failure(let e):
                    self.micOn = false
                    Log.write("microphone: \(e.localizedDescription)")
                    guard self.session == nil || self.session === s else { return }
                    self.end(s)
                    self.emit(.problem(e.localizedDescription), s)
                }
            }
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.05, repeating: 0.05, leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in self?.tick(s) }
        timer.resume()
        self.timer = timer
    }
    private var notReady: String {
        switch engine.state {
        case .failed(let why): why
        case .downloading(let p): L("The speech model is still downloading ({1}%). Try again when it is done.", Int(p * 100))
        default: later("The speech model is not ready yet. Try again in a moment.")
        }
    }

    private func heard(_ x: [Float], _ stamp: Double) {
        guard let s = session else {
            before.append(contentsOf: x)
            if before.count > 6400 { before.removeFirst(before.count - 6400) }
            return
        }
        s.sound.append(x)
        let level = x.withUnsafeBufferPointer { Loudness.rms($0.baseAddress!, $0.count) }
        if !s.gotSound { s.gotSound = true; emit(.live(nowMs() - s.pressed, mic.deviceName), s) }
        if level > 1e-7 { s.heardAnything = true }
        s.stamp = stamp; s.delay = min(s.delay, max(0, nowMs() - stamp))
        levelPeak = max(levelPeak, level)
        s.recentLevels.append(level)
        if s.recentLevels.count > 250 { s.recentLevels.removeFirst(s.recentLevels.count - 250) }
        s.levelFrames += 1
        if s.levelFrames % 8 == 0 || s.recentLevels.count <= 10 { s.updateFloorAndPeak() }
        let now = nowMs()
        if now - levelSent > 33 {
            emit(.level(max(0, min(1, (20 * log10(max(levelPeak, 1e-7)) + 68) / 48))), s)
            levelSent = now; levelPeak = 0
        }
        // Floor-adaptive quiet detection: works in quiet rooms, whispers, AND loud cafés without burning the cap on ambient noise.
        // Only the last 2.5 s count: a cup that clinked, or a loud first word, must not make a whispered ending look like silence.
        let still = level <= Self.quietLevel(floor: s.noiseFloor, voice: s.voicePeak)
        if still { s.broken = 0; if s.quietSince == nil { s.quietSince = stamp; s.crackled = false } }
        else {
            // The click of the key, or one crackle, does not end a pause. A last “t” lasts longer, or is louder.
            s.broken += Double(x.count) / 16
            s.crackled = true
            if s.midWord == true || s.broken > 15 || level > s.noiseFloor + (s.voicePeak - s.noiseFloor) * 0.45 { s.quietSince = nil }
        }
        let quiet = s.quietSince != nil
        // 12 dB above the room: a voice, and not a noise that comes and goes.
        if s.voicePeak > s.noiseFloor * 4 {
            let last = s.recentLevels.suffix(6), now = (last.reduce(0) { $0 + $1 * $1 } / Float(last.count)).squareRoot()
            if now > s.noiseFloor + (s.voicePeak - s.noiseFloor) * 0.35 { s.talkedAt = stamp }
        }
        // Said just before the finger came down, and only here now: there is more to listen to after all.
        if s.saidAll, !quiet, let r = s.released, stamp < r - 20 { s.saidAll = false; s.head?.abort.store(true, ordering: .relaxed); s.head = nil }
        if let r = s.released, s.saidAll {
            // What comes now is the finger on the phone. Only the sound that was still on its way is waited for.
            if stamp - r >= 90 { close(s) }
        } else if let r = s.released {
            let quietFor = s.quietSince.map { stamp - $0 } ?? 0
            if !quiet { s.head?.abort.store(true, ordering: .relaxed); s.head = nil }
            else if s.head == nil, quietFor >= 50 { startHead(s) }
            if s.midWord == nil { s.midWord = stamp - s.talkedAt <= 80 }
            if Self.isOver(since: stamp - r, quiet: still ? quietFor : 0, talking: s.isTalking, pause: s.midWord == true ? 250 : s.crackled ? 200 : 140) { close(s) }
        }
    }
    /// How long to listen after the key came up. The tongue closes for up to 120 ms before a final "t" or "k", so a short
    /// quiet moment is not yet the end; after a real pause nothing more is coming.
    /// `talking`: the voice was there a moment ago, so the finger was faster than the sentence. The last words are heard, too.
    /// `pause`: the quiet that ends it. Longer in the middle of a word, where a gap between two words is no end.
    public static func isOver(since: Double, quiet: Double, talking: Bool = false, pause: Double = 140) -> Bool {
        since >= (talking ? longest : 350) || (since >= 120 && quiet >= pause) || (since >= 40 && quiet >= 300)
    }
    static let longest = 1200.0
    /// Reads the text while the last moments are still being listened to, so the longer listening costs almost no time.
    private func startHead(_ s: Session) {
        guard settings.model.isCohere, SpeechEngine.supportsStreaming(for: settings.model), !settings.rawAudio, engine.hears.load(ordering: .relaxed), s.sound.count > 0 else { return }
        let h = Head(at: s.sound.count), set = settings, screen = s.screen
        s.head = h
        engine.thread.run { [self] in
            func over() -> Bool { h.abort.load(ordering: .relaxed) || s.ended.load(ordering: .relaxed) }
            guard !over() else { return }
            let clean = s.filter?.finish(to: h.at, aborted: over) == true
            guard !over(), let t = transcript(s, set, screen, clean: clean) else { return }
            // With somebody else around, the last word on who said what is worth waiting for: another pass would take longer.
            if t !== s.filtered, let f = s.follower { s.leaveOut(s.sound.muted.isEmpty ? f.verdict : f.final()) }
            _ = try? t.pass(to: h.at, final: true, aborted: over)
        }
    }

    /// Up to this loudness it is quiet: a little above the room, and well below the voice.
    public static func quietLevel(floor: Float, voice: Float) -> Float {
        max(0.0005, floor * 1.4, floor + max(0, voice - floor) * 0.18)
    }

    private func tick(_ s: Session) {
        guard session === s else { return }
        let now = nowMs()
        if let r = s.released { if now - r > (s.isBehind(r) ? 2000 : s.isTalking ? Self.longest + 150 : 500) { close(s) }; return }
        // Some headsets take seconds to open. Closing them just then would mean that they never work.
        if !s.heardAnything, now - (s.openedAt ?? s.pressed + Self.opening) > mic.patience {
            Log.write("microphone: silent, no signal at all for \(mic.patience / 1000) s")
            mic.renew(); micOn = false                  // the next try opens it afresh
            end(s)
            #if os(iOS)
            emit(.problem("The microphone is not sending any sound"), s)
            #else
            emit(.problem(later("The microphone is not sending any sound. Check that it isn't muted, and that Whisper Ultra may use it in System Settings → Privacy & Security → Microphone.")), s)
            #endif
            return
        }
        #if os(iOS)
        // iOS ends a keyboard that takes too much memory, and everything said would be gone with it.
        if now - s.looked > 1000 {
            s.looked = now
            if Self.isFull(seconds: Double(s.sound.count) / 16_000, left: os_proc_available_memory()) {
                Log.write(String(format: "dictation: ended by itself after %.0f s, the memory is nearly full", Double(s.sound.count) / 16_000))
                s.cutOff = "That was very long, so it was typed up to here"
                finish(s, now); return
            }
        }
        #endif
        // Nothing may be lost with it. While the model works a short one is text before it could be missed, except in a keyboard, which iOS may end at any moment.
        let hears = engine.hears.load(ordering: .relaxed)
        if keepSound != nil, now - s.keptAt > (hears ? Self.pace : 3000), s.sound.count > (hears ? Self.long : 32_000) {
            s.keptAt = now; keeping.async { [self] in putAside(s) }
        }
        s.follower?.look(to: s.sound.count, new: 24_000)
        s.filter?.follow(to: s.sound.count)
        guard settings.streaming, let interval = SpeechEngine.streamingInterval(for: settings.model), !settings.rawAudio, !s.busy, engine.hears.load(ordering: .relaxed), now - s.lastPass >= interval else { return }
        let n = s.sound.count
        guard n >= 6400, n - s.lastCount >= 2400 else { return }
        s.busy = true; s.lastPass = now; s.lastCount = n
        let pol = s.polish, set = settings, screen = s.screen
        engine.thread.run { [self] in
            defer { queue.async { s.busy = false } }
            let clean = s.filter?.isOn == true, end = clean ? s.filter!.clean.count : n
            guard end >= 6400 else { return }
            if !clean, let v = s.follower?.verdict { s.leaveOut(v) }
            guard let t = transcript(s, set, screen, clean: clean), let words = try? t.pass(to: end, final: false, aborted: { s.abort.load(ordering: .relaxed) }) else { return }
            engine.markUsed()
            let shown = s.live.shown(words, pol)
            queue.async { [self] in if session === s, s.released == nil { emit(.words(shown), s) } }
        }
    }
    /// Too little memory left (bytes) to go on. Not in the first minute, when the model may still be loading. 0 means that iOS does not say.
    public static func isFull(seconds: Double, left: Int) -> Bool { seconds > 60 && left > 0 && left < 30 << 20 }
    /// What is read: the recording, or only the owner's voice in it.
    private func transcript(_ s: Session, _ set: Settings, _ screen: [String], clean: Bool) -> LiveTranscript? {
        if clean, let f = s.filter {
            if s.filtered == nil, let r = engine.recognizer {
                s.filtered = LiveTranscript(recognizer: r, sound: f.clean, language: s.language, among: s.among, cleanMode: s.cleanMode)
            }
            // Hardly anything of the owner, which is known at the end: the recording itself would only make a guess about the noise sound surer.
            s.filtered?.original = f.share < VoiceFilter.verySoft ? nil : s.sound
            s.filtered?.hints = engine.hints(set, screen: screen, own: s.own)
            return s.filtered
        }
        if s.transcript == nil, let r = engine.recognizer {
            s.transcript = LiveTranscript(recognizer: r, sound: s.sound, language: s.language, among: s.among, cleanMode: s.cleanMode)
        }
        s.transcript?.hints = engine.hints(set, screen: screen, own: s.own)
        return s.transcript
    }

    // MARK: The end

    /// The key came up. The last syllable is still being recorded.
    private func finish(_ s: Session, _ t: Double) {
        s.released = t
        s.updateFloorAndPeak()
        s.abort.store(true, ordering: .relaxed)    // a preview still running is out of date now
        emit(.finishing, s)
        s.follower?.look(to: s.sound.count, new: 0)
        #if os(iOS)
        s.saidAll = s.quietSince.map { t - $0 >= 250 } ?? false
        if s.saidAll { startHead(s) }
        #endif
        if s.sound.count == 0, t - s.pressed < 120 { end(s); emit(.cancelled, s) }
    }
    /// The recording is complete: work out the text, and leave the key free for the next one.
    private func close(_ s: Session) {
        guard session === s else { return }
        session = nil; finishing.append(s)
        rest()
        // Nobody knows how long the model will still take. What was said is safe from here on.
        if keepSound != nil, Self.pace < 10_000 || !engine.hears.load(ordering: .relaxed) || s.sound.count > Self.long { keeping.async { [self] in putAside(s) } }
        let released = s.released ?? nowMs(), closed = nowMs(), set = settings, cutOff = s.cutOff
        let pol = s.polish, ctxID = s.contextID, screen = s.screen, head = s.head
        let known = Set(set.dictionary.flatMap { [$0.term] + $0.aliases }
            .flatMap { $0.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) })
        engine.thread.run { [self] in
            guard !s.ended.load(ordering: .relaxed) else { return }
            let n = s.sound.count, seconds = Double(n) / 16_000
            let keep = set.keepRecordings && !set.rawAudio && !s.test && seconds >= VoiceStore.shortest && s.heardAnything
            /// `half`: the text is not all of it, so its sound waits for another try.
            func deliver(_ e: Event, wordless why: String? = nil, others: Double = 0, half: Bool = false) {
                var e = e
                if keepSound != nil { keeping.sync {
                    if half { putAside(s, over: true) }
                    s.isOut.store(true, ordering: .relaxed)
                    let there = !half && s.kept.load(ordering: .relaxed) > 0
                    func marked(_ r: Result) -> Result { var r = r; r.said = s.said; r.soundIsKept = there; return r }
                    switch e {
                    case .finished(let r): e = .finished(marked(r))
                    case .unsure(let r): e = .unsure(marked(r))
                    case .nothingHeard(let r?): e = .nothingHeard(marked(r))
                    case .stranger(let r): e = .stranger(marked(r))
                    case .drowned(let r?): e = .drowned(marked(r))
                    default: if there { keepSound?.delete(s.said) }         // there is nothing in it to read
                    }
                } }
                queue.async { [self] in
                    guard !s.ended.load(ordering: .relaxed) else { return }
                    end(s)
                    if let why, keep {
                        var r = Result(text: "", seconds: seconds, words: 0, releasedAt: released, readyAt: nowMs(), reused: false, sound: [], recording: s.sound, contextID: ctxID)
                        if others > 0 { r.others = others; r.whole = s.sound }
                        emit(.wordless(r, why), s)
                    }
                    emit(e, s)
                }
            }
            var missing = cutOff, half = false
            if n == 0 { deliver(missing.map { .problem($0) } ?? .nothingHeard()); return }
            if set.rawAudio {
                let ready = nowMs()
                let r = Result(text: "", seconds: seconds, words: 0, releasedAt: released, readyAt: ready, reused: false, sound: s.sound.copy(0, n, whole: true), heard: nil, missing: missing, contextID: ctxID)
                deliver(.finished(r))
                return
            }
            // Read while still listening, and nothing was said since: then the filter has all it needs, too.
            let early = head.map { !$0.abort.load(ordering: .relaxed) && s.filter?.isOn == true && s.filtered?.isRead(to: $0.at) == true } == true
            let clean = early || s.filter?.finish(to: n) == true
            if engine.recognizer == nil, engine.state == .asleep || engine.state == .missing, SpeechEngine.isDownloaded(set.model) { engine.load(set) }
            guard let t = transcript(s, set, screen, clean: clean) else { deliver(.problem(notReady), wordless: later("The speech model was not ready"), half: true); return }
            let verdict = clean ? nil : s.follower?.final()         // the filter has left out everybody else already
            if let verdict { s.leaveOut(verdict) }
            let start = nowMs(), reused = head.map { t.isRead(to: $0.at) && !$0.abort.load(ordering: .relaxed) } == true || t.isComplete(at: n)
            var words = t.words
            if !reused {
                do { words = try t.pass(to: n, final: true); engine.markUsed() } catch {
                    Log.write("dictation: the last pass failed (\(error)), \(words.count) words from the preview")
                    if words.isEmpty { deliver(.problem(later("Something went wrong while listening. Please say it again.")), wordless: later("Something went wrong"), half: true); return }
                    half = true
                    missing = missing ?? later("Something went wrong at the end, so the last words may be missing.")
                }
            }
            // It is loud and the owner is hardly in it: whatever was read is a song or somebody else.
            let share = clean ? s.filter!.share : 0
            let sure = words.isEmpty ? 0 : words.reduce(0) { $0 + $1.confidence } / Float(words.count)
            let drowned = clean && VoiceFilter.isDrowned(share: share, spoken: s.filter!.spoken, words: words.count, sure: sure)
            var others = s.sound.muted.isEmpty ? 0 : verdict?.otherSeconds ?? 0
            if let verdict, verdict.onlyOthers { others = verdict.otherSeconds }
            var unsure = set.silenceFilter && LiveTranscript.isNoise(words, language: set.language, among: set.among, known: known)
            // Under loud music the model guesses. What it is not sure of is mostly wrong there, and better shown than typed.
            if set.silenceFilter, clean, VoiceFilter.isTooUnsure(share: share, sure: sure) { unsure = true }
            // Nothing of the owner is left: then all of it is shown, but not typed.
            let nobody = verdict?.onlyOthers == true || (others >= 1 && (words.isEmpty || unsure))
            if nobody, !s.sound.muted.isEmpty { s.sound.muted = []; if let all = try? t.pass(to: n, final: true) { words = all; unsure = false } }
            let polished = pol.run(words, last: true)
            let plain = Polish.text(polished), list = pol.list(polished), text = list ?? plain, heard = pol.takenBack(words)
            let ready = nowMs()
            Log.write(String(format: "dictation: %.1f s, %d words%@, key up → text %.0f ms (last syllable %.0f, waiting %.0f, last pass %.0f%@), %d previews",
                             seconds, words.count, unsure ? " (too unsure to type)" : "", ready - released, closed - released, start - closed, ready - start, reused ? ", read while still listening" : "", t.passes))
            if clean, let f = s.filter {
                Log.write(String(format: "filter: loud here, %.1f s of the own voice (%.0f dB of the sound), the end took %.0f ms%@", f.spoken, share, f.took, drowned ? ", too little to type it" : ""))
                if drowned {
                    var r = Result(text: text, seconds: seconds, words: words.count, releasedAt: released, readyAt: ready, reused: false, sound: [], missing: missing, recording: keep ? s.sound : nil, raw: words, contextID: ctxID)
                    r.loud = true; r.others = seconds; r.whole = s.sound
                    deliver(.drowned(text.isEmpty ? nil : r), wordless: text.isEmpty ? later("Too loud to hear you") : nil, others: seconds, half: half); return
                }
            }
            if others > 0 { Log.write(String(format: "voice: %.1f s of somebody else left out (last look %.0f ms)%@", others, s.follower?.took ?? 0, nobody ? ", nothing else was said" : "")) }
            if nobody {
                var r = Result(text: text, seconds: seconds, words: words.count, releasedAt: released, readyAt: ready, reused: false, sound: [], missing: missing, recording: keep ? s.sound : nil, raw: words, contextID: ctxID)
                r.others = others; r.whole = s.sound
                deliver(text.isEmpty ? .nothingHeard() : .stranger(r), wordless: text.isEmpty ? later("No words heard") : nil, half: half); return
            }
            if text.isEmpty {
                if let missing { deliver(.problem(missing), wordless: later("The microphone was disconnected"), half: half); return }
                let cleared = heard.map { Result(text: $0, seconds: seconds, words: words.count, releasedAt: released, readyAt: ready, reused: reused, sound: [], heard: nil, missing: nil, recording: keep ? s.sound : nil, raw: words, contextID: ctxID) }
                deliver(.nothingHeard(cleared), wordless: cleared == nil ? later("No words heard") : nil)
                return
            }
            var r = Result(text: text, seconds: seconds, words: words.count, releasedAt: released, readyAt: ready, reused: reused, sound: [], heard: heard, missing: missing, recording: keep ? s.sound : nil, raw: words, contextID: ctxID)
            if list != nil { r.oneLine = plain }
            r.loud = clean
            if others > 0 { r.others = others; r.whole = s.sound }
            if !unsure, !s.test { s.follower?.learn(from: s.id) }
            deliver(unsure ? .unsure(r) : .finished(r), half: half)
        }
    }
    /// Reads a recording again, with everybody in it. `done` comes on the speech thread; nil when that is not possible now.
    public func readWhole(_ sound: [Float], done: @escaping @Sendable (String?) -> Void) {
        queue.async { [self] in
            let set = settings, pol = polish, own = own
            engine.thread.run { [self] in
                if engine.recognizer == nil, SpeechEngine.isDownloaded(set.model) { engine.load(set) }
                guard let r = engine.recognizer else { done(nil); return }
                let b = SoundBuffer(); b.append(sound)
                let t = LiveTranscript(recognizer: r, sound: b, language: set.language, among: set.among, cleanMode: set.removeFillers, hints: engine.hints(set, own: own))
                // Somebody who starts to talk does not wait for this.
                guard let words = try? t.pass(to: b.count, final: true, aborted: { self.isActive.load(ordering: .relaxed) }) else { done(nil); return }
                engine.markUsed()
                let p = pol.run(words, last: true)
                done(pol.list(p) ?? Polish.text(p))
            }
        }
    }
    /// Only on `keeping`. `over`: this dictation cannot turn it into text any more, so the next one may.
    private func putAside(_ s: Session, over: Bool = false) {
        guard let keepSound, !s.test, !s.raw, s.heardAnything, over || !s.isOut.load(ordering: .relaxed) else { return }
        let n = s.sound.count
        if n > s.kept.load(ordering: .relaxed), keepSound.keep(s.sound, date: s.said, busy: true) { s.kept.store(n, ordering: .relaxed) }
        if over { keepSound.release(s.said) }
    }
    /// Taken back by hand: then its sound goes, too.
    private func forget(_ s: Session) { if keepSound != nil, !s.test { keeping.async { [self] in s.isOut.store(true, ordering: .relaxed); keepSound?.delete(s.said) } } }
    /// So much, in samples, may be lost at the most when the app is ended in the middle of it. Every `pace` ms the rest is added.
    #if os(iOS)
    private static let long = 2 * 16_000, pace = 2000.0, opening = 0.0
    #else
    private static let long = 20 * 16_000, pace = 10_000.0, opening = 5000.0
    #endif
    /// The app is told to quit: whatever has no text yet can be read at the next start. Wait for it with `keptNow`.
    public func keepUnfinished() {
        queue.async { [self] in for s in finishing + [session].compactMap({ $0 }) { keeping.async { [self] in putAside(s) } } }
    }
    public func keptNow() { queue.sync {}; keeping.sync {} }
    /// What there is of one that ended without its text. With its sound, if recordings are kept.
    private func result(_ s: Session, _ text: String, _ words: Int) -> Result {
        let seconds = Double(s.sound.count) / 16_000, now = nowMs()
        let keep = settings.keepRecordings && !settings.rawAudio && !s.test && seconds >= VoiceStore.shortest && s.heardAnything
        return Result(text: text, seconds: seconds, words: words, releasedAt: s.released ?? now, readyAt: now, reused: false, sound: [], recording: keep ? s.sound : nil, contextID: s.contextID)
    }
    /// Reads what `keepSound` got, now that the model works, oldest first. All of this on the speech thread: `each` says whether the text is safe, then
    /// the recording is deleted. A few minutes at a time, so that it fits into memory next to the model.
    public func readKept(_ kept: KeptSounds, aborted: @escaping @Sendable () -> Bool, each: @escaping @Sendable (Result, Date, _ unsure: Bool) -> Bool, done: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            let set = settings, pol = polish, own = own
            engine.thread.run { [self] in
                defer { done() }
                guard let r = engine.recognizer else { return }
                while !aborted() {
                    #if os(iOS)
                    let left = os_proc_available_memory()
                    if left > 0, left < 45 << 20 { Log.write("kept: not enough memory to read what was kept (\(left >> 20) MB)"); return }
                    let minutes = left > 0 && left < 100 << 20 ? 1 : 4
                    #else
                    let minutes = 4
                    #endif
                    guard let one = kept.begin() else { return }
                    do {
                        var words: [LiveTranscript.Word] = [], at = 0
                        let n = KeptSounds.count(one), part = minutes * 60 * 16_000
                        while at < n {
                            let b = try KeptSounds.read(one, at, min(n, at + part)), end = at + b.count < n ? KeptSounds.cut(b) : b.count
                            guard end > 0 else { break }
                            let t = LiveTranscript(recognizer: r, sound: b, language: set.language, among: set.among, cleanMode: set.removeFillers, hints: engine.hints(set, own: own)), from = Double(at) / 16_000
                            words += try t.pass(to: end, final: true, aborted: aborted).map { .init(text: $0.text, start: $0.start + from, end: $0.end + from, confidence: $0.confidence) }
                            at += end
                        }
                        engine.markUsed()
                        // The app may have been ended by the clean-up the first time: this time it is typed the way it was said.
                        let asSaid = one.tried > 1
                        let p = asSaid ? words : pol.run(words, last: true), plain = Polish.text(p), list = asSaid ? nil : pol.list(p), now = nowMs()
                        Log.write(String(format: "kept: read %.1f s of sound, %d words", Double(n) / 16_000, words.count))
                        var x = Result(text: list ?? plain, seconds: Double(n) / 16_000, words: words.count, releasedAt: now, readyAt: now, reused: false, sound: [], heard: asSaid ? nil : pol.takenBack(words))
                        if list != nil { x.oneLine = plain }
                        let known = Set(set.dictionary.flatMap { [$0.term] + $0.aliases }.flatMap { $0.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) })
                        var unsure = set.silenceFilter && LiveTranscript.isNoise(words, language: set.language, among: set.among, known: known)
                        if x.text.isEmpty, let all = x.heard { x.text = all; x.heard = nil; unsure = true }      // all of it was taken back out loud
                        x.said = one.date
                        // No space for the text: the sound stays, and that was not its fault.
                        if x.text.isEmpty || each(x, one.date, unsure) { kept.delete(one) } else { kept.putBack(one); return }
                    } catch {
                        if aborted() { kept.putBack(one) } else { Log.write("kept: could not be read (\(error))") }
                        return
                    }
                }
            }
        }
    }
    private func end(_ s: Session) {
        s.abort.store(true, ordering: .relaxed); s.ended.store(true, ordering: .relaxed)
        finishing.removeAll { $0 === s }
        if session === s { session = nil; rest() }
        isActive.store(session != nil || !finishing.isEmpty, ordering: .relaxed)
    }
    /// Nothing is being recorded. The microphone stays on for a little while, so that the next dictation starts at once.
    private func rest() {
        timer?.cancel(); timer = nil
        micOff?.cancel(); micOff = nil
        // keepMicReady < 0 means "Always": keep the microphone running with a rolling 0.4 s pre-roll.
        guard settings.keepMicReady >= 0 else { if !micOn { warmAgain() }; return }
        let off = DispatchWorkItem { [weak self] in
            guard let self, session == nil else { return }
            mic.stop(); micOn = false; before = []
        }
        micOff = off
        queue.asyncAfter(deadline: .now() + settings.keepMicReady, execute: off)
    }
}
