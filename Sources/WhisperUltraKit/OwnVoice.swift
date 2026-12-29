import Foundation

/// Knows the owner's voice. Listens along with every dictation, finds what somebody else said, and gets to know the voice better each time.
/// Everything here runs on a thread of its own, next to the speech model, so the text doesn't have to wait for it.
public final class OwnVoice: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case off, downloading, failed(String)
        case learning(Double)               // 0…1, everybody is typed until then
        case knows(Int)                     // from so many dictations
    }
    public static let file = Settings.folder.appendingPathComponent("voice-profile.json")

    let thread = SpeechThread(name: "whisper-ultra.voices")
    /// Takes over where it is loud.
    public let filter = VoiceFilter()
    // Only on `thread`:
    private var ear: VoiceEar?
    private(set) var profile = VoiceProfile()
    private var profileRead = false, broken = false

    private let lock = NSLock()
    private var _state = State.off, _on = false, getting = false, _remembers = false, _filterMissing = false, fetching = false, _hasSample = false
    public private(set) var state: State {
        get { lock.withLock { _state } }
        set { if lock.withLock({ let new = _state != newValue; _state = newValue; return new }) { onState?(newValue) } }
    }
    public var isOn: Bool { lock.withLock { _on } }
    public var onState: ((State) -> Void)? { get { lock.withLock { stateTo } } set { lock.withLock { stateTo = newValue } } }
    /// These are changed on the main thread while `thread` calls them.
    private var stateTo: ((State) -> Void)?
    /// Something about a voice is stored, so there is something to forget. Also while it's switched off.
    public private(set) var remembers: Bool {
        get { lock.withLock { _remembers } }
        set { if lock.withLock({ let new = _remembers != newValue; _remembers = newValue; return new }) { onRemembers?(newValue) } }
    }
    public var onRemembers: ((Bool) -> Void)? { get { lock.withLock { remembersTo } } set { lock.withLock { remembersTo = newValue } } }
    private var remembersTo: ((Bool) -> Void)?

    /// The part for loud places could not be downloaded.
    public private(set) var filterMissing: Bool {
        get { lock.withLock { _filterMissing } }
        set { if lock.withLock({ let new = _filterMissing != newValue; _filterMissing = newValue; return new }) { onFilterMissing?(newValue) } }
    }
    public var onFilterMissing: ((Bool) -> Void)? { get { lock.withLock { filterMissingTo } } set { lock.withLock { filterMissingTo = newValue } } }
    private var filterMissingTo: ((Bool) -> Void)?
    /// A few clear seconds of the voice are kept, so it can be picked out of loud music.
    public private(set) var hasSample: Bool {
        get { lock.withLock { _hasSample } }
        set { if lock.withLock({ let new = _hasSample != newValue; _hasSample = newValue; return new }) { onSample?(newValue) } }
    }
    public var onSample: ((Bool) -> Void)?

    public init() { filter.sampled = { [weak self] in self?.hasSample = $0 } }

    // MARK: On and off

    /// Switched on or off, at the start and in Settings. Gets the small model (13 MB) the first time. `then` runs once the voice can be learned.
    public func set(_ on: Bool, then: @escaping @Sendable () -> Void = {}) {
        let start = lock.withLock { () -> Bool in
            _on = on
            guard on, !getting else { return false }
            getting = true; return true
        }
        guard on else { state = .off; unload(); thread.run { [self] in readProfile() }; return }
        guard start else { if !VoiceEar.isDownloaded { state = .downloading }; return }       // off and on again while it is being fetched
        Task.detached(priority: .utility) { [self] in
            if !VoiceEar.isDownloaded {
                state = .downloading
                do { try await VoiceEar.download(); Log.write("voice: model downloaded") } catch {
                    lock.withLock { getting = false }
                    Log.write("voice: download failed (\(error))")
                    if isOn { state = .failed(later("The voice model could not be downloaded, so everybody is typed for now. Check the internet connection.")) }
                    return
                }
            }
            lock.withLock { getting = false }
            thread.run { [self] in
                let again = broken
                broken = false; readProfile()
                if again { _ = ready(); ear = nil }             // "Try again" says at once whether it works
                show(); then()
            }
            // The larger part, for loud places. Everything else works without it.
            guard !Isolator.isDownloaded, lock.withLock({ let free = !fetching; fetching = true; return free }) else { return }
            defer { lock.withLock { fetching = false } }
            do { try await Isolator.download(); VoiceFilter.warmUp(); filterMissing = false; Log.write("filter: model downloaded") } catch {
                filterMissing = true; Log.write("filter: download failed (\(error))")
            }
        }
    }
    /// Loads the model while the first word is being said. It takes about 0.1 s and 22 MB.
    func wake() { thread.run { [self] in _ = ready() } }
    /// Gives its memory back, together with the speech model.
    public func unload() { thread.run { [self] in ear = nil }; filter.unload() }

    private func ready() -> VoiceEar? {
        if let ear { return ear }
        guard isOn, !broken, VoiceEar.isDownloaded else { return nil }
        do {
            let t = nowMs(), e = try VoiceEar()
            readProfile()
            ear = e
            Log.write(String(format: "voice: ready in %.0f ms, memory %.0f MB", nowMs() - t, Memory.footprintMB()))
            return e
        } catch { fail(error); return nil }
    }
    private func fail(_ error: Error) {
        Log.write("voice: \(error)")
        ear = nil; broken = true                        // not again with every sentence
        let s = State.failed(later("“Only my voice” is not working right now, so everybody is typed."))
        if state == s { onState?(s) } else { state = s }        // also said when trying again didn't help
    }
    private func show() {
        guard isOn, !broken else { return }
        state = profile.isKnown ? .knows(profile.dictations) : .learning(profile.progress)
    }

    // MARK: The profile

    private func readProfile() {
        guard !profileRead else { return }
        profileRead = true
        defer { note() }
        guard let d = try? Data(contentsOf: Self.file) else { return }
        do { profile = try JSONDecoder().decode(VoiceProfile.self, from: d) } catch {
            Log.write("voice: what was known is unreadable, starting afresh (\(error))")
        }
    }
    private func note() { remembers = !profile.samples.isEmpty || !profile.waiting.isEmpty }
    private func save() {
        note()
        do {
            try JSONEncoder().encode(profile).write(to: Self.file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file.path)
        } catch { Log.write("voice: could not save what was learned (\(error))") }
    }
    /// Forgets the voice, and learns it again from what is dictated from now on.
    public func startOver() {
        thread.run { [self] in profileRead = true; profile = VoiceProfile(); profile.caughtUp = true; save(); filter.startOver(); show(); Log.write("voice: forgotten, starting over") }
    }
    /// Learns from recordings that were kept earlier, oldest first, one at a time, so that a dictation can come in between.
    public func catchUp(_ ids: @escaping @Sendable () -> [UUID], sound: @escaping @Sendable (UUID) -> [Float]?) {
        thread.run { [self] in
            readProfile()
            let forFilter = filter.needsRecordings(), known = profile.caughtUp
            guard isOn, !broken, !known || forFilter else { return }
            var left = ids(), read = 0
            func next() {
                guard isOn, !broken, !profile.caughtUp || known else { return }         // after a failure "Try again" reads them all
                guard let id = left.popLast(), known || profile.dictations < 60 else {
                    if known { filter.caughtUp(); unload(); return }
                    profile.caughtUp = true; save(); show()
                    Log.write("voice: listened to \(read) older recordings, " + (profile.isKnown ? "knows the voice from \(profile.dictations)" : "still learning"))
                    // The first ones were heard before the voice was known: once more, for a clear sample of it.
                    if forFilter, profile.isKnown { catchUp(ids, sound: sound) } else { unload() }
                    return
                }
                if let x = sound(id), let heard = listen(x, most: 30) {
                    read += 1
                    if !known, profile.learn(heard.samples(from: id), loud: VoiceFilter.isLoud(x)) { show() }
                    offer(heard, Array(x.prefix(480_000)), from: id)
                }
                thread.run(next)
            }
            next()
        }
    }
    /// The owner says that they were left out of this recording. It teaches only when one voice is heard, in a quiet place: else a stranger's
    /// or a singer's would be learned too.
    public func confirm(_ sound: SoundBuffer, from id: UUID) {
        thread.run { [self] in
            let x = sound.copy(0, sound.count, whole: true)
            guard !VoiceFilter.isLoud(x, above: VoiceFilter.quietAgain) else { Log.write("voice: put back, but nothing learned: it was loud there"); return }
            guard let heard = listen(x, most: 60) else { return }
            guard heard.caught.isEmpty, profile.learn(heard.samples(from: id), confirmed: true) else { Log.write("voice: put back, but nothing learned: more than one voice in it, or too short"); return }
            save(); show(); Log.write("voice: learned from one that was left out")
        }
    }
    /// A clear stretch of only the owner is what the filter follows in loud places.
    private func offer(_ who: WhoSpeaks, _ sound: [Float], from id: UUID) {
        let all = who.samples(from: id)
        guard profile.isKnown, all.count == 1, who.caught.isEmpty, let s = all.first, s.seconds >= 3, !VoiceFilter.isLoud(sound, above: VoiceFilter.quietAgain) else { return }
        let l = profile.likeness(s.voice)
        if l >= VoiceProfile.sure { filter.offer(sound, likeness: l, whispered: s.whispered, from: id) }
    }
    private func listen(_ x: [Float], most: Double) -> WhoSpeaks? {
        guard let ear = ready() else { return nil }
        let b = SoundBuffer(), who = WhoSpeaks(profile); b.append(Array(x.prefix(Int(most * 16_000))))
        do { for end in Array(stride(from: 80_000, to: b.count - 16_000, by: 80_000)) + [b.count] { try who.look(b, to: end, ear: ear, last: end == b.count) }; return who } catch { fail(error); return nil }
    }

    // MARK: One dictation

    /// Listens along while one dictation is recorded.
    public final class Follower: @unchecked Sendable {
        private let own: OwnVoice, sound: SoundBuffer
        private let state = NSCondition()
        private var waiting = 0, asked = 0, lastLook = 0.0, found = WhoSpeaks.Verdict()
        private var who: WhoSpeaks?                     // only on the thread
        init(_ own: OwnVoice, _ sound: SoundBuffer) { self.own = own; self.sound = sound }

        /// Listens to everything up to `end`, if there is at least `new` more than the last time.
        func look(to end: Int, new: Int) {
            state.lock(); defer { state.unlock() }
            guard end - asked >= new, new == 0 || waiting == 0 else { return }
            asked = end; waiting += 1
            own.thread.run { [self] in
                var v: WhoSpeaks.Verdict?
                let t = nowMs()
                if own.isOn, let ear = own.ready() {
                    let w = who ?? WhoSpeaks(own.profile); who = w
                    do { try w.look(sound, to: end, ear: ear, last: new == 0); v = w.verdict(to: end) } catch { own.fail(error) }
                }
                state.lock(); if let v { found = v }; if new == 0 { lastLook = nowMs() - t }; waiting -= 1; state.broadcast(); state.unlock()
            }
        }
        /// What is known so far.
        var verdict: WhoSpeaks.Verdict { state.lock(); defer { state.unlock() }; return found }
        /// Milliseconds the look at the end took.
        var took: Double { state.lock(); defer { state.unlock() }; return lastLook }
        /// The verdict about everything asked for. It is nearly always there already; if not, the text goes on without it.
        func final(within seconds: Double = 1.5) -> WhoSpeaks.Verdict {
            state.lock(); defer { state.unlock() }
            let until = Date(timeIntervalSinceNow: seconds)
            while waiting > 0 { if !state.wait(until: until) { Log.write("voice: not done in time, going on without it"); break } }
            return found
        }
        /// These words were typed: what was heard teaches the voice.
        func learn(from id: UUID) {
            own.thread.run { [self] in
                guard own.isOn, let who, who.caught.isEmpty else { return }
                let x = sound.copy(0, sound.count, whole: true)
                if own.profile.learn(who.samples(from: id), loud: VoiceFilter.isLoud(x)) { own.save(); own.show() }
                own.offer(who, x, from: id)
            }
        }
    }
    func follow(_ sound: SoundBuffer) -> Follower? { isOn ? Follower(self, sound) : nil }

    // MARK: For the checks
    public func inspect<T>(_ f: @escaping (VoiceProfile) -> T) -> T { try! thread.sync { [self] in readProfile(); return f(profile) } }
    public var isAwake: Bool { try! thread.sync { [self] in ear != nil } }
}
