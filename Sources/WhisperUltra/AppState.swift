import AppKit
import AVFoundation
import CoreAudio
import WhisperUltraKit
import ServiceManagement
import SwiftUI

/// SwiftUI has a `Settings` too; ours wins in this app.
typealias Settings = WhisperUltraKit.Settings

@MainActor @Observable final class AppState {
    static let shared = AppState()
    nonisolated static let handy = "com.pais.handy"
    nonisolated static let former = "local.murmur.app"      // this app under its first name
    var settings = Settings.load() { didSet { if settings != oldValue { changed(oldValue) } } }
    var history = History.load()
    var modelState = SpeechEngine.State.missing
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
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var micPrepared = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var activeContexts: [UUID: ScreenContext] = [:]
    @ObservationIgnored let edits = EditWatcher()
    @ObservationIgnored var player: AVAudioPlayer?
    @ObservationIgnored var playerEnd: DispatchWorkItem?
    @ObservationIgnored var drafts: [UUID: String] = [:]    // typed, but not learned from yet
    @ObservationIgnored var draftSave: DispatchWorkItem?
    @ObservationIgnored private var toldVoiceProblem: String?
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
        mic.onStopped = { [dictation] name in dictation?.microphoneLost(name) }
        engine.onState = { s in DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.modelState = s; AppState.shared.onChange?() } } }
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
        planUnload()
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
            over(about); if about.test { testText = nil }; tell(L(p)); Log.write("shown: \(p)")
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
            over(about)
            if about.test { testText = r.text; hideOverlay() } else { deliver(r) }
        }
    }
    /// One dictation is over. A newer one may already be running; then the screen belongs to that one.
    private func over(_ about: Dictation.About) {
        if !about.recording { isDictating = false; isTesting = false; micTestLevel = nil; planUnload(); edits.rest(false) }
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
    private func deliver(_ r: Dictation.Result) {
        if settings.rawAudio {
            if let id = r.contextID { activeContexts.removeValue(forKey: id) }
            sendRecording(r)
            return
        }
        guard settings.cleanup || settings.translate else { paste(r, r.text, note: r.missing); return }
        if !isDictating { overlay.show(.finishing) }
        let s = settings, before = tidying
        tidying = Task {
            let better = await Cleanup.run(r.text, s).map { Chinese.written($0, traditional: Chinese.wantsTraditional(s.language)) }
            await before?.value             // in the order they were said
            let fail = s.translate && !s.cleanup
                ? later("Translation did not work this time, so this is the text as it was heard.")
                : later("The clean-up did not work this time, so this is the text as it was heard.")
            let note = [r.missing, better == nil ? fail : nil].compactMap { $0 }.joined(separator: " · ")
            paste(r, better ?? r.text, note: note.isEmpty ? nil : note)
        }
    }
    private func paste(_ r: Dictation.Result, _ text: String, note: String? = nil) {
        let ctx = r.contextID.flatMap { activeContexts.removeValue(forKey: $0) }
        // Re-read the live cursor right before pasting so moving the cursor while talking still gets exact spacing & capitals.
        let freshCursor = settings.contextAware || settings.autoLearn ? ScreenContext.captureCursor() : nil
        // A search box has one line, and a command line would run every line of a list at once.
        let text = text == r.text && ScreenContext.isOneLine(freshCursor?.focusedElement ?? ctx?.focusedElement) ? r.oneLine ?? text : text
        let pasteText: String
        if settings.contextAware, (freshCursor != nil || ctx != nil) {
            let before = freshCursor?.textBeforeCursor ?? ctx?.textBeforeCursor ?? ""
            let after = freshCursor?.textAfterCursor ?? ctx?.textAfterCursor ?? ""
            let preserve = Set((settings.dictionary.map(\.term) + (ctx?.extraTerms ?? []))
                .filter { $0.first?.isUppercase == true }
                .map { $0.lowercased() })
            pasteText = ContextPolish.formatForCursor(
                text, before: before, after: after,
                trailingSpace: settings.trailingSpace, preserveCase: preserve,
                english: Polish.isEnglish(text.split(separator: " ").map(String.init), language: settings.translate ? "en" : settings.language)
            )
        } else {
            pasteText = settings.trailingSpace && !LiveTranscript.isSpaceless(String(text.suffix(2))) ? text + " " : text
        }
        let watchElement = freshCursor?.focusedElement ?? ctx?.focusedElement
        let watchLocation = freshCursor?.cursorLocation ?? ctx?.cursorLocation

        let left = (note.map { sentenceGap + Self.said($0) } ?? "") + (r.others >= 1 ? sentenceGap + L("Another voice was left out.") : "")
        let itemID = add(r, text, note: note, heard: r.heard ?? (settings.cleanup || settings.translate ? r.text : nil))
        paster.paste(pasteText) { [self] how in
            switch how {
            case .taken(let ms):
                Log.write(String(format: "pasted: key up → in the other app %.0f ms (the app took %.0f)", nowMs() - r.releasedAt, ms))
                if let note { tell(Self.said(note)) }
                if r.others >= 1 { tell(L("Left out another voice.") + (saidLeftOut ? "" : sentenceGap + L("Was it you? Choose “That was me” in the Whisper Ultra menu."))); saidLeftOut = true }
                if settings.autoLearn, settings.onlyMyVoice, !settings.translate, Learning.canLearn(from: text, language: settings.language), let el = watchElement, let loc = watchLocation {
                    edits.pasted(itemID, pasteText, in: EditWatcher.box(el), at: loc)
                }
            case .copied:
                Log.write("pasted: nobody took the text, left it on the clipboard")
                updateHistoryNote(itemID, extra: later("Not typed: copied to clipboard"))
                tell(L("There was no text box to type in. Your words are copied: press ⌘V where you want them.") + left)
            case .lost:
                Log.write("pasted: nobody took the text, and the clipboard was used for something else")
                updateHistoryNote(itemID, extra: later("Not typed"))
                tell(L("There was no text box to type in. You can copy your words from the Whisper Ultra menu.") + left)
            }
        }
        hideOverlay()
    }

    @discardableResult
    func add(_ r: Dictation.Result, _ text: String, note: String? = nil, heard: String? = nil) -> UUID {
        let left = r.others > 0 && !text.isEmpty && note != Self.strangerNote && note != Self.drownedNote ? "Left out \(max(1, Int(r.others.rounded()))) s of another voice" : nil
        let notes = [note, left].compactMap { $0 }.joined(separator: " · ")
        var item = HistoryItem(text: text, seconds: r.seconds, ms: r.readyAt - r.releasedAt, note: notes.isEmpty ? nil : notes, heard: heard)
        if r.others > 0 { item.others = r.others }
        if !settings.onlyMyVoice { item.guest = true }
        if let sound = r.whole { leftOut = (item.id, sound) }
        history.insert(item, at: 0)
        if history.count > settings.historyLimit { history.removeLast(history.count - settings.historyLimit) }
        History.save(history)
        keepVoice(r, item)
        onChange?()
        return item.id
    }

    private func updateHistoryNote(_ id: UUID, extra: String) {
        guard let idx = history.firstIndex(where: { $0.id == id }) else { return }
        history[idx].note = [history[idx].note, extra].compactMap { $0 }.joined(separator: " · ")
        History.save(history)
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

    private func sendRecording(_ r: Dictation.Result) {
        hideOverlay()
        guard !r.sound.isEmpty else { tell(r.missing.map { L($0) } ?? L("I did not hear any words.")); return }
        voices.saveRaw(r.sound, limit: settings.recordingsBytes) { o in
            DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.pasteRecording(o, r.missing) } }
        }
    }
    private func pasteRecording(_ saved: Result<URL, Error>, _ missing: String?) {
        countVoices()
        switch saved {
        case .failure(let error):
            Log.write("raw audio: could not save (\(error))")
            tell(L("The recording could not be saved. Check that the Mac has free space."))
        case .success(let url):
            paster.paste(file: url) { [self] how in
                switch how {
                case .taken: Log.write("raw audio: pasted"); if let missing { tell(L(missing)) }
                case .copied: tell(L("This app did not take the recording. It is copied: press ⌘V where you want it."))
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
