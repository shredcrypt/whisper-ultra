import AppKit
import WhisperUltraKit
import SwiftUI

/// Checks of the parts that need the app itself. They use their own clipboard and draw into picture files: nothing on the screen.
@MainActor enum AppChecks {
    static func run(_ args: [String]) {
        NSApplication.shared.setActivationPolicy(.prohibited); OverlayWindow.onScreen = false
        if args.contains("--check-version") { version() } else if args.contains("--check-paste") { paste() } else if args.contains("--check-history") { history() } else { pictures(URL(fileURLWithPath: args.first { !$0.hasPrefix("-") && $0 != args[0] }!), chinese: args.contains("--chinese")) }
    }
    private static func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    /// For what is done in the background: a busy Mac gets up to half a minute more.
    private static func soon(_ ok: @autoclosure () -> Bool) -> Bool { for _ in 0..<300 where !ok() { wait(0.1) }; return ok() }

    /// The real answer for this copy: asks GitHub, then looks for a newer copy in its place for as many seconds as WAIT says.
    private static func version() {
        let c = AppState.shared.version; c.look()
        for _ in 0..<80 where c.state == .checking { wait(0.2) }
        print(c.state); fflush(stdout)
        if let s = ProcessInfo.processInfo.environment["WAIT"].flatMap(Double.init) { wait(s); c.look(); print(c.state) }
        // Updates the copy that this was started from, the way it does by itself, but doesn't open it.
        if ProcessInfo.processInfo.environment["UPDATE"] != nil {
            for _ in 0..<600 where c.state != .reopen { if case .failed = c.state { break }; c.tick(on: true, away: true); wait(0.2) }
            print(c.state)
        }
        exit(0)
    }
    private static func paste() {
        let board = NSPasteboard(name: .init("whisper-ultra.check.\(getpid())")), p = Paster(board: board)
        var bad = 0
        func expect(_ ok: Bool, _ what: String, _ more: String = "") { print(ok ? "ok     " : "WRONG  ", what, ok ? "" : more); if !ok { bad += 1 } }
        func own(_ s: String) { board.clearContents(); board.setString(s, forType: .string); board.setData(Data([1, 2, 3]), forType: .init("test.custom")) }

        p.isStuck = { false }; own("old"); p.remember()
        var got: String?, taken: Paster.Outcome?
        p.press = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { got = board.string(forType: .string) } }   // a slow app
        p.paste("hello ") { taken = $0 }
        wait(1.6)
        expect(got == "hello ", "a slow app still gets the text"); expect({ if case .taken = taken { true } else { false } }(), "it is noticed that the text was taken")
        expect(board.string(forType: .string) == "old" && board.data(forType: .init("test.custom")) == Data([1, 2, 3]), "the old clipboard comes back whole")

        p.press = { got = board.string(forType: .string) }
        p.remember(); p.paste("second ") { _ in }; wait(1.1)
        expect(got == "second " && board.string(forType: .string) == "old", "twice in a row")
        var all = ""
        p.press = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { all += board.string(forType: .string) ?? "?" } }
        p.paste("a") { _ in }; p.paste("b") { _ in }; p.paste("c") { _ in }; wait(3.8)
        expect(all == "abc" && board.string(forType: .string) == "old", "three at once in a slow app: each arrives once, in order, and the old clipboard comes back")

        var link: String?
        p.press = { link = board.string(forType: .fileURL) }
        p.paste(file: URL(fileURLWithPath: "/tmp/a b.wav")) { taken = $0 }; wait(1.1)
        expect(link == "file:///tmp/a%20b.wav" && board.string(forType: .string) == "old", "a recording is pasted as a file, and the old clipboard comes back")
        p.press = { got = board.string(forType: .string) }

        p.passwordStays = 0.5; own("secret"); board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType")); p.remember()
        p.paste("words") { _ in }; wait(0.9)
        expect(got == "words" && board.string(forType: .string) == "secret", "a copied password comes back, too"); wait(1.0)
        expect(board.string(forType: .string) == nil, "and does not stay there for ever")
        own("old"); p.remember(); p.forget(); p.paste("again") { _ in }; wait(1.1)
        expect(got == "again" && board.string(forType: .string) == "old", "a dictation without a text before it: the clipboard still comes back")

        // An hour of talking: the lines are the same as when all of them are worked out anew.
        var talk: [LiveTranscript.Word] = [], same = true, longest = 0.0
        func ownMs() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }      // its own work: other checks run at the same time
        for i in 0..<9000 {
            talk.append(.init(text: ["the", "quick", "meeting", "about", "our", "budget,", "moved", "to", "Thursday."][i * 7 % 9], start: Double(i), end: Double(i) + 0.5, confidence: 1))
            guard i % 450 == 3 else { continue }
            if i % 900 == 3, talk.count > 40 { talk[talk.count - 30].text = "nobody" }
            let t = ownMs(), l = LiveWords.newLines(talk); if i > 900 { longest = max(longest, ownMs() - t) }
            if l != LiveWords.lines(talk) { same = false }
        }
        expect(same && longest < 20, "the live words of an hour break into the same lines, and at once", String(format: "%.1f ms", longest))

        p.paste("c") { _ in }; own("new"); wait(0.8)
        expect(board.string(forType: .string) == "new", "something copied meanwhile is left alone")

        // A clipboard manager reads it at once, the app itself only later.
        var at = 5
        p.press = { _ = board.string(forType: .string); DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { got = board.string(forType: .string); at = 9 } }
        own("old"); got = nil; p.paste("late ", landed: { at != 5 }) { _ in }; wait(0.7)
        expect(board.string(forType: .string) == "late ", "a clipboard manager was quicker than the app: the text stays until the cursor moves"); wait(0.6)
        expect(got == "late " && board.string(forType: .string) == "old", "the app gets the text, and then the old clipboard is back", "\(got ?? "nothing")")
        // An app that hangs for a while.
        var stuck = true
        p.isStuck = { stuck }; p.press = { DispatchQueue.main.asyncAfter(deadline: .now() + 3.8) { got = board.string(forType: .string); stuck = false } }
        got = nil; taken = nil; p.paste("hung ") { taken = $0 }; wait(3); expect(taken == nil, "an app that hangs gets longer"); wait(2)
        expect(got == "hung " && { if case .taken = taken { true } else { false } }() && board.string(forType: .string) == "old", "and takes the text when it is itself again"); p.isStuck = { false }

        // A clipboard manager read it at once, and the app is stuck: no old clipboard may come out of it.
        stuck = true; p.isStuck = { stuck }
        p.press = { _ = board.string(forType: .string); DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { got = board.string(forType: .string); stuck = false } }
        own("old"); got = nil; p.paste("slow ") { _ in }; wait(4.2)
        expect(got == "slow " && board.string(forType: .string) == "old", "read by a clipboard manager while the app is stuck: the app still gets the text", "\(got ?? "nothing")"); p.isStuck = { false }
        // Only a clipboard manager took it, and there was no text box.
        var said: [Paster.Outcome] = []
        p.press = { _ = board.string(forType: .string) }; p.paste("no box", nowhere: { true }) { said.append($0) }; wait(1.2)
        expect(said.count == 2 && said.last == .copied && board.string(forType: .string) == "no box" && !p.isBusy, "only a clipboard manager took it: it stays on the clipboard and is reported", "\(said)")
        // Made when its turn comes: the one before it is there by then.
        own("old"); var typed = ""
        p.press = { typed += board.string(forType: .string) ?? "?" }
        for w in ["One.", "Two."] { p.paste(making: { typed.isEmpty ? w : " " + w }) { _ in } }; wait(2)
        expect(typed == "One. Two.", "a text that waited looks at the cursor when its turn comes", typed)
        // Quitting right after a dictation.
        p.press = { got = board.string(forType: .string) }; p.paste("bye ") { _ in }; wait(0.05); p.finishNow()
        expect(got == "bye " && board.string(forType: .string) == "old" , "quitting: the old clipboard is back at once"); wait(1)
        p.press = {}; board.clearContents(); board.setString("old", forType: .string); p.paste(file: URL(fileURLWithPath: "/tmp/a b.wav")) { _ in }; p.finishNow()
        expect(board.string(forType: .fileURL) == "file:///tmp/a%20b.wav", "quitting before anybody took a recording: it stays on the clipboard", "\(board.string(forType: .fileURL) ?? "nothing")")
        var turns: [Paster.Outcome] = []; p.paste("one") { turns.append($0) }; p.paste("two") { turns.append($0) }; p.giveUp()
        expect(turns == [.locked], "the screen is locked: the one that waited is told so", "\(turns)"); p.finishNow()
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
        // Reopening: waits for the old copy to close, then opens the new one. Tried with a tiny stand-in app that shows nothing.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("whisper-ultra-reopen-\(getpid())"), fake = dir.appendingPathComponent("It's a Test.app"), out = dir.appendingPathComponent("opened")
        let bin = fake.appendingPathComponent("Contents/MacOS/run")
        try? FileManager.default.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data("#!/bin/sh\necho \"$@\" > \"$(dirname \"$0\")/../../../opened\"\n".utf8).write(to: bin)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        try? PropertyListSerialization.data(fromPropertyList: ["CFBundleExecutable": "run", "CFBundleIdentifier": "whisper-ultra.reopen-test", "CFBundlePackageType": "APPL", "LSUIElement": true], format: .xml, options: 0).write(to: fake.appendingPathComponent("Contents/Info.plist"))
        let oldCopy = Process(); oldCopy.executableURL = URL(fileURLWithPath: "/bin/sleep"); oldCopy.arguments = ["1.5"]; try? oldCopy.run()
        try? VersionCheck.reopener(pid: oldCopy.processIdentifier, app: fake.path).run()
        wait(1); expect(!FileManager.default.fileExists(atPath: out.path), "reopening waits until the old copy has closed")
        for _ in 0..<40 where !FileManager.default.fileExists(atPath: out.path) { wait(0.25) }
        wait(0.2); expect((try? String(contentsOf: out, encoding: .utf8)) == "--show\n", "then opens the new one with its window")
        try? FileManager.default.removeItem(at: out)
        try? VersionCheck.reopener(pid: oldCopy.processIdentifier, app: fake.path, window: false).run()
        for _ in 0..<40 where !FileManager.default.fileExists(atPath: out.path) { wait(0.25) }
        wait(0.2); expect((try? String(contentsOf: out, encoding: .utf8)) == "\n", "after updating by itself it opens without its window")
        try? FileManager.default.removeItem(at: dir)
        print(bad == 0 ? "app: all right" : "app: \(bad) wrong"); exit(bad == 0 ? 0 : 1)
    }

    /// Speak (made-up sound), type a correction into the real box, leave it, and look at what is kept and learned. Nothing on the screen.
    private static func history() {
        guard ProcessInfo.processInfo.environment["WHISPER_ULTRA_HOME"] != nil else { print("needs WHISPER_ULTRA_HOME: it must not touch the real history"); exit(1) }
        let app = AppState.shared; var bad = 0
        func expect(_ ok: Bool, _ what: String, _ more: String = "") { print(ok ? "ok     " : "WRONG  ", what, ok ? "" : more); if !ok { bad += 1 } }
        AppLanguage.showsChinese = false
        app.settings = Settings(); app.history = []
        func result(_ text: String) -> Dictation.Result {
            let b = SoundBuffer(); b.append((0..<32_000).map { i in Float(sin(Double(i) * 0.1)) * 0.01 })
            let raw = text.split(separator: " ").enumerated().map { LiveTranscript.Word(text: String($1), start: Double($0), end: Double($0) + 0.5, confidence: 0.9) }
            return Dictation.Result(text: text, seconds: 2, words: raw.count, releasedAt: 0, readyAt: 100, reused: false, sound: [], recording: b, raw: raw)
        }
        _ = app.add(result(""), "", note: "No words heard")
        let id = app.add(result("I sent it to Pemans yesterday."), "I sent it to Pemans yesterday.")
        for _ in 0..<50 where app.voiceUsage.count < 2 || !app.history.allSatisfy({ $0.voice == true }) { wait(0.2) }      // a busy Mac takes longer
        expect(soon(app.history.allSatisfy { $0.voice == true } && app.voiceUsage.count == 2), "both recordings are kept, also the one without words", "\(app.voiceUsage)")

        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 620, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: HistoryView(app: app)); w.contentView!.layoutSubtreeIfNeeded(); wait(0.5)
        func fields(_ v: NSView) -> [NSView] { (v is NSTextField && (v as! NSTextField).isEditable ? [v] : []) + v.subviews.flatMap(fields) }
        let boxes = fields(w.contentView!).sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
        expect(boxes.count == 2, "an empty box under every item", "\(boxes.count)")
        func type(_ box: NSView, _ text: String) { w.makeFirstResponder(box); (w.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: 0, length: ((w.firstResponder as? NSTextView)?.string as NSString?)?.length ?? 0)); wait(0.3) }
        if let box = boxes.first {
            type(box, "Pamance"); expect(app.drafts[id] == "Pamance", "typing reaches the app", "\(app.drafts)")
            wait(1.6); expect(soon(app.history.first { $0.id == id }?.meant == "Pamance" && app.settings.dictionary.isEmpty), "written down after a pause, nothing learned while still typing")
            (w.firstResponder as? NSTextView)?.insertNewline(nil); wait(0.8)
            expect(soon(app.settings.dictionary == [.init(term: "Pamance", aliases: ["Pemans"])]), "Return: the dictionary has it", "\(app.settings.dictionary)")
            print("        shown under the box:", app.fixed[id] ?? "nothing")
            let kept = app.voices.queue.sync { app.voices.note(id) }
            expect(soon(kept?.meant == "Pamance" && kept?.full == "I sent it to Pamance yesterday"), "saved next to the recording", "\(String(describing: kept?.full))")
            type(box, "I sent it to Pamanse yesterday."); app.commitDrafts(); wait(0.8)
            expect(soon(app.settings.dictionary.map(\.term) == ["Pamanse"]), "changed again: the first version is forgotten", "\(app.settings.dictionary)")
            app.undoLearned(id); expect(app.settings.dictionary.isEmpty && app.history.first { $0.id == id }?.meant != nil, "Undo empties the dictionary and keeps the correction")
            type(box, ""); app.commitDrafts(); wait(0.6)
            expect(soon(app.history.first { $0.id == id }?.meant == nil && app.voices.queue.sync { app.voices.note(id)?.meant } == nil), "emptied: the correction is gone, the recording stays")
        }
        edits(app, result, wait, expect)
        voice(app, result, wait, expect)
        // Quit in the middle of typing: at the next start it is learned.
        app.draft(id, "Pamance"); app.commitDrafts(); History.flush(); app.voices.queue.sync {}
        expect(soon(History.load().first { $0.id == id }?.meant == "Pamance"), "quitting right after typing loses nothing")
        wait(0.6)
        app.togglePlay(id); expect(soon(app.playing == id && app.player?.isPlaying == true), "it plays"); app.player?.volume = 0; app.togglePlay(id); expect(app.playing == nil, "and stops")
        expect(AppState.together(["A.", "B.", "A."]) == "A. B.", "two messages at once: both can be read, none twice")
        expect(AppState.short("Hello.") == "Hello." && AppState.short(String(repeating: "word ", count: 200)).count <= 101, "a long unsure text is shortened in the message")
        // "Raw audio" files share the protection, the limit and the delete buttons.
        app.voices.saveRaw([Float](repeating: 0.1, count: 16_000), limit: 5_000_000_000) { _ in }; app.countVoices(); wait(0.5)
        expect(soon(app.voiceUsage.count == 3 && app.voiceUsage.raw == 1 && app.voiceSummary.contains("1 of them raw")), "a raw audio file is counted", app.voiceSummary)
        app.deleteRecordings(); wait(0.5)
        expect(soon(app.voiceUsage == .init() && app.history.count == 2 && app.history.allSatisfy { $0.voice == nil }), "delete all recordings: every sound is gone, the texts stay", "\(app.voiceUsage)")
        let left = (try? FileManager.default.contentsOfDirectory(atPath: app.voices.rawFolder.path)) ?? []; expect(left.isEmpty, "also in the Recordings folder", "\(left)")
        app.clearHistory(recordings: true)
        let again = app.add(result("Hello there."), "Hello there."), gone = app.add(result("Bye."), "Bye."); wait(0.8); _ = again; _ = soon(app.voiceUsage.count == 2)
        app.delete(gone); wait(0.4); expect(soon(app.history.count == 1 && app.voiceUsage.count == 1), "one is deleted with its recording")
        app.clearHistory(recordings: false); wait(0.4); expect(soon(app.history.isEmpty && app.voiceUsage.count == 1), "the list is cleared, the recordings stay")
        app.clearHistory(recordings: true); wait(0.4); expect(soon(app.voiceUsage.count == 0), "delete everything")
        History.flush(); expect(History.load().isEmpty, "and it stays empty")
        aside(app, result, wait, expect)
        print(bad == 0 ? "history: all right" : "history: \(bad) wrong"); exit(bad == 0 ? 0 : 1)
    }

    /// The screen is locked in the middle: kept, not typed.
    private static func aside(_ app: AppState, _ result: (String) -> Dictation.Result, _ wait: (Double) -> Void, _ expect: (Bool, String, String) -> Void) {
        let board = NSPasteboard(name: .init("whisper-ultra.aside.\(getpid())")), real = app.paster
        app.paster = Paster(board: board); defer { app.paster = real; board.releaseGlobally() }
        // Not what is in front of the cursor on the real screen: in the middle of a sentence there, the first word would get a small letter.
        let aware = app.settings.contextAware; app.settings.contextAware = false; defer { app.settings.contextAware = aware }
        nonisolated(unsafe) var pressed = 0
        app.paster.press = { pressed += 1 }
        func said(_ text: String, _ at: Double) -> Dictation.Result { var r = result(text); r.releasedAt = at; r.readyAt = at + 100; return r }
        app.setAside("check"); let at = app.asideAt
        app.paste(said("Said before the lock.", at), "Said before the lock."); wait(0.3)
        expect(soon(app.history.first?.text == "Said before the lock." && app.history.first?.note == "Not typed" && pressed == 0 && board.string(forType: .string) == nil), "the screen was locked: in the history, not typed", "\(String(describing: app.history.first)) \(pressed)")
        app.paste(said("One.", at + 1), "One."); app.paste(said("Two.", at + 2), "Two."); app.setAside("check"); wait(0.3)
        expect(soon(pressed == 1 && app.history.first?.text == "Two." && app.history.first?.note == "Not typed"), "what waits behind another one is not typed either", "\(pressed) \(String(describing: app.history.first))")
        _ = board.string(forType: .string); wait(1.1); _ = soon(!app.paster.isBusy); app.overlay.close()
        app.paste(said("Back again.", nowMs()), "Back again."); wait(0.1)
        expect(soon(pressed == 2), "afterwards it types as before", "\(pressed)"); _ = board.string(forType: .string); wait(1.1); _ = soon(!app.paster.isBusy)
        // Without full stops and commas: the text box, the history and the clipboard all get the same.
        app.settings.marks = .nowhere
        app.paste(said("Sorry, running late.", nowMs()), "Sorry, running late."); _ = soon(pressed == 3); wait(0.1)
        let bare = board.string(forType: .string) ?? "-"; wait(1.1); _ = soon(!app.paster.isBusy)
        expect(soon(bare.trimmingCharacters(in: .whitespaces) == "Sorry running late" && app.history.first?.text == "Sorry running late"), "full stops and commas are left out where that was chosen", "\(bare) \(String(describing: app.history.first?.text))")
        app.settings.marks = .everywhere; pressed = 2
        // The text took a while, and another app is in front by then.
        let front = app.front; defer { app.front = front }
        let id = UUID(), about = Dictation.About(test: false, recording: false, sessionID: id)
        func told(_ part: String) -> Bool { if case .message(let m) = app.overlay.model.phase { m.contains(part) } else { false } }
        app.front = { _ in Place(pid: 1) }; app.handle(.finishing, about); app.front = { _ in Place(pid: 2) }
        app.handle(.finished(said("For the first app.", nowMs())), about); wait(0.3)
        expect(soon(pressed == 2 && app.history.first?.text == "For the first app." && app.history.first?.note == "Not typed: copied to clipboard" && board.string(forType: .string) == "For the first app." && told("somewhere else")),
               "another app came to the front: copied, not typed", "\(pressed) \(String(describing: app.history.first)) \(app.overlay.model.phase)"); app.overlay.close()
        app.front = { _ in Place(pid: 1) }; app.handle(.finishing, about); app.handle(.finished(said("The same app.", nowMs())), about); wait(0.1)
        expect(soon(pressed == 3), "the same app: typed", "\(pressed)"); _ = board.string(forType: .string); wait(1.1); _ = soon(!app.paster.isBusy)
        // The one before was still on its way, and the front changed only then.
        app.front = { _ in Place(pid: 1) }; app.handle(.finishing, about); app.handle(.finished(said("First.", nowMs())), about)
        app.handle(.finishing, about); app.handle(.finished(said("Second.", nowMs())), about); app.front = { _ in Place(pid: 2) }
        _ = board.string(forType: .string); wait(1.1); _ = soon(!app.paster.isBusy)
        expect(soon(pressed == 4 && app.history.first?.text == "Second." && app.history.first?.note == "Not typed: copied to clipboard" && board.string(forType: .string) == "Second." && told("somewhere else")),
               "it had to wait, and another app came to the front meanwhile: copied, not typed", "\(pressed) \(String(describing: app.history.first)) \(app.overlay.model.phase)"); app.overlay.close()
        // The same app, another chat: only when both the box and the window or tab are others.
        func box(_ n: pid_t) -> AXUIElement { AXUIElementCreateApplication(n) }
        func spot(_ b: pid_t, _ w: pid_t, _ t: String) -> Place { Place(pid: 1, box: box(b), window: box(w), title: t) }
        let start = spot(10, 20, "(2) Anna - Chat")
        expect(!spot(11, 20, "Tom - Chat").isSame(as: start) && !spot(11, 21, "Anna - Chat").isSame(as: start), "another tab or window of the same app is another place", "")
        expect(spot(11, 20, "(3) Anna - Chat").isSame(as: start) && spot(10, 20, "Sent - Chat").isSame(as: start) && Place(pid: 1).isSame(as: start), "a box made anew, a new title and an app that says nothing are not", "")
        // Somebody clicked or typed since: less is enough.
        func acted(_ p: Place, _ role: String = "AXTextArea", _ f: CGRect = CGRect(x: 300, y: 700, width: 500, height: 40)) -> Place { var p = p; p.actedAt = nowMs() + 1000; p.role = role; p.frame = f; return p }
        var mail = start; mail.role = "AXTextArea"; mail.frame = CGRect(x: 300, y: 700, width: 500, height: 40)
        expect(!acted(spot(10, 20, "Tom - Chat")).isSame(as: mail) && acted(spot(10, 20, "(3) Anna - Chat")).isSame(as: mail) && acted(spot(10, 20, "Anna - Chat — Edited")).isSame(as: mail), "clicked, and the same box has another title: another chat", "")
        expect(!acted(spot(10, 20, "Ticket 1042")).isSame(as: spot(10, 20, "Ticket 1041")), "clicked: another number is another ticket", "")
        expect(!acted(spot(11, 20, "Anna - Chat"), "AXTextField", CGRect(x: 300, y: 90, width: 500, height: 24)).isSame(as: mail) && acted(spot(11, 20, "Anna - Chat"), "AXTextArea", CGRect(x: 300, y: 640, width: 500, height: 100)).isSame(as: mail), "clicked: another box in the same window is another place, the same one made anew is not", "")
        var gone = Place(pid: 1); gone.actedAt = nowMs() + 1000
        expect(!gone.isSame(as: Place(pid: 1)) && !gone.isSame(as: mail), "clicked, in an app that does not say where the cursor is: it may be anywhere", "")
        var shell = acted(spot(10, 20, "make build")); shell.isTerminal = true
        expect(shell.isSame(as: spot(10, 20, "zsh")) && !acted(spot(10, 20, "make build")).isSame(as: spot(10, 20, "zsh")), "a terminal has what runs in it as its title: the same place", "")
        func clicked(_ x: CGFloat, _ y: CGFloat) -> Place { var p = acted(spot(10, 20, "Anna - Chat")); p.clickedAt = p.actedAt; p.pointer = CGPoint(x: x, y: y); return p }
        expect(!clicked(80, 300).isSame(as: mail) && clicked(420, 720).isSame(as: mail) && clicked(280, 715).isSame(as: mail), "clicked on the list at the side: another chat; in the box or right next to it: the same", "")
        expect(Place.exact("Anna, 1 new item - Chat") == Place.exact("Anna, 12 new items - Chat") && Place.exact("3 unread messages") == Place.exact("4 unread messages") && Place.exact("Room 3") != Place.exact("Room 4"), "a title that counts what is new is the same one", "")
        app.front = { _ in start }; app.handle(.finishing, about); wait(0.5); app.front = { closely in closely ? spot(11, 20, "Tom - Chat") : Place(pid: 1) }
        app.handle(.finished(said("For Anna only.", nowMs())), about); wait(0.3)
        expect(soon(pressed == 4 && app.history.first?.text == "For Anna only." && board.string(forType: .string) == "For Anna only." && told("somewhere else")), "another chat in the same app by then: copied, not typed", "\(pressed) \(app.overlay.model.phase)"); app.overlay.close()
        app.front = front; app.clearHistory(recordings: true); app.overlay.close(); wait(0.3)

        // Its sound was on the disk, in case the app is ended: it goes once the text is there, and not before.
        let sound = SoundBuffer(); sound.append([Float](repeating: 0.1, count: 32_000))
        let began = Date(timeIntervalSinceNow: -100), old = Date(timeIntervalSinceNow: -5000)
        func long(_ text: String, _ d: Date) -> Dictation.Result { var r = result(text); r.said = d; r.soundIsKept = true; r.recording = nil; return r }
        AppState.sounds.keep(sound, date: began, busy: true)
        app.add(long("A long one.", began), "A long one."); History.flush()
        expect(AppState.sounds.all().isEmpty && History.load().first?.text == "A long one.", "written down: its sound is not needed any more", "\(AppState.sounds.all())")
        let folder = Settings.folder.path, fm = FileManager.default
        AppState.sounds.keep(sound, date: old, busy: true)
        try? fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        app.add(long("No space for it.", old), "No space for it.", note: "Not typed"); wait(0.3)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        expect(soon(AppState.sounds.all().count == 1 && told("disk is full")), "it could not be written: the sound stays, and it says so", "\(AppState.sounds.all()) \(app.overlay.model.phase)"); app.overlay.close()
        AppState.sounds.delete(old); app.clearHistory(recordings: true); wait(0.3)
        // Found at the next start.
        final class Safe: @unchecked Sendable { var n = 0 }
        let safe = Safe(); func done() { safe.n += 1 }
        app.add(result("Newer."), "Newer."); app.found(result("From before the crash."), old, unsure: false) { if $0 { safe.n += 1 } }; wait(0.2)
        expect(soon(app.history.map(\.text) == ["Newer.", "From before the crash."] && app.history.last?.note == "Not typed" && app.history.last?.guest == true && safe.n == 1 && told("could only be read now")), "from before a crash: in the history at its own time, and it says so", "\(app.history) \(safe.n)")
        app.found(result("From before the crash."), old, unsure: false) { if $0 { safe.n += 1 } }; wait(0.2)
        expect(soon(app.history.count == 2 && safe.n == 2), "the same one again: there is only one", "\(app.history.count) \(safe.n)")
        app.add(result(""), "", note: "The speech model was not ready"); app.found(result("Now it is."), Date(timeIntervalSinceNow: -2), unsure: false) { if $0 { safe.n += 1 } }; wait(0.2)
        expect(soon(app.history.count == 3 && app.history.first?.text == "Now it is." && safe.n == 3), "one that was there without its text gets it", "\(app.history)")
        // Two short ones right after each other: each has its own time, so neither is taken for the other.
        app.clearHistory(recordings: true); wait(0.2); let a = Date(timeIntervalSinceNow: -20), b = Date(timeIntervalSinceNow: -12)
        var typed = result("Yes, on Friday."); typed.said = a; app.add(typed, "Yes, on Friday."); app.found(result("No, not her."), b, unsure: false) { if $0 { safe.n += 1 } }; wait(0.2)
        expect(soon(app.history.count == 2 && app.history.contains { $0.text == "No, not her." } && safe.n == 4), "found later, and as long as the one before it: it is still its own", "\(app.history.map(\.text))")
        app.found(result("Yes, on Friday."), a, unsure: false) { if $0 { safe.n += 1 } }; wait(0.2); expect(soon(app.history.count == 2 && safe.n == 5), "and the one that is there is not there twice", "\(app.history.map(\.text))")
        app.clearHistory(recordings: true); app.overlay.close(); wait(0.3)
    }

    /// "Only my voice": what the app says, keeps and puts back. The listening itself is in `WhisperUltraCheck voice`.
    private static func voice(_ app: AppState, _ result: (String) -> Dictation.Result, _ wait: (Double) -> Void, _ expect: (Bool, String, String) -> Void) {
        let board = NSPasteboard(name: .init("whisper-ultra.voice.\(getpid())")), about = Dictation.About(test: false, recording: false, sessionID: nil), real = app.paster
        app.paster = Paster(board: board); defer { app.paster = real; board.releaseGlobally() }
        nonisolated(unsafe) var asked = 0
        app.readAgain = { x, done in asked = x.count; done("Good morning everybody.") }
        func said(_ part: String) -> Bool { if case .message(let m) = app.overlay.model.phase { m.contains(part) } else { false } }
        func others(_ text: String, _ s: Double, kept: Bool) -> Dictation.Result { var r = result(text); r.others = s; r.whole = r.recording; if !kept { r.recording = nil }; return r }
        let before = app.history.count
        for kept in [true, false] {
            app.handle(.stranger(others("Morning everybody.", 2, kept: kept)), about); wait(0.6)
            guard let h = app.history.first, app.history.count > before else { expect(false, "somebody else is in the history", ""); return }
            expect(h.text == "Morning everybody." && h.note == "Not typed: another voice" && h.others == 2 && board.string(forType: .string) == nil, "somebody else: not typed, in the history", "\(h)")
            expect(soon(said("didn't sound like you")), "and it is said on the screen", "\(app.overlay.model.phase)")
            expect(app.canPutBack(h), kept ? "it can be put back from the recording" : "also when no recordings are kept", "")
            app.thatWasMe(h.id); wait(0.6); _ = soon(app.history.first?.text == "Good morning everybody.")
            let now = app.history.first
            expect(asked == 32_000 && now?.id == h.id && now?.text == "Good morning everybody." && now?.others == nil && !app.canPutBack(now!), "“That was me”: all of it was read again and is in the history", "\(asked) \(String(describing: now))")
            expect(soon(board.string(forType: .string) == "Good morning everybody." && said("is back and copied")), "copied, and said on the screen", "\(app.overlay.model.phase)")
            if kept { let n = app.voices.queue.sync { app.voices.note(h.id) }; expect(n?.text == "Good morning everybody." && n?.others == nil, "also next to the recording", "\(String(describing: n))") }
            app.delete(h.id); board.clearContents()
        }
        let count = app.history.count
        app.handle(.drowned(others("Dancing in the moonlight.", 2, kept: true)), about); wait(0.3)
        expect(soon(app.history.first?.note == "Not typed: too loud to hear you" && board.string(forType: .string) == nil && said("couldn't hear you") && said("What I did catch")), "only a song could be heard: not typed, in the history, and it says what helps", "\(app.overlay.model.phase)")
        if app.history.count > count { app.delete(app.history[0].id) }
        let empty = app.history.count; app.handle(.wordless(others("", 2, kept: true), "Too loud to hear you"), about); wait(0.4)
        expect(soon(app.history.count == empty + 1) && app.history[0].note == "Too loud to hear you" && app.canPutBack(app.history[0]), "no words at all: “That was me” is there too", "\(app.history[0])")
        if app.history.count > empty { app.thatWasMe(app.history[0].id); wait(0.6); expect(soon(app.history[0].text == "Good morning everybody.") && app.history[0].note == "Put back", "and it reads everything again", "\(app.history[0])"); app.delete(app.history[0].id); board.clearContents() }
        app.overlay.close(); app.handle(.drowned(nil), about); wait(0.2)
        expect(soon(app.history.count == count && said("couldn't hear you") && !said("What I did catch")), "nothing at all could be heard: it says so", "\(app.overlay.model.phase)"); app.overlay.close()
        let part = app.add(others("I will be there.", 3.4, kept: true), "I will be there.")
        expect(soon(app.history.first?.note == "Left out 3 s of another voice" && app.canPutBack(app.history[0])), "partly somebody else: the history says how much", "\(app.history[0])")
        app.readAgain = { _, done in done(nil) }; app.thatWasMe(part); wait(0.5)
        expect(soon(app.history.first?.text == "I will be there." && app.history.first?.others != nil && said("try again")), "when it doesn't work, it says so and nothing is lost", "\(app.overlay.model.phase)")
        wait(0.4); app.delete(part)
        app.settings.onlyMyVoice = false; let guest = app.add(result("Hello from a guest."), "Hello from a guest."); wait(0.5)
        expect(soon(app.voices.queue.sync { app.voices.note(guest)?.guest } == true), "switched off: marked as a guest, never learned from later", "")
        let words = app.settings.dictionary
        app.edited(guest, "Hello from a guest.", "Hello from a Gestovic."); wait(0.4)
        expect(app.settings.dictionary == words && app.history.first?.meant == nil, "a guest's edit teaches nothing", "\(app.settings.dictionary)")
        app.settings.onlyMyVoice = true
        app.draft(guest, "Hello from a Gestovic."); app.commitDrafts(); wait(0.6)
        expect(soon(app.settings.dictionary == words && app.history.first?.meant == "Hello from a Gestovic." && app.fixed[guest]?.contains("was off") == true), "typed in the history: kept, not learned, and it says why", "\(app.settings.dictionary) \(app.fixed[guest] ?? "nothing")")
        app.delete(guest)
        let mine = app.add(result("Hello from a guest."), "Hello from a guest."); wait(0.5); app.edited(mine, "Hello from a guest.", "Hello from a Gestovic."); wait(0.6)
        expect(soon(app.settings.dictionary != words), "the same edit of your own words does teach", "\(app.settings.dictionary)"); app.settings.dictionary = words; app.delete(mine); app.overlay.close(); wait(0.3)
        app.settings.onlyMyVoice = true
        app.ownVoiceChanged(.learning(0.9)); app.ownVoiceChanged(.knows(3)); expect(soon(said("I know your voice now")), "it says when it knows the voice", "")
        app.ownVoiceChanged(.failed("It broke.")); expect(soon(said("It broke. You can try again in Settings.")), "and when something is wrong", "")
        app.ownVoiceChanged(.off); app.overlay.close(); wait(0.3)
        app.sayOwnVoice = true; app.ownVoiceChanged(.downloading); app.ownVoiceChanged(.learning(0)); expect(soon(said("getting to know your voice")), "switched on while the model still has to come: said once it works", "\(app.overlay.model.phase)")
        app.ownVoiceChanged(.off); app.overlay.close(); wait(0.3)
    }

    /// Dictate into a (made-up) box of another app, change the text there, and look at what the app makes of it.
    private static func edits(_ app: AppState, _ result: (String) -> Dictation.Result, _ wait: (Double) -> Void, _ expect: (Bool, String, String) -> Void) {
        final class Field: @unchecked Sendable { let lock = NSLock(); var v = "", c: Int?; var cursor: Int? { get { lock.withLock { c } } set { lock.withLock { c = newValue } } }; var text: String { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
            var n = 0; var reads: Int { lock.withLock { n } }; func read() -> String { lock.withLock { n += 1; return v } } }
        let field = Field(), dictionary = app.settings.dictionary
        let box = EditWatcher.Box(same: { _ in true }, element: nil, value: { field.read() }, cursor: { field.cursor })
        app.edits.onEdit = { id, was, now, early in MainActor.assumeIsolated { app.edited(id, was, now, early: early) } }
        app.settings.dictionary = []
        /// What is in the box now has been looked at; a busy Mac takes longer.
        func seen(_ s: Double) { wait(0.05); let n = field.reads; wait(s - 0.05); _ = soon(field.reads > n) }
        func say(_ text: String) -> UUID {
            let id = app.add(result(text), text), at = (field.text as NSString).length
            app.edits.pasted(id, text + " ", in: box, at: at)
            wait(0.05); field.text += text + " "; seen(0.5); return id           // the other app is a little slow
        }
        func item(_ id: UUID) -> HistoryItem? { app.history.first { $0.id == id } }
        // Fixed, and sent with Return at once.
        let one = say("Send it to Pemans today.")
        for t in ["Send it to  today. ", "Send it to Pam today. ", "Send it to Pamance today. "] { field.text = t; app.edits.key(isReturn: false); seen(0.12) }
        app.edits.key(isReturn: true); field.text = ""; wait(1.2)
        expect(soon(app.settings.dictionary == [.init(term: "Pamance", aliases: ["Pemans"])]), "fixed in the other app and sent at once: learned the first time", "\(app.settings.dictionary)")
        expect(soon(item(one)?.meant == "Send it to Pamance today." && item(one)?.fromEdit == true), "the box in the history shows it", "\(String(describing: item(one)))")
        _ = soon(app.voices.queue.sync { app.voices.note(one)?.full } != nil); let kept = app.voices.queue.sync { app.voices.note(one) }
        expect(kept?.full == "Send it to Pamance today" && kept?.raw.isEmpty == false, "it is saved next to the recording", "\(String(describing: kept?.full))")
        if case .message(let m) = app.overlay.model.phase { expect(m == "Learned: “Pemans” becomes “Pamance”.", "a short pop-up says what was learned", m); wait(1.6); expect(soon(app.overlay.model.phase == .hidden), "and it is gone after two seconds or so", "") } else { expect(false, "it is said on the screen", "") }
        // Two sentences in one box; the first is only reworded, then something else is typed.
        let two = say("The meeting is on Monday."), three = say("Ask Maryanca to come.")
        for t in ["The big meeting is on Monday. Ask Maryanca to come. ", "The big meeting is on Tuesday. Ask Maryanca to come. ", "The big meeting is on Tuesday. Ask Marianka to come. ", "The big meeting is on Tuesday. Ask Marianka to come. And I wrote this myself. "] { field.text = t; app.edits.key(isReturn: false); seen(0.15) }
        wait(4.6)
        expect(item(two)?.meant == nil && item(two)?.fromEdit == nil, "only reworded: nothing is noted", "\(String(describing: item(two)?.meant))")
        expect(soon(item(three)?.meant == "Ask Marianka to come."), "the second one was misheard", "\(String(describing: item(three)?.meant))")
        // Everyday words: said too, but not as learned.
        for _ in 0..<40 where app.overlay.model.phase != .hidden { wait(0.2) }         // a message still on the screen would be joined
        let plain = say("You can keep armor.")
        field.text = field.text.replacingOccurrences(of: "armor", with: "murmur"); for _ in 0..<30 where app.fixed[plain] == nil { wait(0.2) }
        expect(soon(app.overlay.model.phase == .message("Noted: “murmur”, not “armor”. Fix it once more and it will be replaced from then on.")), "everyday words: the pop-up says it was noted", "\(app.overlay.model.phase)")
        expect(soon(app.fixed[plain]?.contains("everyday words") == true && item(plain)?.meant == "You can keep murmur."), "the history says why nothing is replaced", "\(app.fixed[plain] ?? "nothing")")
        // Fixed, and the next sentence is dictated at once.
        let quick = say("It has rocked.")
        field.text = field.text.replacingOccurrences(of: "rocked", with: "rugged"); seen(0.8); app.edits.rest(true); wait(3); app.edits.rest(false)
        let next = say("Thank you."); wait(1.2)
        expect(soon(item(quick)?.meant == "It has rugged." && item(next)?.meant == nil), "fixed right before the next dictation: not lost", "\(String(describing: item(quick)?.meant))")
        for w in ["You can keep murmur. ", "It has rugged. ", "Thank you. "] { field.text = field.text.replacingOccurrences(of: w, with: "") }
        for id in [plain, quick, next] { app.delete(id) }
        // Changed back: it had been right after all.
        field.text = "The big meeting is on Tuesday. Ask Maryanca to come. And I wrote this myself. "; wait(5)
        expect(soon(item(three)?.meant == nil && !app.settings.dictionary.contains { $0.term == "Marianka" }), "put back: what was learned is forgotten", "\(app.settings.dictionary)")
        // A rule it made by itself spoils a sentence: fixing that takes the rule away.
        field.text = ""; wait(0.6)
        let four = say("The Pamance song is loud.")
        field.text = "The Pemans song is loud. "; wait(5)
        expect(soon(app.settings.dictionary.first { $0.term == "Pamance" }?.aliases.isEmpty ?? true), "a wrong rule is taken back", "\(app.settings.dictionary)")
        // Typed by hand in the history: an edit elsewhere never overwrites it.
        app.draft(four, "The Pemans song was loud."); app.commitDrafts(); wait(0.5)
        app.edited(four, "The Pamance song is loud.", "The Pamanze song is loud."); expect(soon(item(four)?.meant == "The Pemans song was loud."), "what was typed in the history stays", "\(String(describing: item(four)?.meant))")
        // The cursor went on to the end: learned a second and a half later, without waiting for more (a busy Mac gets one more). Rewording is said too, once.
        app.overlay.close(); field.text = ""; seen(0.6); wait(0.3); app.settings.dictionary = []; app.overlay.close()
        let fast = say("Send it to Zolando again."); field.cursor = 0; let t0 = Date()
        field.text = "Send it to Zalando again. "; field.cursor = 25; app.edits.key(isReturn: false)
        while app.settings.dictionary.isEmpty, -t0.timeIntervalSinceNow < 4 { wait(0.05) }
        let took = -t0.timeIntervalSinceNow
        expect(took < 2.5 && app.overlay.model.phase == .message("Learned: “Zolando” becomes “Zalando”."), "fixed and the cursor moved on: learned at once", String(format: "%.1f s, \(app.overlay.model.phase)", took))
        app.overlay.close(); wait(3); expect(app.overlay.model.phase == .hidden, "and not said a second time", "\(app.overlay.model.phase)")
        field.text = ""; wait(0.6); app.settings.dictionary = [.init(term: "Zalando", aliases: ["Zolando"])]
        let re = say("Bring the red box."); field.text = "Bring the heavy box. "; field.cursor = 21; app.edits.key(isReturn: false)
        for _ in 0..<40 where app.overlay.model.phase == .hidden { wait(0.1) }
        expect(soon(app.overlay.model.phase == .message("That looks like rewording, so nothing was learned.")), "another word with another meaning: it says that nothing was learned", "\(app.overlay.model.phase)")
        app.overlay.close(); field.text = ""; wait(0.6); field.cursor = nil; for id in [fast, re] { app.delete(id) }
        // The same in Chinese.
        let language = app.settings.language; app.settings.language = "zh-hant"; app.settings.dictionary = []
        let han = say("跟王詩寒約好了。"); field.text = "跟王詩涵約好了。 "; field.cursor = 8; app.edits.key(isReturn: false)
        for _ in 0..<40 where app.overlay.model.phase == .hidden { wait(0.1) }
        expect(soon(app.settings.dictionary == [.init(term: "王詩涵", aliases: ["王詩寒"])] && app.overlay.model.phase == .message("Learned: “王詩寒” becomes “王詩涵”.")), "a Chinese name fixed in the other app: learned at once", "\(app.settings.dictionary) \(app.overlay.model.phase)")
        app.overlay.close(); field.text = ""; wait(0.6); field.cursor = nil; app.delete(han); app.settings.language = language
        app.edits.finishNow(); app.settings.dictionary = dictionary; app.overlay.close()
        for id in [one, two, three, four] { app.delete(id) }; wait(0.4)
    }

    private static func pictures(_ folder: URL, chinese: Bool) {
        _ = AppState.shared; AppLanguage.showsChinese = chinese         // in this order: the app sets it when it starts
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
            shot("overlay-4-message-\(n)", OverlayView(model: model { $0.phase = .message(L("There was no text box to type in. Your words are copied: press ⌘V where you want them.")) }), OverlayView.size, dark: dark, back: back)
        }
        let app = AppState.shared
        app.settings = Settings()
        app.settings.dictionary = [.init(term: "Webvue"), .init(term: "T3 code"), .init(term: "Claude code"), .init(term: "Pamance", aliases: ["Pemans"]), .init(term: "gemini")]
        app.settings.snippets = [.init(trigger: "insert my email", expansion: "jane@example.com"), .init(trigger: "insert booking link", expansion: "https://cal.com/jane")]
        app.microphones = [MicDevice(id: 1, uid: "x", name: "MacBook Air Microphone")]
        app.micAllowed = .authorized; app.keyAllowed = true; app.modelState = .ready
        app.ownVoice = .knows(48); app.ownWords = ["Leocadia", "Montpellier", "Servadac"]
        UserDefaults.standard.set(false, forKey: "advanced")
        var items = [
            HistoryItem(text: "Send the Pemans invoice to Marianna before lunch.", seconds: 3, ms: 90),
            HistoryItem(text: "Can you move the launch to Thursday and tell the team that the new pricing page goes live first?", seconds: 6, ms: 90),
            HistoryItem(text: "Two flat whites, please, and one of those almond croissants.", seconds: 4, ms: 90, note: "Not typed: another voice"),
            HistoryItem(text: "Call Ann at 6:30.", seconds: 4, ms: 90, heard: "Call Bob, scratch that, call Ann at 6:30."),
        ]
        items[0].meant = "Send the Pamance invoice to Marianna before lunch."; items[0].learned = [.init(term: "Pamance", aliases: ["Pemans"], isNew: true)]; items[0].fromEdit = true; items[2].others = 3
        for i in items.indices { items[i].voice = true; items[i].date = Date().addingTimeInterval(Double(-i) * 400 - 30) }
        app.history = items; app.voiceUsage.count = 214; app.voiceUsage.corrected = 9; app.voiceUsage.bytes = 61_000_000
        for dark in [true, false] { shot("history-\(dark ? "dark" : "light")", HistoryView(app: app), CGSize(width: 620, height: 620), dark: dark, back: Color(white: dark ? 0.12 : 0.97)) }
        shot("settings", SettingsView(app: app), CGSize(width: 620, height: 1420), dark: true, back: Color(white: 0.12))
        app.settings.speak("en", true); app.settings.speak("zh-hant", true)
        shot("languages", VStack { SettingsView(app: app); SettingsView(app: app).languageTicks }, CGSize(width: 620, height: 640), dark: true, back: Color(white: 0.12))
        app.settings.languages = []; app.settings.language = "en"
        for (i, s) in [Version.State.latest("1.1"), .reopen, .outdated(have: "1.1", new: "1.2"), .unknown(have: "1.1", why: "no internet"), .checking, .updating, .failed("")].enumerated() {
            app.version.state = s
            for dark in [true, false] { shot("version-\(i)-\(dark ? "dark" : "light")", MainView(app: app), CGSize(width: 620, height: 480), dark: dark, back: Color(white: dark ? 0.12 : 0.95)) }
        }
        UserDefaults.standard.set(true, forKey: "advanced")
        shot("settings-advanced", SettingsView(app: app), CGSize(width: 620, height: 3000), dark: true, back: Color(white: 0.12))
        UserDefaults.standard.set(false, forKey: "advanced")
        for (i, s) in [OwnVoice.State.off, .downloading, .learning(0.4), .knows(48), .failed("The voice model could not be downloaded, so everybody is typed for now. Check the internet connection.")].enumerated() {
            app.ownVoice = s; app.settings.onlyMyVoice = i > 0; app.voiceRemembered = i != 1
            shot("own-voice-\(i)", Form { Section(L("Transcription")) { OwnVoiceRow(app: app) } }.formStyle(.grouped), CGSize(width: 620, height: 190), dark: i % 2 == 0, back: Color(white: i % 2 == 0 ? 0.12 : 0.97))
        }
        app.ownVoice = .downloading
        app.micAllowed = .notDetermined; app.keyAllowed = false; app.handyRunning = true; app.modelHeavy = true; app.modelState = .downloading(0.4)
        shot("settings-setup", SettingsView(app: app), CGSize(width: 620, height: 740), dark: false, back: Color(white: 0.95))
        exit(0)
    }
}
