import AppKit
import WhisperUltraKit
import SwiftUI

/// Checks of the parts that need the app itself. They use their own clipboard and draw into picture files: nothing on the screen.
@MainActor enum AppChecks {
    static func run(_ args: [String]) {
        NSApplication.shared.setActivationPolicy(.prohibited)
        if args.contains("--check-paste") { paste() } else if args.contains("--check-history") { history() } else { pictures(URL(fileURLWithPath: args.last!)) }
    }
    private static func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    private static func paste() {
        let board = NSPasteboard(name: .init("whisper-ultra.check.\(getpid())")), p = Paster(board: board)
        var bad = 0
        func expect(_ ok: Bool, _ what: String) { print(ok ? "ok     " : "WRONG  ", what); if !ok { bad += 1 } }
        func own(_ s: String) { board.clearContents(); board.setString(s, forType: .string); board.setData(Data([1, 2, 3]), forType: .init("test.custom")) }

        own("old"); p.remember()
        var got: String?, taken: Paster.Outcome?
        p.press = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { got = board.string(forType: .string) } }   // a slow app
        p.paste("hello ") { taken = $0 }
        wait(1.2)
        expect(got == "hello ", "a slow app still gets the text"); expect({ if case .taken = taken { true } else { false } }(), "it is noticed that the text was taken")
        expect(board.string(forType: .string) == "old" && board.data(forType: .init("test.custom")) == Data([1, 2, 3]), "the old clipboard comes back whole")

        p.press = { got = board.string(forType: .string) }
        p.remember(); p.paste("second ") { _ in }; wait(0.6)
        expect(got == "second " && board.string(forType: .string) == "old", "twice in a row")
        var all = ""
        p.press = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { all += board.string(forType: .string) ?? "?" } }
        p.paste("a") { _ in }; p.paste("b") { _ in }; p.paste("c") { _ in }; wait(1.8)
        expect(all == "abc" && board.string(forType: .string) == "old", "three at once in a slow app: each arrives once, in order, and the old clipboard comes back")

        var link: String?
        p.press = { link = board.string(forType: .fileURL) }
        p.paste(file: URL(fileURLWithPath: "/tmp/a b.wav")) { taken = $0 }; wait(0.6)
        expect(link == "file:///tmp/a%20b.wav" && board.string(forType: .string) == "old", "a recording is pasted as a file, and the old clipboard comes back")
        p.press = { got = board.string(forType: .string) }

        p.paste("c") { _ in }; own("new"); wait(0.8)
        expect(board.string(forType: .string) == "new", "something copied meanwhile is left alone")

        p.press = {}; taken = nil
        p.paste("nobody") { taken = $0 }; wait(3)
        expect(taken == .copied && board.string(forType: .string) == "nobody", "when no app takes it, it stays on the clipboard and is reported")

        own("old"); taken = nil; p.paste("nobody") { taken = $0 }; own("mine"); wait(3)
        expect(taken == .lost && board.string(forType: .string) == "mine", "nobody took it and something new was copied: left alone and reported")

        // The key: down, up, and other keys left alone.
        let h = Hotkey(); var log: [String] = []
        h.onDown = { _ in log.append("down") }; h.onUp = { _ in log.append("up") }; h.onEscape = { log.append("esc") }; h.onOther = { log.append("other") }
        func key(_ type: CGEventType, _ code: Int64, _ flags: UInt64 = 0) -> Bool {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)!
            e.type = type; e.flags = CGEventFlags(rawValue: flags); e.setIntegerValueField(.keyboardEventKeycode, value: code)
            return h.handle(type, e) == nil
        }
        expect(key(.flagsChanged, 61, 0x80140) && key(.flagsChanged, 61, 0) && log == ["down", "up"], "right Option starts and ends, and other apps don't see it")
        log = []; expect(!key(.flagsChanged, 58, 0x80120) && !key(.flagsChanged, 58, 0) && log.isEmpty, "left Option is left alone")
        expect(!key(.keyDown, 53) && log.isEmpty, "Escape is left alone when nothing is recording")
        h.isActive = { true }; expect(key(.keyDown, 53) && key(.keyUp, 53) && log == ["esc"], "Escape cancels while recording"); h.isActive = { false }
        log = []; _ = key(.flagsChanged, 61, 0x80140); expect(!key(.keyDown, 14, 0x80140) && log == ["down", "other"], "⌥E is a shortcut, not speech")
        print(bad == 0 ? "app: all right" : "app: \(bad) wrong"); exit(bad == 0 ? 0 : 1)
    }

    /// Speak (made-up sound), type a correction into the real box, leave it, and look at what is kept and learned. Nothing on the screen.
    private static func history() {
        guard ProcessInfo.processInfo.environment["WHISPER_ULTRA_HOME"] != nil else { print("needs WHISPER_ULTRA_HOME: it must not touch the real history"); exit(1) }
        let app = AppState.shared; var bad = 0
        func expect(_ ok: Bool, _ what: String, _ more: String = "") { print(ok ? "ok     " : "WRONG  ", what, ok ? "" : more); if !ok { bad += 1 } }
        app.settings = Settings(); app.history = []
        func result(_ text: String) -> Dictation.Result {
            let b = SoundBuffer(); b.append((0..<32_000).map { i in Float(sin(Double(i) * 0.1)) * 0.01 })
            let raw = text.split(separator: " ").enumerated().map { LiveTranscript.Word(text: String($1), start: Double($0), end: Double($0) + 0.5, confidence: 0.9) }
            return Dictation.Result(text: text, seconds: 2, words: raw.count, releasedAt: 0, readyAt: 100, reused: false, sound: [], recording: b, raw: raw)
        }
        _ = app.add(result(""), "", note: "No words heard")
        let id = app.add(result("I sent it to Pemans yesterday."), "I sent it to Pemans yesterday.")
        wait(1)
        expect(app.history.allSatisfy { $0.voice == true } && app.voiceUsage.count == 2, "both recordings are kept, also the one without words", "\(app.voiceUsage)")

        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 620, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: HistoryView(app: app)); w.contentView!.layoutSubtreeIfNeeded(); wait(0.5)
        func fields(_ v: NSView) -> [NSView] { (v is NSTextField && (v as! NSTextField).isEditable ? [v] : []) + v.subviews.flatMap(fields) }
        let boxes = fields(w.contentView!).sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
        expect(boxes.count == 2, "an empty box under every item", "\(boxes.count)")
        func type(_ box: NSView, _ text: String) { w.makeFirstResponder(box); (w.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: 0, length: ((w.firstResponder as? NSTextView)?.string as NSString?)?.length ?? 0)); wait(0.3) }
        if let box = boxes.first {
            type(box, "Pamance"); expect(app.drafts[id] == "Pamance", "typing reaches the app", "\(app.drafts)")
            wait(1.6); expect(app.history.first { $0.id == id }?.meant == "Pamance" && app.settings.dictionary.isEmpty, "written down after a pause, nothing learned while still typing")
            (w.firstResponder as? NSTextView)?.insertNewline(nil); wait(0.8)
            expect(app.settings.dictionary == [.init(term: "Pamance", aliases: ["Pemans"])], "Return: the dictionary has it", "\(app.settings.dictionary)")
            print("        shown under the box:", app.fixed[id] ?? "nothing")
            let kept = app.voices.queue.sync { app.voices.note(id) }
            expect(kept?.meant == "Pamance" && kept?.full == "I sent it to Pamance yesterday", "saved next to the recording", "\(String(describing: kept?.full))")
            type(box, "I sent it to Pamanse yesterday."); app.commitDrafts(); wait(0.8)
            expect(app.settings.dictionary.map(\.term) == ["Pamanse"], "changed again: the first version is forgotten", "\(app.settings.dictionary)")
            app.undoLearned(id); expect(app.settings.dictionary.isEmpty && app.history.first { $0.id == id }?.meant != nil, "Undo empties the dictionary and keeps the correction")
            type(box, ""); app.commitDrafts(); wait(0.6)
            expect(app.history.first { $0.id == id }?.meant == nil && app.voices.queue.sync { app.voices.note(id)?.meant } == nil, "emptied: the correction is gone, the recording stays")
        }
        edits(app, result, wait, expect)
        // Quit in the middle of typing: at the next start it is learned.
        app.draft(id, "Pamance"); app.commitDrafts(); History.flush(); app.voices.queue.sync {}
        expect(History.load().first { $0.id == id }?.meant == "Pamance", "quitting right after typing loses nothing")
        wait(0.6)
        app.togglePlay(id); wait(0.4); expect(app.playing == id && app.player?.isPlaying == true, "it plays"); app.player?.volume = 0; app.togglePlay(id); expect(app.playing == nil, "and stops")
        expect(AppState.together(["A.", "B.", "A."]) == "A. B.", "two messages at once: both can be read, none twice")
        expect(AppState.short("Hello.") == "Hello." && AppState.short(String(repeating: "word ", count: 200)).count <= 101, "a long unsure text is shortened in the message")
        // "Raw audio" files share the protection, the limit and the delete buttons.
        app.voices.saveRaw([Float](repeating: 0.1, count: 16_000), limit: 5_000_000_000) { _ in }; app.countVoices(); wait(0.5)
        expect(app.voiceUsage.count == 3 && app.voiceUsage.raw == 1 && app.voiceSummary.contains("1 of them raw"), "a raw audio file is counted", app.voiceSummary)
        app.deleteRecordings(); wait(0.5)
        expect(app.voiceUsage == .init() && app.history.count == 2 && app.history.allSatisfy { $0.voice == nil }, "delete all recordings: every sound is gone, the texts stay", "\(app.voiceUsage)")
        let left = (try? FileManager.default.contentsOfDirectory(atPath: app.voices.rawFolder.path)) ?? []; expect(left.isEmpty, "also in the Recordings folder", "\(left)")
        app.clearHistory(recordings: true)
        let again = app.add(result("Hello there."), "Hello there."), gone = app.add(result("Bye."), "Bye."); wait(0.8); _ = again
        app.delete(gone); wait(0.4); expect(app.history.count == 1 && app.voiceUsage.count == 1, "one is deleted with its recording")
        app.clearHistory(recordings: false); wait(0.4); expect(app.history.isEmpty && app.voiceUsage.count == 1, "the list is cleared, the recordings stay")
        app.clearHistory(recordings: true); wait(0.4); expect(app.voiceUsage.count == 0, "delete everything")
        History.flush(); expect(History.load().isEmpty, "and it stays empty")
        print(bad == 0 ? "history: all right" : "history: \(bad) wrong"); exit(bad == 0 ? 0 : 1)
    }

    /// Dictate into a (made-up) box of another app, change the text there, and look at what the app makes of it.
    private static func edits(_ app: AppState, _ result: (String) -> Dictation.Result, _ wait: (Double) -> Void, _ expect: (Bool, String, String) -> Void) {
        final class Field: @unchecked Sendable { let lock = NSLock(); var v = ""; var text: String { get { lock.withLock { v } } set { lock.withLock { v = newValue } } } }
        let field = Field(), dictionary = app.settings.dictionary
        let box = EditWatcher.Box(same: { _ in true }, element: nil, value: { field.text })
        app.edits.onEdit = { id, was, now in MainActor.assumeIsolated { app.edited(id, was, now) } }
        app.settings.dictionary = []
        func say(_ text: String) -> UUID {
            let id = app.add(result(text), text), at = (field.text as NSString).length
            app.edits.pasted(id, text + " ", in: box, at: at)
            wait(0.05); field.text += text + " "; wait(0.5); return id           // the other app is a little slow
        }
        func item(_ id: UUID) -> HistoryItem? { app.history.first { $0.id == id } }
        // Fixed, and sent with Return at once.
        let one = say("Send it to Pemans today.")
        for t in ["Send it to  today. ", "Send it to Pam today. ", "Send it to Pamance today. "] { field.text = t; app.edits.key(isReturn: false); wait(0.12) }
        app.edits.key(isReturn: true); field.text = ""; wait(1.2)
        expect(app.settings.dictionary == [.init(term: "Pamance", aliases: ["Pemans"])], "fixed in the other app and sent at once: learned the first time", "\(app.settings.dictionary)")
        expect(item(one)?.meant == "Send it to Pamance today." && item(one)?.fromEdit == true, "the box in the history shows it", "\(String(describing: item(one)))")
        let kept = app.voices.queue.sync { app.voices.note(one) }
        expect(kept?.full == "Send it to Pamance today" && kept?.raw.isEmpty == false, "it is saved next to the recording", "\(String(describing: kept?.full))")
        if case .message(let m) = app.overlay.model.phase { print("        shown:", m) } else { expect(false, "it is said on the screen", "") }
        // Two sentences in one box; the first is only reworded, then something else is typed.
        let two = say("The meeting is on Monday."), three = say("Ask Maryanca to come.")
        for t in ["The big meeting is on Monday. Ask Maryanca to come. ", "The big meeting is on Tuesday. Ask Maryanca to come. ", "The big meeting is on Tuesday. Ask Marianka to come. ", "The big meeting is on Tuesday. Ask Marianka to come. And I wrote this myself. "] { field.text = t; app.edits.key(isReturn: false); wait(0.15) }
        wait(4.6)
        expect(item(two)?.meant == nil && item(two)?.fromEdit == nil, "only reworded: nothing is noted", "\(String(describing: item(two)?.meant))")
        expect(item(three)?.meant == "Ask Marianka to come.", "the second one was misheard", "\(String(describing: item(three)?.meant))")
        // Changed back: it had been right after all.
        field.text = "The big meeting is on Tuesday. Ask Maryanca to come. And I wrote this myself. "; wait(5)
        expect(item(three)?.meant == nil && !app.settings.dictionary.contains { $0.term == "Marianka" }, "put back: what was learned is forgotten", "\(app.settings.dictionary)")
        // A rule it made by itself spoils a sentence: fixing that takes the rule away.
        field.text = ""; wait(0.6)
        let four = say("The Pamance song is loud.")
        field.text = "The Pemans song is loud. "; wait(5)
        expect(app.settings.dictionary.first { $0.term == "Pamance" }?.aliases.isEmpty ?? true, "a wrong rule is taken back", "\(app.settings.dictionary)")
        // Typed by hand in the history: an edit elsewhere never overwrites it.
        app.draft(four, "The Pemans song was loud."); app.commitDrafts(); wait(0.5)
        app.edited(four, "The Pamance song is loud.", "The Pamanze song is loud."); expect(item(four)?.meant == "The Pemans song was loud.", "what was typed in the history stays", "\(String(describing: item(four)?.meant))")
        app.edits.finishNow(); app.settings.dictionary = dictionary; app.overlay.close()
        for id in [one, two, three, four] { app.delete(id) }; wait(0.4)
    }

    private static func pictures(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func shot<V: View>(_ name: String, _ v: V, _ size: CGSize, dark: Bool, back: Color) {
            let host = NSHostingView(rootView: v.frame(width: size.width, height: size.height).background(back).environment(\.colorScheme, dark ? .dark : .light))
            let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = host
            host.layoutSubtreeIfNeeded(); wait(0.4)
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        }
        let talk = "Can you move the launch to Thursday and tell the team that the new pricing page goes live first. Then check whether the checkout still works on the phone, because yesterday it was broken for two people and I want to see"
            .split(separator: " ").enumerated().map { i, w in LiveTranscript.Word(text: String(w), start: Double(i), end: Double(i) + 0.5, confidence: w == "checkout" ? 0.4 : 0.95) }
        let wave = (0..<OverlayModel.bars).map { Float(abs(sin(Double($0) * 0.9)) * 0.75 + 0.15) }
        for dark in [true, false] {
            let back = dark ? Color(white: 0.2) : Color(white: 0.92), n = dark ? "dark" : "light"
            func model(_ f: (OverlayModel) -> Void) -> OverlayModel { let m = OverlayModel(); m.phase = .listening; m.levels = wave; f(m); return m }
            shot("overlay-1-start-\(n)", OverlayView(model: model { $0.phase = .starting }), OverlayView.size, dark: dark, back: back)
            shot("overlay-2-words-\(n)", OverlayView(model: model { $0.show(Array(talk.prefix(8))); $0.show(Array(talk.prefix(11))) }), OverlayView.size, dark: dark, back: back)
            shot("overlay-3-long-\(n)", OverlayView(model: model { $0.show(Array(talk.dropLast(3))); $0.show(talk); $0.locked = true }), OverlayView.size, dark: dark, back: back)
            shot("overlay-4-message-\(n)", OverlayView(model: model { $0.phase = .message("There was no text box to type in. Your words are copied: press ⌘V where you want them.") }), OverlayView.size, dark: dark, back: back)
        }
        let app = AppState.shared
        app.settings = Settings()
        app.settings.dictionary = [.init(term: "Webvue"), .init(term: "T3 code"), .init(term: "Claude code"), .init(term: "Pamance", aliases: ["Pemans"]), .init(term: "gemini")]
        app.settings.snippets = [.init(trigger: "insert my email", expansion: "jane@example.com"), .init(trigger: "insert booking link", expansion: "https://cal.com/jane")]
        app.microphones = [MicDevice(id: 1, uid: "x", name: "MacBook Air Microphone")]
        app.micAllowed = .authorized; app.keyAllowed = true; app.modelState = .ready
        UserDefaults.standard.set(false, forKey: "advanced")
        var items = [
            HistoryItem(text: "Send the Pemans invoice to Marianna before lunch.", seconds: 3, ms: 90),
            HistoryItem(text: "Can you move the launch to Thursday and tell the team that the new pricing page goes live first?", seconds: 6, ms: 90),
            HistoryItem(text: "", seconds: 2, ms: 90, note: "No words heard"),
            HistoryItem(text: "Call Ann at 6:30.", seconds: 4, ms: 90, heard: "Call Bob, scratch that, call Ann at 6:30."),
        ]
        items[0].meant = "Send the Pamance invoice to Marianna before lunch."; items[0].learned = [.init(term: "Pamance", aliases: ["Pemans"], isNew: true)]; items[0].fromEdit = true
        for i in items.indices { items[i].voice = true; items[i].date = Date().addingTimeInterval(Double(-i) * 400 - 30) }
        app.history = items; app.voiceUsage.count = 214; app.voiceUsage.corrected = 9; app.voiceUsage.bytes = 61_000_000
        for dark in [true, false] { shot("history-\(dark ? "dark" : "light")", HistoryView(app: app), CGSize(width: 620, height: 620), dark: dark, back: Color(white: dark ? 0.12 : 0.97)) }
        shot("settings", SettingsView(app: app), CGSize(width: 620, height: 1380), dark: true, back: Color(white: 0.12))
        UserDefaults.standard.set(true, forKey: "advanced")
        shot("settings-advanced", SettingsView(app: app), CGSize(width: 620, height: 2810), dark: true, back: Color(white: 0.12))
        UserDefaults.standard.set(false, forKey: "advanced")
        app.micAllowed = .notDetermined; app.keyAllowed = false; app.handyRunning = true
        shot("settings-setup", SettingsView(app: app), CGSize(width: 620, height: 740), dark: false, back: Color(white: 0.95))
        exit(0)
    }
}
