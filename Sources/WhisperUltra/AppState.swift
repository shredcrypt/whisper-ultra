import AppKit
import AVFoundation
import CoreAudio
import WhisperUltraKit
import ServiceManagement
import SwiftUI
import Synchronization

/// SwiftUI has a `Settings` too; ours wins in this app.
typealias Settings = WhisperUltraKit.Settings

@MainActor @Observable final class AppState {
    static let shared = AppState()
    nonisolated static let handy = "com.pais.handy"
    nonisolated static let former = "local.murmur.app"      // this app under its first name
    var settings = Settings.load() { didSet { if settings != oldValue { changed(oldValue) } } }
    var history = History.load()
    var modelState = SpeechEngine.State.missing
    var modelHeavy = false          // the disk is too full for the prepared model
    var microphones: [MicDevice] = []
    var micAllowed = AVCaptureDevice.authorizationStatus(for: .audio)
    var keyAllowed = AXIsProcessTrusted()
    var handyRunning = false
    var formerRunning = false
    var isDictating = false         // being recorded right now
    var isTesting = false
    var micTestLevel: Float?
    var testText: String?
    var saveFailed = false
    var importNote: String?
    var skippedNote: String?          // words or snippets left out by the import at the first start

    var voiceUsage = VoiceStore.Usage()
    var playing: UUID?              // the recording that is being played
    var fixed: [UUID: String] = [:] // what happened to a correction, shown under it
    @ObservationIgnored var saidAbout: [UUID: Set<String>] = [:]     // what the pop-ups already said about an edit
    @ObservationIgnored var handled: [UUID: String] = [:]            // the last version of a dictated text that was looked at

    var ownWords: [String] = []     // names and unusual words found in earlier dictations
    var ownVoice = OwnVoice.State.off
    var voiceRemembered = false     // there is something to forget
    var voiceSample = false         // a few clear seconds of the voice are kept, for loud places
    var filterMissing = false       // the part for loud places could not be downloaded
    var puttingBack: Set<UUID> = []

    @ObservationIgnored let version = VersionCheck()
    @ObservationIgnored let own = OwnVoice()
    @ObservationIgnored private var saidLeftOut = false                 // how to get it back is said once
    @ObservationIgnored var sayOwnVoice = false                         // switched on in the menu: say so
    @ObservationIgnored lazy var readAgain: @Sendable ([Float], @escaping @Sendable (String?) -> Void) -> Void = { [dictation] in dictation!.readWhole($0, done: $1) }
    @ObservationIgnored var leftOut: (id: UUID, sound: SoundBuffer)?    // the last one with somebody else in it, until its recording is saved
    @ObservationIgnored let voices = VoiceStore()
    @ObservationIgnored private var newNotes = 0                        // recordings since the last look for such words
    @ObservationIgnored let engine = SpeechEngine()
    @ObservationIgnored let mic = Microphone()
    @ObservationIgnored let overlay = OverlayWindow()
    @ObservationIgnored var paster = Paster()
    @ObservationIgnored let hotkey = Hotkey()
    @ObservationIgnored private(set) var dictation: Dictation!
    @ObservationIgnored private var unload: DispatchWorkItem?
    @ObservationIgnored private var waiting: [String] = []    // messages that wait until the person has stopped speaking
    @ObservationIgnored private var tidying: Task<Void, Never>?
    @ObservationIgnored private var cleaning: [UUID: Dictation.Result] = [:]     // on their way through the clean-up
    @ObservationIgnored private(set) var asideAt = -Double.infinity              // what was said before this moment is kept, but not typed
    @ObservationIgnored private var quitting = false
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var micPrepared = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var activeContexts: [UUID: ScreenContext] = [:]
    /// The place that each text is for: where the cursor was when the key came up.
    @ObservationIgnored private var targets: [UUID: Place] = [:]
    /// Where the cursor is now. `closely`: also which box of which window, which means asking the other app.
    @ObservationIgnored var front: (_ closely: Bool) -> Place? = { Place.now(closely: $0) }
    @ObservationIgnored let edits = EditWatcher()
    @ObservationIgnored var player: AVAudioPlayer?
    @ObservationIgnored var playerEnd: DispatchWorkItem?
    @ObservationIgnored var drafts: [UUID: String] = [:]    // typed, but not learned from yet
    @ObservationIgnored var draftSave: DispatchWorkItem?
    @ObservationIgnored private var toldVoiceProblem: String?
    @ObservationIgnored private var toldHistoryProblem = false
    /// The sound of what is not in the history yet. After a crash or a shutdown it is read at the next start.
    nonisolated static let sounds = KeptSounds(Settings.folder.appendingPathComponent("Kept sound", isDirectory: true))
    @ObservationIgnored var onChange: (() -> Void)?

    init() { AppLanguage.showsChinese = settings.appLanguage.isChinese() }

    var isReady: Bool { micAllowed == .authorized && keyAllowed }

    func start() {
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Dictation answers the key at once")
        if !settings.imported {
            let got = settings.importFromOtherAppsDetailed()
            saveFailed = !settings.save()
            skippedNote = Self.skippedImportNote(got)
            Log.write("settings: imported \(got.wordsAdded) dictionary terms and \(got.snippetsAdded) snippets from Handy, T3 Code, and Wispr Flow (skipped \(got.wordsSkippedLimit)w/\(got.snippetsSkippedLimit)s/\(got.snippetsSkippedTooLong)long)")
        } else {
            let mig = settings.migrateIfNeededDetailed()
            if mig.changed {
                saveFailed = !settings.save()
                skippedNote = mig.wispr.flatMap(Self.skippedImportNote)
                Log.write("settings: upgraded to \(settings.model.rawValue) with \(settings.dictionary.count) terms and \(settings.snippets.count) snippets" + (mig.wispr.map { " (skipped \($0.wordsSkippedLimit)w/\($0.snippetsSkippedLimit)s/\($0.snippetsSkippedTooLong)long)" } ?? ""))
            }
        }
        dictation = Dictation(engine: engine, mic: mic, settings: settings, voice: own)
        dictation.onEvent = { e, a in DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.handle(e, a) } } }
        dictation.keepSound = Self.sounds
        mic.onStopped = { [dictation] name in dictation?.microphoneLost(name) }
        engine.onState = { s in DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.modelState = s; AppState.shared.onChange?(); if s == .ready { AppState.shared.readKept() } } } }
        let d = dictation!
        hotkey.key = settings.shortcutKey
        hotkey.isActive = { d.isActive.load(ordering: .relaxed) }
        hotkey.onDown = { t in
            d.keyDown(t)
        }
        hotkey.onUp = { d.keyUp($0) }
        hotkey.onEscape = { d.cancel() }
        hotkey.onOther = { d.wasShortcut() }
        hotkey.onKey = { [edits] in edits.key(isReturn: $0) }
        edits.onEdit = { id, was, now, early in MainActor.assumeIsolated { AppState.shared.edited(id, was, now, early: early) } }
        watchDevices()
        refreshPermissions()
        engine.prepare(settings)
        applyLoginItem()
        planUnload(); watchModel()
        Microphone.repairVolume(); mic.setFullVolume(settings.fullVolume)
        started = true
        voices.trim(to: settings.recordingsBytes); countVoices()
        startOwnVoice(); findOwnWords()
        // Typed just before the app was closed the hard way: it still counts.
        for h in history where h.meant != nil && h.learned == nil { learn(h.id) }
    }

    func importWisprNow() {
        var copy = settings
        let got = copy.importFromWisprFlow()
        settings = copy
        switch got.status {
        case .notInstalled:
            importNote = L("Wispr Flow was not found on this Mac.")
        case .unreadable:
            importNote = L("Could not read Wispr Flow's database.")
        case .ok:
            var parts: [String] = []
            if got.wordsAdded == 0 && got.snippetsAdded == 0 {
                parts.append(L("Already up to date with Wispr Flow."))
            } else {
                parts.append(L("Imported from Wispr Flow. Words: {1}, snippets: {2}.", got.wordsAdded, got.snippetsAdded))
            }
            if let skipNote = Self.skippedImportNote(got) { parts.append(skipNote) }
            importNote = parts.joined(separator: sentenceGap)
        }
        Log.write("settings: manual Wispr Flow import status=\(got.status) added=\(got.wordsAdded)w/\(got.snippetsAdded)s skipped=\(got.wordsSkippedLimit)w/\(got.snippetsSkippedLimit)s/\(got.snippetsSkippedTooLong)long")
    }

    private static func skippedImportNote(_ got: Settings.WisprImportResult) -> String? {
        var skipped: [String] = []
        if got.wordsSkippedLimit > 0 { skipped.append(L("{1} past the limit of 100 words", got.wordsSkippedLimit)) }
        if got.snippetsSkippedLimit > 0 { skipped.append(L("{1} past the limit of 100 snippets", got.snippetsSkippedLimit)) }
        if got.snippetsSkippedTooLong > 0 { skipped.append(L("{1} too long (at most 80 letters to say, 500 to type)", got.snippetsSkippedTooLong)) }
        return skipped.isEmpty ? nil : L("Left out from your other apps: {1}.", skipped.joined(separator: L(", ")))
    }

    // MARK: Permissions

    func refreshPermissions() {
        let m = AVCaptureDevice.authorizationStatus(for: .audio)
        let k = AXIsProcessTrusted()
        let h = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.handy).isEmpty
        let f = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.former).isEmpty
        let changed = m != micAllowed || k != keyAllowed || h != handyRunning || f != formerRunning
        micAllowed = m; keyAllowed = k; handyRunning = h; formerRunning = f
        if hotkey.isRunning, !keyAllowed || !hotkey.isAlive { hotkey.stop() }
        if keyAllowed, !hotkey.isRunning { _ = hotkey.start() }
        if micAllowed == .authorized, !micPrepared {
            micPrepared = true
            mic.prepare(settings.microphones)
            dictation?.keepWarmIfNeeded()
        }
        if changed { onChange?() }
    }
    func askForMicrophone() {
        if micAllowed == .denied || micAllowed == .restricted { open("Privacy_Microphone"); return }
        AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.refreshPermissions() } } }
    }
    func askForKeyboard() {
        // Without a signing certificate every build is a new app to macOS: the old one stays in the list, switched on, and does nothing.
        // Not allowed means that whatever stands there for this app is useless, so it goes first.
        if !AXIsProcessTrusted(), let id = Bundle.main.bundleIdentifier {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil"); p.arguments = ["reset", "Accessibility", id]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            do {
                try p.run(); p.waitUntilExit()
                if p.terminationStatus != 0 { Log.write("keyboard: could not clear the old permission (\(p.terminationStatus))") }
            } catch { Log.write("keyboard: could not clear the old permission (\(error))") }
        }
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        open("Privacy_Accessibility")
    }
    private func open(_ pane: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!) }
    /// Closes the version with the old name and puts it into the Bin, so that it doesn't come back after a restart.
    func replaceFormer() {
        let open = NSRunningApplication.runningApplications(withBundleIdentifier: Self.former)
        let bundles = Set(open.compactMap(\.bundleURL) + NSWorkspace.shared.urlsForApplications(withBundleIdentifier: Self.former))
        open.forEach { $0.terminate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            let s = AppState.shared; s.refreshPermissions()
            guard !s.formerRunning else { Log.write("start: the old version did not close"); return }
            NSWorkspace.shared.recycle(Array(bundles)) { gone, error in Log.write("start: old version moved to the Bin (\(gone.count) of \(bundles.count))" + (error.map { ": \($0)" } ?? "")) }
        }
    }
    func quitHandy() {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.handy).forEach { $0.terminate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { AppState.shared.refreshPermissions() }
    }

    // MARK: Dictation

    func handle(_ e: Dictation.Event, _ about: Dictation.About) {
        let o = overlay
        switch e {
        case .started(_, let sessionID):
            unload?.cancel(); unload = nil
            stopPlaying()
            edits.rest(true)
            isDictating = true; isTesting = about.test
            if about.test { testText = "" }
            o.model.reset(); o.model.preview = settings.livePreview
            o.model.keyName = settings.shortcutKey.short; o.model.top = settings.overlayPosition == .top
            o.show(.starting)
            if !about.test {
                paster.remember()
                if settings.contextAware, let ctx = ScreenContext.capture() {
                    if activeContexts.count >= 8 { activeContexts.removeAll() }
                    activeContexts[sessionID] = ctx
                    dictation.applyContext(sessionID: sessionID, extraTerms: ctx.extraTerms)
                }
            }
            onChange?()
        case .live(let ms, let device):
            if o.model.phase == .starting { o.show(.listening) }
            Log.write(String(format: "microphone: %@ on %.0f ms after the key", device, ms))
        case .level(let l): o.model.push(l); if about.test { micTestLevel = l }
        case .words(let w): o.model.show(w); if about.test { testText = Polish.text(w) }
        case .locked: o.model.locked = true
        case .finishing:
            if let id = about.sessionID { targets[id] = front(true) }
            o.show(.finishing); o.model.note = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { [weak self] in
                guard let self, modelState == .loading, overlay.model.phase == .finishing else { return }
                overlay.model.note = L("The speech model is still starting. Your words are kept and get typed in a moment.")
            } }
        case .cancelled:
            if let sid = about.sessionID { activeContexts.removeValue(forKey: sid) }
            if !about.recording { activeContexts.removeAll() }
            over(about); if about.test { testText = nil }; hideOverlay()
        case .nothingHeard(let cleared):
            if let sid = about.sessionID { activeContexts.removeValue(forKey: sid) }
            if !about.recording { activeContexts.removeAll() }
            over(about)
            if about.test {
                testText = cleared != nil ? L("Cleared by self-correction.") : L("I did not hear any words.")
                hideOverlay()
            } else if let cleared {
                _ = add(cleared, cleared.text, note: later("Not typed: cleared by correction"))
                tell(L("Cleared by correction. What you said is kept in the Whisper Ultra menu."))
            } else {
                tell(history.first.map { $0.text.isEmpty && Date().timeIntervalSince($0.date) < 5 } == true ? L("I did not hear any words. The recording is in the history.") : L("I did not hear any words."))
            }
        case .wordless(let r, let why): _ = add(r, "", note: why)
        case .problem(let p):
            if let sid = about.sessionID { activeContexts.removeValue(forKey: sid) }
            if !about.recording { activeContexts.removeAll() }
            over(about); if about.test { testText = nil }
            tell(L(p) + (!about.test && Self.sounds.justKept ? sentenceGap + L("Your recording is kept. The text will be in the Whisper Ultra menu once it could be read.") : "")); Log.write("shown: \(p)")
        case .unsure(let r):
            if let id = r.contextID { activeContexts.removeValue(forKey: id) }
            over(about)
            if about.test { testText = r.text + "  " + L("(too unsure to type)"); hideOverlay(); return }
            let unsureNote = [r.missing, later("Not typed: too unsure")].compactMap { $0 }.joined(separator: " · ")
            let unsureMsg = r.loud ? L("It's loud here and I'm not sure I heard you right, so I didn't type it: “{1}”. It's in the Whisper Ultra menu.", Self.short(r.text)) : [r.missing.map { L($0) }, L("I'm not sure I heard this right, so I didn't type it: “{1}”. You can copy it from the Whisper Ultra menu.", Self.short(r.text))].compactMap { $0 }.joined(separator: sentenceGap)
            _ = add(r, r.text, note: unsureNote)
            tell(unsureMsg)
        case .stranger(let r):
            if let id = r.contextID { activeContexts.removeValue(forKey: id) }
            over(about)
            if about.test { testText = L("That didn't sound like you, so it would not be typed: “{1}”", Self.short(r.text)); hideOverlay(); return }
            _ = add(r, r.text, note: Self.strangerNote)
            tell(L("That didn't sound like you, so I didn't type it. Was it you? Choose “That was me” in the Whisper Ultra menu. Is a friend trying it? Turn off “Only my voice” there."))
        case .drowned(let r):
            if let id = about.sessionID { activeContexts.removeValue(forKey: id) }
            over(about)
            if about.test { testText = Self.tooLoud; hideOverlay(); return }
            if let r { _ = add(r, r.text, note: Self.drownedNote) }
            tell(Self.tooLoud + (r == nil ? "" : sentenceGap + L("What I did catch is in the Whisper Ultra menu.")))
        case .finished(let r):
            let to = about.sessionID.flatMap { targets[$0] }
            over(about)
            if about.test { testText = r.text; hideOverlay() } else { deliver(r, to: to) }
        }
    }
    /// One dictation is over. A newer one may already be running; then the screen belongs to that one.
    private func over(_ about: Dictation.About) {
        if let id = about.sessionID { targets[id] = nil }
        if !about.recording { isDictating = false; isTesting = false; micTestLevel = nil; planUnload(); edits.rest(false); readKept() }
        onChange?()
        // After the text is on its way, if there is one.
        if !about.recording { DispatchQueue.main.async { [self] in if !isDictating { paster.forget() } } }
    }
    /// Recordings that three tries could not turn into text.
    func givenUp() -> [KeptSounds.One] { Self.sounds.all().filter(\.isGivenUp) }
    func tryKeptAgain() { givenUp().forEach(Self.sounds.tryAgain); readKept() }
    /// What a crash, a shutdown or a model that did not start left behind becomes text now, for the history. A new dictation goes first.
    func readKept() {
        guard modelState == .ready, !settings.rawAudio, !quitting, let d = dictation else { return }
        DispatchQueue.global(qos: .utility).async {
            guard !d.isActive.load(ordering: .relaxed), !Self.sounds.all().isEmpty else { return }
            d.readKept(Self.sounds, aborted: { d.isActive.load(ordering: .relaxed) }, each: { r, date, unsure in
                let saved = DispatchSemaphore(value: 0), ok = Atomic<Bool>(false)
                DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.found(r, date, unsure: unsure) { ok.store($0, ordering: .releasing); saved.signal() } } }
                return saved.wait(timeout: .now() + 5) == .success && ok.load(ordering: .acquiring)
            }, done: {})
        }
    }
    /// `safe` is called once it is on the disk, or with false when it could not be written.
    func found(_ r: Dictation.Result, _ date: Date, unsure: Bool, safe: @escaping @Sendable (Bool) -> Void) {
        let end = date.addingTimeInterval(r.seconds), note = unsure ? later("Not typed: too unsure") : later("Not typed")
        // It may be there without its text, or without the last words, or the app was ended right after it was written down.
        // Only from before a version that writes down when each one began, one that looks alike counts as the same.
        func isSame(_ h: HistoryItem) -> Bool {
            if let said = h.said { return abs(said.timeIntervalSince(date)) < 0.002 }
            return abs(h.date.timeIntervalSince(end)) < 30 && abs(h.seconds - r.seconds) < 1.5
        }
        if let i = history.firstIndex(where: isSame) {
            if history[i].text.isEmpty || ["may be missing", "is missing"].contains(where: { history[i].note?.contains($0) == true }) { history[i].text = r.text; history[i].heard = r.heard; history[i].note = note } else { History.save(history, then: safe); return }
        } else {
            var item = HistoryItem(text: r.text, seconds: r.seconds, ms: 0, note: note, heard: r.heard)
            item.date = end; item.said = date; item.guest = true                      // nobody looked whose voice it is: nothing is learned from it
            history.insert(item, at: history.firstIndex { $0.date <= end } ?? history.count)
        }
        if history.count > settings.historyLimit { history.removeLast(history.count - settings.historyLimit) }
        History.save(history, then: safe)
        Log.write("kept: a text from earlier is in the history")
        tell(L("Something you said earlier could only be read now. It's in the Whisper Ultra menu."))
        onChange?()
    }
    static let strangerNote = later("Not typed: another voice"), drownedNote = later("Not typed: too loud to hear you")
    static var tooLoud: String { L("It's so loud here that I couldn't hear you. Move closer to the Mac, speak up a little, or put your earbuds' microphone first in Settings.") }
    /// Enough to recognise it; the whole text is in the history.
    static func short(_ t: String) -> String { t.count <= 110 ? t : t.prefix(100).trimmingCharacters(in: .whitespaces) + "…" }
    /// A second message joins the first one instead of wiping it away unread. The same one is not said twice.
    static func together(_ all: [String]) -> String {
        all.reduce("") { $0.contains($1) ? $0 : $0.isEmpty ? $1 : $0 + sentenceGap + $1 }
    }
    /// What is stored next to a text, as something to read out.
    static func said(_ note: String) -> String { note.components(separatedBy: " · ").map { L($0) }.joined(separator: sentenceGap) }
    func tell(_ text: String) {
        if isDictating { waiting.append(text); return }
        var now = waiting; waiting = []
        if case .message(let shown) = overlay.model.phase { now.insert(shown, at: 0) }
        overlay.message(Self.together(now + [text]))
    }
    private func hideOverlay() {
        if isDictating { return }
        if !waiting.isEmpty { let l = Self.together(waiting); waiting = []; overlay.message(l) } else if case .message = overlay.model.phase {} else { overlay.close() }
    }
    /// Every five minutes: is something keeping the model from running as it should?
    private func watchModel() {
        DispatchQueue.main.asyncAfter(deadline: .now() + (modelState == .ready ? 300 : 30)) { MainActor.assumeIsolated { [weak self] in
            guard let self else { return }
            let heavy = SpeechEngine.needsDisk(for: settings.model)
            if heavy != modelHeavy { modelHeavy = heavy }
            let d = dictation
            engine.improve(settings, unless: { d?.isActive.load(ordering: .relaxed) == true })
            watchModel()
        } }
    }
    private func planUnload() {
        unload?.cancel(); unload = nil
        guard settings.unloadAfterMinutes > 0 else { return }
        let d = dictation
        let w = DispatchWorkItem { [engine, own, d] in
            guard d?.isActive.load(ordering: .relaxed) != true else { return }
            own.unload()
            engine.unload(unless: { d?.isActive.load(ordering: .relaxed) == true })
        }
        unload = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(settings.unloadAfterMinutes) * 60, execute: w)
    }
    var isWorking: Bool { dictation?.isActive.load(ordering: .relaxed) == true || !cleaning.isEmpty }
    /// The screen was locked, the Mac goes to sleep, or the app is told to quit: a dictation ends here, and its text goes to the history without being typed.
    func setAside(_ why: String, quitting: Bool = false) {
        if isWorking { Log.write("dictation: ended (\(why)), its text goes to the history") }
        asideAt = nowMs()
        self.quitting = quitting
        hotkey.letGo()
        dictation?.finishNow(asideAt)
        if quitting { dictation?.keepUnfinished() }
        paster.giveUp()
        // The clean-up may take longer than anybody wants to wait.
        if quitting { let all = cleaning.values.sorted { $0.releasedAt < $1.releasedAt }; cleaning = [:]; for r in all { keep(r, r.text, note: r.missing) } }
    }
    /// The screen is unlocked, or the Mac is awake.
    func back() { dictation?.back() }
    private func keep(_ r: Dictation.Result, _ text: String, note: String?, notTyped: Bool = true) {
        if let id = r.contextID { activeContexts.removeValue(forKey: id) }
        add(r, text, note: [note, notTyped ? later("Not typed") : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "), heard: r.heard ?? (text != r.text ? r.text : nil))
        hideOverlay()
    }
    private func deliver(_ r: Dictation.Result, to target: Place?) {
        if settings.rawAudio {
            if let id = r.contextID { activeContexts.removeValue(forKey: id) }
            sendRecording(r, to: target)
            return
        }
        guard !quitting, settings.cleanup || settings.translate else { paste(r, r.text, note: r.missing, to: target); return }
        if !isDictating { overlay.show(.finishing) }
        let s = settings, before = tidying, id = UUID()
        cleaning[id] = r
        tidying = Task {
            let better = await Cleanup.run(r.text, s).map { Chinese.written($0, traditional: Chinese.wantsTraditional(s.language, among: s.among)) }
            await before?.value             // in the order they were said
            let fail = s.translate && !s.cleanup
                ? later("Translation did not work this time, so this is the text as it was heard.")
                : later("The clean-up did not work this time, so this is the text as it was heard.")
            let note = [r.missing, better == nil ? fail : nil].compactMap { $0 }.joined(separator: " · ")
            guard cleaning.removeValue(forKey: id) != nil else { return }        // kept already
            paste(r, better ?? r.text, note: note.isEmpty ? nil : note, to: target)
        }
    }
    func paste(_ r: Dictation.Result, _ text: String, note: String? = nil, to target: Place? = nil) {
        if r.releasedAt <= asideAt { keep(r, text, note: note); return }
        // It took a while, and somebody went on to another app, window or tab: a text meant for one person must not end up with another.
        if !isInFront(target) {
            let copied = paster.leave(settings.written(text, in: Self.app(of: target)))
            keep(r, text, note: [note, copied ? later("Not typed: copied to clipboard") : nil].compactMap { $0 }.joined(separator: " · "), notTyped: !copied)
            tellElsewhere(copied)
            return
        }
        let ctx = r.contextID.flatMap { activeContexts.removeValue(forKey: $0) }
        let left = (note.map { sentenceGap + Self.said($0) } ?? "") + (r.others >= 1 ? sentenceGap + L("Another voice was left out.") : "")
        let itemID = add(r, text, note: note, heard: r.heard ?? (settings.cleanup || settings.translate ? r.text : nil))
        final class Spot { var text = "", typed = "", element: AXUIElement?, at: Int?, end: Int?, value: String? }
        let spot = Spot(); spot.text = text
        paster.paste(making: { [self] in
            // The live cursor right before pasting, so moving the cursor while talking still gets exact spacing & capitals,
            // and so does a text that had to wait for the one before it.
            let fresh = settings.contextAware || settings.autoLearn ? ScreenContext.captureCursor() : nil
            // A search box has one line, and a command line would run every line of a list at once.
            // After a clean-up the lines are somebody else's. Lines that were asked for by voice stay.
            let one = text == r.text ? r.oneLine : r.oneLine != nil || !r.text.contains("\n") ? Lists.oneLine(text) : nil
            if let one, one != text, ScreenContext.isOneLine(fresh?.focusedElement ?? ctx?.focusedElement) {
                spot.text = one
            }
            spot.text = settings.written(spot.text, in: Self.app(of: target))
            if spot.text != text, let i = history.firstIndex(where: { $0.id == itemID }) { history[i].text = spot.text; save(about: itemID) }
            spot.element = fresh?.focusedElement ?? ctx?.focusedElement; spot.at = fresh?.cursorLocation ?? ctx?.cursorLocation
            spot.end = fresh?.end ?? spot.element.flatMap { ScreenContext.cursor(in: $0) }; spot.value = fresh?.value
            if settings.contextAware, fresh != nil || ctx != nil {
                let preserve = Set((settings.dictionary.map(\.term) + (ctx?.extraTerms ?? []))
                    .filter { $0.first?.isUppercase == true }
                    .map { $0.lowercased() })
                spot.typed = ContextPolish.formatForCursor(
                    spot.text, before: fresh?.textBeforeCursor ?? ctx?.textBeforeCursor ?? "", after: fresh?.textAfterCursor ?? ctx?.textAfterCursor ?? "",
                    trailingSpace: settings.trailingSpace, preserveCase: preserve,
                    english: Polish.isEnglish(spot.text.split(separator: " ").map(String.init), language: settings.translate ? "en" : settings.language)
                )
            } else {
                spot.typed = settings.trailingSpace && !LiveTranscript.isSpaceless(String(spot.text.suffix(2))) ? spot.text + " " : spot.text
            }
            return spot.typed
        }, still: { [self] in isInFront(target) }, landed: {
            guard let el = spot.element, let was = spot.end, let at = ScreenContext.cursor(in: el) else { return nil }
            return at != was
        }, nowhere: {
            // Neither the cursor nor the text in the box has changed. An app that does not say is believed to have it.
            guard let el = spot.element, let was = spot.value else { return ScreenContext.isInNoBox() }
            return ScreenContext.readFieldValue(of: el, wait: 0.1) == was && ScreenContext.isInNoBox()
        }) { [self] how in
            let text = spot.text
            switch how {
            case .elsewhere:
                let copied = paster.leave(text)
                updateHistoryNote(itemID, extra: copied ? later("Not typed: copied to clipboard") : later("Not typed"))
                tellElsewhere(copied)
            case .taken(let ms):
                Log.write(String(format: "pasted: key up → in the other app %.0f ms (the app took %.0f)", nowMs() - r.releasedAt, ms))
                if let note { tell(Self.said(note)) }
                if r.others >= 1 { tell(L("Left out another voice.") + (saidLeftOut ? "" : sentenceGap + L("Was it you? Choose “That was me” in the Whisper Ultra menu."))); saidLeftOut = true }
                if settings.autoLearn, settings.onlyMyVoice, !settings.translate, Learning.canLearn(from: text, language: settings.language), let el = spot.element, let loc = spot.at {
                    edits.pasted(itemID, spot.typed, in: EditWatcher.box(el), at: loc)
                }
            case .copied:
                Log.write("pasted: nobody took the text, left it on the clipboard")
                updateHistoryNote(itemID, extra: later("Not typed: copied to clipboard"))
                tell(L("There was no text box to type in. Your words are copied: press ⌘V where you want them.") + left)
            case .locked:
                Log.write("pasted: not at all, the screen was locked")
                updateHistoryNote(itemID, extra: later("Not typed"))
            case .lost:
                Log.write("pasted: nobody took the text, and the clipboard was used for something else")
                updateHistoryNote(itemID, extra: later("Not typed"))
                tell(L("There was no text box to type in. You can copy your words from the Whisper Ultra menu.") + left)
            }
        }
        hideOverlay()
    }

    private static func app(of p: Place?) -> String? {
        (p.flatMap { NSRunningApplication(processIdentifier: $0.pid) } ?? NSWorkspace.shared.frontmostApplication)?.bundleIdentifier
    }
    /// Mostly the text is there at once, and nobody is that quick: then only the app is looked at.
    private func isInFront(_ target: Place?) -> Bool {
        guard let target, let now = front(nowMs() - target.at > 400) else { return true }
        return now.isSame(as: target)
    }
    private func tellElsewhere(_ copied: Bool) {
        Log.write("pasted: not at all, the cursor is somewhere else now")
        tell(copied ? L("You were somewhere else by then, so I didn't type it. Your words are copied: press ⌘V where you want them.")
             : L("You were somewhere else by then, so I didn't type it. You can copy your words from the Whisper Ultra menu."))
    }
    /// The disk is full: whoever thinks that a text is safe in the history has to know.
    private func save(about id: UUID, then: (@Sendable (Bool) -> Void)? = nil) {
        History.save(history) { ok in
            then?(ok)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let me = AppState.shared
                if ok { me.toldHistoryProblem = false; return }
                guard !me.toldHistoryProblem, let h = me.history.first(where: { $0.id == id }), !h.text.isEmpty, h.note?.contains("Not typed") == true else { return }
                me.toldHistoryProblem = true
                me.tell(L("The Mac's disk is full, so the history could not be saved. Copy your words from the Whisper Ultra menu before you quit."))
            } }
        }
    }

    @discardableResult
    func add(_ r: Dictation.Result, _ text: String, note: String? = nil, heard: String? = nil) -> UUID {
        let left = r.others > 0 && !text.isEmpty && note != Self.strangerNote && note != Self.drownedNote ? "Left out \(max(1, Int(r.others.rounded()))) s of another voice" : nil
        let notes = [note, left].compactMap { $0 }.joined(separator: " · ")
        var item = HistoryItem(text: text, seconds: r.seconds, ms: r.readyAt - r.releasedAt, note: notes.isEmpty ? nil : notes, heard: heard)
        if r.others > 0 { item.others = r.others }
        item.said = r.said
        if !settings.onlyMyVoice { item.guest = true }
        if let sound = r.whole { leftOut = (item.id, sound) }
        history.insert(item, at: 0)
        if history.count > settings.historyLimit { history.removeLast(history.count - settings.historyLimit) }
        let said = r.soundIsKept ? r.said : nil
        save(about: item.id) { ok in if let said { if ok { Self.sounds.delete(said) } else { Self.sounds.release(said) } } }
        keepVoice(r, item)
        onChange?()
        return item.id
    }

    private func updateHistoryNote(_ id: UUID, extra: String) {
        guard let idx = history.firstIndex(where: { $0.id == id }) else { return }
        history[idx].note = [history[idx].note, extra].compactMap { $0 }.joined(separator: " · ")
        save(about: id)
        onChange?()
    }

    /// The text is out; now the sound goes to the disk, in the background.
    private func keepVoice(_ r: Dictation.Result, _ item: HistoryItem) {
        guard settings.keepRecordings, let sound = r.recording else { return }
        var note = VoiceNote(id: item.id, date: item.date, seconds: r.seconds, text: item.text, raw: r.raw, language: settings.language, model: settings.model.rawValue)
        note.others = item.others; note.guest = item.guest
        voices.keep(note, sound: { sound.copy(0, sound.count, whole: true) }, limit: settings.recordingsBytes) { o in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let me = AppState.shared
                switch o {
                case .saved:
                    me.toldVoiceProblem = nil
                    me.newNotes += 1; if me.newNotes >= 5 { me.findOwnWords() }
                    if let i = me.history.firstIndex(where: { $0.id == item.id }) { me.history[i].voice = true; History.save(me.history) }
                    if me.leftOut?.id == item.id { me.leftOut = nil }
                case .failed(let english):
                    let why = L(english)
                    // Said once, not after every sentence.
                    if me.toldVoiceProblem != why { me.toldVoiceProblem = why; me.tell(why) }
                }
                me.countVoices()
            } }
        }
    }

    private func sendRecording(_ r: Dictation.Result, to target: Place?) {
        hideOverlay()
        guard !r.sound.isEmpty else { tell(r.missing.map { L($0) } ?? L("I did not hear any words.")); return }
        voices.saveRaw(r.sound, limit: settings.recordingsBytes) { o in
            DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.pasteRecording(o, r.missing, r.releasedAt, to: target) } }
        }
    }
    private func pasteRecording(_ saved: Result<URL, Error>, _ missing: String?, _ releasedAt: Double, to target: Place?) {
        countVoices()
        switch saved {
        case .failure(let error):
            Log.write("raw audio: could not save (\(error))")
            tell(L("The recording could not be saved. Check that the Mac has free space."))
        case .success where releasedAt <= asideAt: Log.write("raw audio: not pasted, it is in the Recordings folder")
        case .success(let url):
            paster.paste(file: url, still: { [self] in isInFront(target) }) { [self] how in
                switch how {
                case .elsewhere:
                    Log.write("raw audio: not pasted, the cursor is somewhere else now")
                    if paster.leave(file: url) { tell(L("You were somewhere else by then, so the recording was not pasted. It is copied: press ⌘V where you want it.")) }
                    else { tell(L("You were somewhere else by then, so the recording was not pasted. It is in the Recordings folder, which opens now.")); NSWorkspace.shared.activateFileViewerSelecting([url]) }
                case .taken: Log.write("raw audio: pasted"); if let missing { tell(L(missing)) }
                case .copied: tell(L("This app did not take the recording. It is copied: press ⌘V where you want it."))
                case .locked: Log.write("raw audio: not pasted, the screen was locked")
                case .lost: tell(L("This app did not take the recording. It is in the Recordings folder, which opens now.")); NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
        }
    }

    /// "Test microphone" in Settings: listens until pressed again, and shows the words there instead of typing them.
    func toggleTest() {
        if isTesting { dictation.finishTest(); return }
        guard !isDictating else { return }
        guard micAllowed == .authorized else { askForMicrophone(); return }
        dictation.startTest()
    }
    /// The window was closed: a test must not go on listening unseen.
    func stopTest() { if isTesting { dictation.cancelTest() } }

    // MARK: Words of one's own

    /// Looks through what was heard so far, in the background and after the text was typed. Takes a moment and keeps nothing in memory but the words.
    func findOwnWords() {
        newNotes = 0
        guard settings.learnWords else { ownWords = []; dictation?.listen(for: []); return }
        let skip = Set((settings.dictionary.flatMap { [$0.term] + $0.aliases } + settings.notMyWords).map { $0.lowercased() })
        voices.queue.async { [voices] in
            let found = OwnWords.find(voices.notes(), skip: skip)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let me = AppState.shared
                guard me.settings.learnWords else { return }
                if found.count != me.ownWords.count { Log.write("own words: listening for \(found.count)") }
                if found != me.ownWords { me.ownWords = found }
                me.dictation?.listen(for: found)
            } }
        }
    }
    func forgetWord(_ w: String) {
        ownWords.removeAll { $0 == w }
        settings.notMyWords.append(w)
    }

    // MARK: Settings

    private func changed(_ old: Settings) {
        guard started else { return }
        if settings.appLanguage != old.appLanguage { AppLanguage.showsChinese = settings.appLanguage.isChinese(); AppDelegate.buildMenu(); onChange?() }
        if settings.learnWords != old.learnWords || settings.notMyWords != old.notMyWords || settings.dictionary != old.dictionary { findOwnWords() }
        saveFailed = !settings.save()
        hotkey.key = settings.shortcutKey
        dictation?.update(settings)
        if settings.model != old.model || settings.hardware != old.hardware { engine.prepare(settings) }
        if settings.microphones != old.microphones { mic.devicesChanged(settings.microphones); mic.prepare(settings.microphones) }
        if settings.unloadAfterMinutes != old.unloadAfterMinutes, !isDictating { planUnload() }
        if settings.openAtLogin != old.openAtLogin { applyLoginItem() }
        if settings.onlyMyVoice != old.onlyMyVoice {
            if !settings.onlyMyVoice { edits.finishNow() }          // what the owner fixed counts, what a guest types from now on doesn't
            followOwnVoice()
        }
        if settings.fullVolume != old.fullVolume { mic.setFullVolume(settings.fullVolume) }
        if settings.recordingsGB != old.recordingsGB { voices.trim(to: settings.recordingsBytes); countVoices() }
        if settings.historyLimit < history.count { history = Array(history.prefix(settings.historyLimit)); History.save(history) }
        onChange?()
    }
    private func applyLoginItem() {
        guard Bundle.main.bundlePath.hasPrefix("/Applications/") || Bundle.main.bundlePath.contains("/Applications/") else { return }
        do {
            if settings.openAtLogin { if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() } }
            else if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
        } catch { Log.write("open at login: \(error)") }
    }
    private func watchDevices() {
        microphones = Microphone.devices()
        for s in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { _, _ in
                MainActor.assumeIsolated {
                    let me = AppState.shared
                    me.microphones = Microphone.devices()
                    if me.micAllowed == .authorized { me.mic.devicesChanged(me.settings.microphones) }
                }
            }
        }
    }
    func name(of mic: String) -> String {
        switch mic {
        case Settings.builtInMic: L("This Mac's own microphone")
        case Settings.systemDefaultMic: L("The one chosen in macOS")
        default: microphones.first { $0.uid == mic }?.name ?? L("Not connected")
        }
    }
}
