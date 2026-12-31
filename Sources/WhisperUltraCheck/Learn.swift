import AVFoundation
import Foundation
import WhisperUltraKit

/// Corrections, recordings and the rules around them. Needs no model and no microphone; writes only into a temporary folder.
enum LearnCheck {
    static var bad = 0
    static func expect(_ ok: Bool, _ what: String, _ more: @autoclosure () -> String = "") {
        print(ok ? "ok     " : "WRONG  ", what, ok ? "" : more()); if !ok { bad += 1 }
    }
    static func note(_ raw: String, _ text: String? = nil, meant: String? = nil, lang: String = "en", id: UUID = UUID(), date: Date = Date()) -> VoiceNote {
        VoiceNote(id: id, date: date, seconds: 2, text: text ?? raw, raw: raw.split(separator: " ").enumerated().map { .init(text: String($1), start: Double($0) * 0.4, end: Double($0) * 0.4 + 0.3, confidence: 0.9) },
                  meant: meant, full: meant, language: lang, model: "check")
    }
    /// Teaches one correction and gives back what the dictionary got.
    static func teach(_ raw: String, _ meant: String, _ others: [VoiceNote] = [], _ s: Settings = Settings(), text: String? = nil, lang: String = "en") -> (String, Learning.Lesson, Settings) {
        var s = s
        let l = Learning.lesson(note(raw, text, lang: lang), meant: meant, others: others, settings: s)
        _ = Learning.add(l.entries, to: &s)
        return (l.entries.map { $0.term + ($0.aliases.isEmpty ? "" : " < " + $0.aliases.joined(separator: ", ")) }.joined(separator: " | "), l, s)
    }

    static func run() {
        rules(); lessons(); edits(); trail(); store(); raw(); ending(); others()
        print(bad == 0 ? "learning: all right" : "learning: \(bad) wrong"); exit(bad == 0 ? 0 : 1)
    }

    static func lessons() {
        for (raw, meant, want) in [
            ("I sent it to Pemans yesterday.", "I sent it to Pamance yesterday.", "Pamance < Pemans"),
            ("Ask Maryanca about the invoice.", "Ask Marianka about the invoice.", "Marianka < Maryanca"),
            ("I sent it to Pemans yesterday.", "Pamance", "Pamance < Pemans"),                       // only the wrong bit was typed
            ("Open the finance app and check.", "Open the Finanzo and check.", "Finanzo < finance app"),
            ("We use coherepipe line for that.", "We use CoherePipeline for that.", "CoherePipeline"),            // the pieces already join by themselves
            ("Tell Rishard's friend.", "Tell Reeshard's friend.", "Reeshard < Rishard"),
            // Nothing to learn, or not safely.
            ("Send the report today.", "Send the report today.", ""),
            ("Please receive the parcel.", "Please recieve the parcel.", ""),                         // a slip while typing
            ("Please bring it back now.", "Please bring it tinyBack now.", "tinyBack"),             // "back" is never replaced
            ("Let us meet on Monday then.", "Let us meet on Tuesday then.", ""),
            ("I want to go home now.", "The weather in Lisbon is Lovely and Warm.", ""),              // another sentence altogether
            ("I had the voice others here.", "I had the voice words here.", ""),                      // ordinary words, first time
            ("We need twenty five of them.", "We need 25 of them.", ""),
            ("Hello there.", "", ""),
        ] as [(String, String, String)] { let (got, _, _) = teach(raw, meant); expect(got == want, "“\(raw)” → “\(meant)” teaches \(want.isEmpty ? "nothing" : want)", "got: \(got)") }

        // It then really comes out right, in another sentence, and ordinary sentences stay as they are.
        let (_, l, s) = teach("I sent it to Pemans yesterday.", "Pamance"), p = Polish(settings: s)
        func say(_ p: Polish, _ t: String) -> String { Polish.text(p.run(note(t).raw)) }
        expect(l.full == "I sent it to Pamance yesterday", "a short correction is put into the whole sentence", l.full)
        expect(say(p, "Is Pemans ready?") == "Is Pamance ready?", "the next dictation has the name right", say(p, "Is Pemans ready?"))
        expect(say(p, "The family is here for the finance talk.") == "The family is here for the finance talk.", "ordinary words are left alone")

        expect(say(Polish(settings: teach("We use coherepipe line for that.", "We use CoherePipeline for that.").2), "My coherepipe line broke.") == "My CoherePipeline broke.", "a term heard in pieces is put together")

        // Ordinary words as a name: refused when it was once said for real, accepted when it was corrected twice.
        let real = note("The finance app from the bank is slow."), before = note("Look at the finance app please.", meant: "Look at the Finanzo please.")
        expect(teach("Open the finance app and check.", "Open the Finanzo and check.", [real]).0 == "", "“finance app” said for real elsewhere: no rule")
        expect(teach("Open the finance app and check.", "Open the Finanzo and check.", [real, before]).0 == "Finanzo < finance app", "corrected twice: the rule is made", teach("Open the finance app and check.", "Open the Finanzo and check.", [real, before]).0)
        let good = note("Ask Maryanca about it.", meant: "Ask Maryanca about it.")
        expect(teach("Call Maryanca now.", "Call Marianka now.", [good]).0 == "", "a rule that would spoil another corrected sentence is not made")

        // Mixed-up ordinary words: only with their neighbour, only the second time, and only exactly so.
        let once = note("I saw the voice others there.", meant: "I saw the voice words there.")
        let (phrase, _, s2) = teach("I had the voice others here.", "I had the voice words here.", [once])
        expect(phrase == "voice words < voice others", "the same mix-up twice, next to the same word", phrase)
        let p2 = Polish(settings: s2)
        for t in ["The voice works well.", "All others came.", "Her voice, others said, was low.", "A voice worth hearing."] { expect(say(p2, t) == t, "“\(t)” stays", say(p2, t)) }
        expect(say(p2, "Show the voice others again.") == "Show the voice words again.", "and the phrase is mended")

        expect(teach("Ich habe Pemans gesagt.", "Ich habe Pamance gesagt.", lang: "de").0 == "", "another language: the pair is kept, no rule is guessed")
        expect(teach("Post it on web view today.", "Post it on Webvue today.", text: "Post it on Webvue today.").0 == "", "already written right: nothing to learn")

        // Taking it back.
        var s3 = Settings(); s3.dictionary = [.init(term: "Pamance", aliases: ["pamans"])]
        let was = s3, got = Learning.add([.init(term: "Pamance", aliases: ["Pemans"]), .init(term: "Lisbon", aliases: ["Lisban"])], to: &s3)
        expect(got.count == 2 && s3.dictionary.count == 2, "two rules added")
        Learning.remove(got, from: &s3); expect(s3.dictionary == was.dictionary, "undo puts the dictionary back exactly", "\(s3.dictionary)")
        expect(Learning.errors("i use Webvue daily", "I use Webvue daily.") == 0 && Learning.errors("I use web view", "I use Webvue") == 2, "counting wrong words")
        let t = clock(), many = (0..<1000).map { note("This is sentence number \($0) about the finance team and the weather in town.") }
        _ = teach("Open the finance app and check.", "Open the Finanzo and check.", many)
        let ms = Double(clock() - t) * 1000 / Double(CLOCKS_PER_SEC)        // its own work: other checks run at the same time
        expect(ms < 12_000, "a lesson against 1000 older recordings stays quick", String(format: "%.0f ms", ms)); print(String(format: "        %.0f ms", ms))
    }

    /// Which words of an edit were heard wrong, and which were only reworded.
    static func edits() {
        for (was, now, meant, words) in [
            ("I sent it to Pemans yesterday.", "I sent it to Pamance yesterday.", "I sent it to Pamance yesterday.", ""),
            ("Open pamance now.", "Open Pamance now.", "Open Pamance now.", ""),
            ("Use anti gravity now.", "Use Antigravity now.", "Use Antigravity now.", ""),
            ("Ask cloud about it.", "Ask Claude about it.", "Ask Claude about it.", ""),
            ("I had the voice others here.", "I had the voice words here.", nil, ""),               // these do not sound alike
            ("Please sheep the order today.", "Please ship the order today.", "Please ship the order today.", ""),
            ("Send it to Pemans, then wait for me.", "Send that to Pamance, and then wait.", "Send it to Pamance, then wait for me.", ""),     // reworded too: only the name counts
            ("Send it to Pemans", "Send it to Pamance and tell them that the rest comes on Friday", "Send it to Pamance", ""),               // wrote on after it
            ("We ate shao long bao there.", "We ate xiaolongbao there.", "We ate xiaolongbao there.", ""),
            ("Meet me at the kitchen tonight.", "Meet me at the Kinaro tonight.", "Meet me at the Kinaro tonight.", ""),
            ("Meet me there tonight.", "Meet me at Tossani tonight.", nil, "Tossani"),                  // a new name, never heard
            ("The Octuagirl made a coin.", "The hawk tuah made a coin.", "The hawk tuah made a coin.", ""),     // no word at all, half of it right
            ("Keep the streamula please.", "Keep the stremio please.", "Keep the stremio please.", ""),          // new, in small letters
            ("Then the coin has rocked and gone.", "Then the coin has rugged and gone.", "Then the coin has rugged and gone.", ""),
            ("Ask Rishard about it.", "Ask Peter about it.", nil, ""),                                          // another person
            ("Write the next line here.", "Write the next lnie here.", nil, ""),
            // Not a mistake in hearing.
            ("The dog ran fast.", "The refrigerator ran fast.", nil, ""), ("Meet on Monday please.", "Meet on Tuesday please.", nil, ""),
            ("We need fifteen of them.", "We need fifty of them.", nil, ""), ("Open the dashboard now.", "Open the dashbo now.", nil, ""),
            ("Check the budget today.", "Check the budgt today.", nil, ""), ("He work here now.", "He works here now.", nil, ""),
            ("Please receive the parcel.", "Please recieve the parcel.", nil, ""), ("This is a test.", "This is the test.", nil, ""),
            ("I want to go home now.", "The weather in Lisbon is Lovely.", nil, ""), ("Send the report today.", "Send the report today!", nil, ""),
            ("Send the report today.", "send the report today", nil, ""), ("Send the report today.", "", nil, ""), ("Send the report today.", "Send the", nil, ""),
        ] as [(String, String, String?, String)] {
            let e = Learning.edit(was, now)
            expect(e.meant == meant && e.words.joined(separator: ",") == words, "“\(was)” edited to “\(now)”: \(meant ?? "not misheard")\(words.isEmpty ? "" : ", new: " + words)", "got \(e)")
        }
        func teachEdit(_ raw: String, _ now: String, text: String? = nil, _ others: [VoiceNote] = []) -> (String, Learning.Lesson) {
            let e = Learning.edit(text ?? raw, now), l = Learning.lesson(note(raw, text), meant: e.meant ?? raw, others: others, settings: Settings(), edit: e)
            return (l.entries.map { $0.term + ($0.aliases.isEmpty ? "" : " < " + $0.aliases.joined(separator: ", ")) }.joined(separator: " | "), l)
        }
        expect(teachEdit("I sent it to Pemans yesterday.", "I sent it to Pamance yesterday.").0 == "Pamance < Pemans", "learned the first time")
        expect(teachEdit("Meet me there tonight.", "Meet me at Tossani tonight.").0 == "Tossani", "a new name goes into the dictionary, and replaces nothing", teachEdit("Meet me there tonight.", "Meet me at Tossani tonight.").0)
        expect(teachEdit("The Octuagirl made a coin.", "The hawk tuah made a coin.").0 == "hawk tuah < Octuagirl", "a word that does not exist is replaced", teachEdit("The Octuagirl made a coin.", "The hawk tuah made a coin.").0)
        expect(teachEdit("Keep the streamula please.", "Keep the stremio please.").0 == "stremio < streamula", "a new word in small letters", teachEdit("Keep the streamula please.", "Keep the stremio please.").0)
        // "pamance" typed in small letters, and it is in the dictionary already.
        var s = Settings(); s.dictionary = [.init(term: "Pamance", aliases: [])]
        let small = Learning.edit("The solution is par man's.", "The solution is pamance.", terms: ["Pamance"])
        let rule = Learning.lesson(note("The solution is par man's."), meant: small.meant ?? "", others: [], settings: s, edit: small).entries
        expect(rule == [.init(term: "Pamance", aliases: ["par man's"])], "a name from the dictionary, typed in small letters", "\(small) \(rule)")
        // Everyday words: one fix is only noted, the second one counts, also next to another word.
        let first = note("You can keep armor.", meant: "You can keep murmur."), cash = "Remove any remaining cash first. Remove all other cash now."
        expect(teachEdit("You can keep armor.", "You can keep murmur.").0 == "", "everyday words, once: only noted")
        expect(teachEdit("Please open armor.", "Please open murmur.", [first]).0 == "open murmur < open armor", "the second time, next to another word", teachEdit("Please open armor.", "Please open murmur.", [first]).0)
        expect(teachEdit("Please open armor.", "Please open murmur.", [first, note("They open armor crates.")]).0 == "", "unless it was once said for real")
        expect(teachEdit(cash, cash.replacingOccurrences(of: "cash", with: "cache")).0 == "remaining cache < remaining cash", "twice in one text", teachEdit(cash, cash.replacingOccurrences(of: "cash", with: "cache")).0)
        let other = note("Marianna is on holiday.")
        expect(teachEdit("Ask Marianna about it.", "Ask Marianka about it.", [other]).0 == "Marianka", "another person was meant: the name is learned, Marianna stays Marianna", teachEdit("Ask Marianna about it.", "Ask Marianka about it.", [other]).0)
        let (got, l) = teachEdit("Call Bob, scratch that, call Pemans at noon.", "Call Pamance at noon.", text: "Call Pemans at noon.")
        expect(got == "Pamance < Pemans" && l.full == "Call Bob scratch that call Pamance at noon", "the pair fits what was really said, also what was taken back", "\(got) / \(l.full)")
        expect(teachEdit("The cat sat on the mat.", "The dog sat on the mat.").0 == "" , "reworded: nothing is learned")
    }

    /// A made-up text box: every line is one reading.
    static func trail() {
        let a = UUID(), b = UUID()
        func play(_ start: String, _ pasted: String, _ near: Int, _ steps: [(Double, String, Bool)]) -> [String] {
            var t = EditTrail(), out: [String] = []
            guard t.add(a, pasted, near: near, in: start, at: 0) else { return ["not found"] }
            for (at, v, sent) in steps { out += t.read(v, at: at, sent: sent).map(\.text) }
            return out + t.end().map { "end: " + $0.text }
        }
        expect(play("Hi. Ask Pemans now. Bye", "Ask Pemans now. ", 4, [(500, "Hi. Ask Pamance now. Bye", false), (4500, "Hi. Ask Pamance now. Bye", false)]) == ["Ask Pamance now."], "changed and left standing: handed over once")
        expect(play("Ask Pemans", "Ask Pemans", 0, [(100, "Ask ", false), (300, "Ask Pam", false), (500, "Ask Pamance", false), (650, "", true)]) == ["Ask Pamance"], "the last word typed again, then Return at once")
        expect(play("Ask Pemans", "Ask Pemans", 0, [(100, "Ask ", false), (300, "Ask Pam", false), (420, "", false)]) == [], "gone in the middle of a word: a half word is never handed over")
        expect(play("Ask Pemans", "Ask Pemans", 0, [(100, "Ask Pamance", false), (900, "Ask Pamance", false), (1300, "Message", false)]) == ["Ask Pamance"], "sent, and the box shows a hint: the last whole version counts")
        expect(play("Ask Pemans ", "Ask Pemans ", 0, [(100, "Ask Pemans and then go home ", false), (6000, "Ask Pemans and then go home ", false)]) == [], "writing on behind it is no edit")
        expect(play("x Ask Pemans y", "Ask Pemans", 2, [(100, "a longer start x Ask Pemans y", false), (900, "a longer start x Ask Pamance y", false), (5000, "a longer start x Ask Pamance y", false)]) == ["Ask Pamance"], "something typed before it: it is still found")
        expect(play("Pemans", "Pemans", 0, [(100, "Pe", false), (200, "", false), (300, "P", false), (700, "Pamance", false), (4500, "Pamance", false)]).last == "Pamance", "a single word, taken out letter by letter and typed again", "\(play("Pemans", "Pemans", 0, [(100, "Pe", false), (200, "", false), (300, "P", false), (700, "Pamance", false), (4500, "Pamance", false)]))")
        expect(play("Ask\u{A0}Pemans", "Ask Pemans", 0, [(100, "Ask\u{A0}Pamance", false)]) == [] , "too fresh at the end: not used")
        // Fixed, then the next sentence is dictated right away: the fix is not lost.
        var q = EditTrail(); _ = q.add(a, "It has rocked.", near: 0, in: "It has rocked. ", at: 0)
        _ = q.read("It has rugged. ", at: 1000, sent: false); _ = q.read("It has rugged. ", at: 1700, sent: false)
        let added = q.add(b, "Next one.", near: 15, in: "It has rugged. Next one. ", at: 9000)
        let kept = q.read("It has rugged. Next one. ", at: 9500, sent: false) + q.end()
        expect(added && kept.map(\.text) == ["It has rugged."], "fixed, and the next sentence dictated right after it", "\(kept.map(\.text))")
        var t = EditTrail()
        _ = t.add(a, "Ask Pemans now. ", near: 0, in: "Ask Pemans now. ", at: 0)
        _ = t.add(b, "Then call Bob. ", near: 16, in: "Ask Pemans now. Then call Bob. ", at: 3000)
        let late = t.read("Ask Pamance now. Then call Bob. ", at: 6000, sent: false) + t.read("Ask Pamance now. Then call Bob. ", at: 9600, sent: false)
        expect(late.count == 1 && late[0].id == a && late[0].text == "Ask Pamance now.", "two dictations in one box: the first one is mended later", "\(late)")
        expect(play("- one\n\n- Pemans\n", "- one\n- Pemans", 0, [(500, "- one\n\n- Pamance\n", false), (4500, "- one\n\n- Pamance\n", false)]) == ["- one\n\n- Pamance"], "a list that the box lays out in its own way is found")
        expect(play("- one\n\n- Pemans\n", "- one\n- Pemans", 0, [(4500, "- one\n\n- Pemans\n", false)]) == [], "and that alone is no edit")
        // Learned as soon as the cursor leaves the word, not only when he has been still for long.
        func early(_ box: String, at cursor: Int?) -> [EditTrail.Part] {
            var t = EditTrail(); _ = t.add(a, "Ask Pemans now.", near: 0, in: "Ask Pemans now. ", at: 0)
            _ = t.read(box, at: 1000, sent: false, cursor: { cursor }); return t.read(box, at: 1700, sent: false, cursor: { cursor })
        }
        expect(early("Ask Pamance now. ", at: 16).map(\.text) == ["Ask Pamance now."] && early("Ask Pamance now. ", at: 16)[0].early, "the cursor went to the end of the sentence: handed over within a second")
        expect(early("Ask Pamance now. ", at: 11).isEmpty && early("Ask Pam now. ", at: 7).isEmpty, "the cursor is still in the word: he may not be done with it")
        expect(early("Ask Pamance now. ", at: nil).isEmpty, "a box that does not tell where the cursor is: waits until he is done")
        var w = EditTrail(); _ = w.add(a, "Ask Pemans now.", near: 0, in: "Ask Pemans now. ", at: 0)
        var got: [Bool] = []; for t in stride(from: 1000.0, to: 6000, by: 400) { got += w.read("Ask Pamance now. ", at: t, sent: false, cursor: { 16 }).map(\.early) }
        expect(got == [true, false], "said once early and once when he is done", "\(got)")
        expect(Learning.reworded("Meet on Monday.", "Meet on Tuesday.") && !Learning.reworded("Meet on Monday.", "Let us meet on Monday, please."), "words he only added are not taken for a swap")
        let big = String(repeating: "word ", count: 40_000); var u = EditTrail(); _ = u.add(a, "Ask Pemans", near: 0, in: "Ask Pemans " + big, at: 0)
        let s = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); _ = u.read("Ask Pamance " + big, at: 500, sent: false)
        let ms = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - s) / 1e6; expect(ms < 60, "a very long box is compared quickly", "\(ms) ms")
    }

    static func store() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("whisper-ultra-voice-\(getpid())"); defer { try? FileManager.default.removeItem(at: dir) }
        let v = VoiceStore(folder: dir.appendingPathComponent("Voice"))
        func keep(_ n: VoiceNote, _ x: [Float], _ limit: Int = 5_000_000_000) -> VoiceStore.Outcome {
            let done = DispatchSemaphore(value: 0); nonisolated(unsafe) var o = VoiceStore.Outcome.saved
            v.keep(n, sound: { x }, limit: limit) { o = $0; done.signal() }; done.wait(); return o
        }
        let whisper: [Float] = (0..<32_000).map { i in Float(sin(Double(i) * 0.13)) * 0.002 }, a = note("One two three.")
        expect(keep(a, whisper) == .saved, "a recording is saved")
        let back = v.queue.sync { v.sound(a.id) } ?? []
        let off = zip(back, whisper).map { abs($0 - $1) }.max() ?? 1
        expect(back.count == whisper.count && off < 0.0001, "a whisper comes back the same", "\(back.count) samples, \(off) off")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: v.folder.path)) ?? []
        let rights = files.compactMap { (try? FileManager.default.attributesOfItem(atPath: v.folder.appendingPathComponent($0).path))?[.posixPermissions] as? Int }
        expect(files.count == 2 && rights.allSatisfy { $0 == 0o600 }, "sound and words lie side by side, readable only by you", "\(files) \(rights)")
        v.queue.sync { _ = v.correct(a, meant: "One two four.", full: "One two four.") }
        let fresh = VoiceStore(folder: v.folder)
        expect(fresh.queue.sync { fresh.note(a.id)?.meant } == "One two four." && fresh.queue.sync { fresh.note(a.id)?.raw.count } == 3, "a correction is still there after a restart")
        // Room for about three: the oldest go, the corrected one stays.
        let noise = (0..<32_000).map { _ in Float.random(in: -0.3...0.3) }, day = 86_400.0
        var ids: [UUID] = []
        for i in 1...6 { let n = note("Number \(i).", date: Date().addingTimeInterval(Double(i) * day)); ids.append(n.id); _ = keep(n, noise, 220_000) }
        let left = v.queue.sync { v.notes().map(\.id) }
        expect(left.contains(a.id) && left.contains(ids[5]) && !left.contains(ids[0]), "when it is full the oldest go, never a corrected one", "\(left.count) left")
        for id in left { v.queue.sync { _ = v.correct(note("x", id: id), meant: "kept", full: "kept") } }
        if case .failed(let why) = keep(note("Too much."), noise, 220_000) { expect(why.contains("full"), "full of corrected ones: said in plain words") } else { expect(false, "full of corrected ones: said in plain words") }
        v.freeBytes = { _ in 1_000_000_000 }
        if case .failed(let why) = keep(note("No room."), noise) { expect(why.contains("2 GB"), "a full disk is noticed and said") } else { expect(false, "a full disk is noticed and said") }
        let mine = v.folder.appendingPathComponent("my own file.txt"); try? "x".write(to: mine, atomically: true, encoding: .utf8)
        let done = DispatchSemaphore(value: 0); v.deleteAll { done.signal() }; done.wait()
        expect((try? FileManager.default.contentsOfDirectory(atPath: v.folder.path)) == ["my own file.txt"], "delete everything removes only Whisper Ultra's files")
        let wav = VoiceStore.wav(whisper); expect(wav.count == 44 + 64_000 && (try? AVAudioPlayer(data: wav))?.duration == 2, "it can be played")
    }

    /// Files made by "Raw audio": private, under the same limit, and gone with "delete".
    static func raw() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("whisper-ultra-raw-\(getpid())"); defer { try? FileManager.default.removeItem(at: dir) }
        let v = VoiceStore(folder: dir.appendingPathComponent("Voice")), fm = FileManager.default
        func mode(_ u: URL) -> Int { (try? fm.attributesOfItem(atPath: u.path))?[.posixPermissions] as? Int ?? 0 }
        func names() -> [String] { ((try? fm.contentsOfDirectory(atPath: v.rawFolder.path)) ?? []).sorted() }
        func usage() -> VoiceStore.Usage { let w = DispatchSemaphore(value: 0); nonisolated(unsafe) var u = VoiceStore.Usage(); v.usage { u = $0; w.signal() }; w.wait(); return u }
        func save(_ limit: Int) -> URL? { let w = DispatchSemaphore(value: 0); nonisolated(unsafe) var u: URL?; v.saveRaw([Float](repeating: 0.1, count: 32_000), limit: limit) { u = try? $0.get(); w.signal() }; w.wait(); return u }
        // One from an older version, open to everybody.
        try? fm.createDirectory(at: v.rawFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        let old = v.rawFolder.appendingPathComponent("Recording 2026-01-02 03.04.05.wav"), other = v.rawFolder.appendingPathComponent("song.wav")
        for u in [old, other] { try? Data(count: 64_000).write(to: u) }
        try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: old.path)
        v.trim(to: 5_000_000_000); v.queue.sync {}
        expect(mode(v.rawFolder) == 0o700 && mode(old) == 0o600, "raw audio of older versions is closed to other users")
        let a = save(5_000_000_000), b = save(5_000_000_000)
        expect(a != nil && b != nil && a != b && mode(a!) == 0o600 && usage().raw == 3 && usage().bytes > 180_000, "raw audio is private and counted", "\(names()) \(usage())")
        let c = save(150_000)
        expect(c != nil && !fm.fileExists(atPath: old.path) && names().contains(c!.lastPathComponent) && usage().bytes <= 150_000, "over the limit the oldest raw audio goes first", "\(names())")
        let d = save(10_000); expect(d.map { fm.fileExists(atPath: $0.path) } == true, "the one being pasted is never the one removed")
        let w = DispatchSemaphore(value: 0); v.deleteAll { w.signal() }; w.wait()
        expect(names() == ["song.wav"] && usage() == .init(), "delete everything takes the raw audio too, and only Whisper Ultra's files", "\(names())")
    }

    /// Lets go of the key at a bad moment and looks at which sound was still recorded. No model: the recording itself comes back.
    static func ending() {
        let voice = { (ms: Int, loud: Float) in (0..<(ms * 16)).map { i in Float(sin(Double(i) * 0.15)) * loud } }
        let still = { (ms: Int) in (0..<(ms * 16)).map { _ in Float.random(in: -0.0003...0.0003) } }
        /// `after`: how long the key is up before the talk ends. Gives back the milliseconds recorded after the key came up.
        func record(_ x: [Float], upAt: Int) -> ([Float], Double) {
            var s = Settings(); s.rawAudio = true; s.keepMicReady = 0; s.shortcutMode = .hold
            let mic = Player(); mic.sound = x
            let d = Dictation(engine: SpeechEngine(), mic: mic, settings: s), w = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var got: [Float] = [], ms = 0.0
            d.onEvent = { e, _ in if case .finished(let r) = e { got = r.sound; ms = r.readyAt - r.releasedAt; w.signal() } }
            let t = nowMs(); d.keyDown(t); usleep(UInt32(upAt) * 1000); d.keyUp(nowMs())
            _ = w.wait(timeout: .now() + 3); return (got, ms)
        }
        func has(_ x: [Float], after ms: Int, _ loud: Float) -> Bool { x.dropFirst(ms * 16).contains { abs($0) > loud * 0.7 } }
        for loud in [Float(0.05), 0.004] {
            let who = loud > 0.01 ? "spoken" : "whispered"
            // "…at": the tongue closes for 110 ms, then a short "t". The key comes up as it closes.
            let word = still(300) + voice(700, loud) + still(110) + voice(30, loud) + still(900)
            let (a, t1) = record(word, upAt: 1000)
            expect(has(a, after: 1105, loud), "\(who): a last “t” after letting go is still heard", "\(a.count / 16) ms recorded")
            let (b, _) = record(still(300) + voice(900, loud) + still(900), upAt: 1000)
            expect(b.count / 16 > 1200, "\(who): a word that is still being said is finished", "\(b.count / 16) ms recorded")
            // The finger was 600 ms faster than the sentence: a small gap, one more word, and all of it is there.
            let (e, t3) = record(still(300) + voice(1000, loud) + still(60) + voice(240, loud) + still(1500), upAt: 1000)
            expect(has(e, after: 1560, loud) && t3 < 900, "\(who): let go in mid-sentence, the last word is still heard", "\(e.count / 16) ms recorded, \(t3) ms")
            let (g, t4) = record(still(300) + voice(4000, loud), upAt: 1000)
            expect(t4 < 1500, "\(who): a voice that never stops does not hold it up for ever", "\(g.count / 16) ms recorded, \(t4) ms")
            let (_, t2) = record(still(300) + voice(300, loud) + still(1500), upAt: 1000)
            expect(t2 < 100, "\(who): after a pause it closes at once", "\(t2) ms"); print(String(format: "        listened on for %.0f ms after a last “t”, %.0f ms after a pause", t1, t2))
        }
        expect(!Dictation.isOver(since: 119, quiet: 119) && Dictation.isOver(since: 350, quiet: 0) && !Dictation.isOver(since: 1199, quiet: 0, talking: true) && Dictation.isOver(since: 1200, quiet: 0, talking: true),
               "never shorter than a “t” needs, never longer than 0.35 s, or 1.2 s while still talking")
    }

    /// The end of a sentence, languages without spaces, and rules that only know English.
    static func rules() {
        let q = Dictation.quietLevel
        expect(q(0.002, 0.012) < 0.006, "a whispered last word is not silence, however loud a cup clinked before")
        expect(0.0021 <= q(0.002, 0.012) && 0.013 <= q(0.012, 0.03) && q(0.012, 0.03) < 0.02, "the room itself is silence, quiet or loud")
        let b = SoundBuffer()
        var talk = [Float](repeating: 0.0002, count: 40 * 16_000)
        for i in talk.indices where (i / 16_000) % 5 != 0 { talk[i] = Float(sin(Double(i) * 0.1)) * 0.08 }
        b.append(talk)
        let r = LiveTranscript.coherePauseRanges(count: 40 * 16_000, sound: b, overlap: false)
        expect(r.count > 2 && r.first!.lowerBound == 0 && r.last!.upperBound == 40 * 16_000 && zip(r, r.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound }, "Japanese and Chinese: stretches meet exactly", "\(r)")
        expect(LiveTranscript.isSpaceless("今日は雨です。") && !LiveTranscript.isSpaceless("Hello 今日") && !LiveTranscript.isSpaceless("안녕하세요 세계"), "which writing has no spaces")

        var s = Settings(); s.dictionary = [.init(term: "Pamance")]
        func say(_ t: String, _ lang: String, _ extra: [String] = []) -> String { s.language = lang; return Polish.text(Polish(settings: s, extraTerms: extra).run(note(t).raw)) }
        for (t, lang) in [("Ik zie het ten huize van mijn vader.", "nl"), ("Wir haben gesagt, wait no, egal.", "de"), ("Das ist sehr sehr gut für die Familie.", "auto"),
                          ("Ik ga ten slotte naar huis toe.", "auto"), ("Ele tem um ten na mesa.", "pt")] { expect(say(t, lang, ["Famille", "Huizen"]) == t, "\(lang): “\(t)” stays", say(t, lang, ["Famille", "Huizen"])) }
        expect(say("I need twenty five from Pamence today.", "auto") == "I need 25 from Pamance today.", "auto: English still gets everything", say("I need twenty five from Pamence today.", "auto"))
        expect(say("Ich mag Pamance sehr.", "de") == "Ich mag Pamance sehr.", "a listed name works in any language")
        func cursor(_ t: String, _ before: String, _ english: Bool) -> String { ContextPolish.formatForCursor(t, before: before, after: "", trailingSpace: true, english: english) }
        expect(cursor("Will ich haben", "das", false) == " Will ich haben ", "German keeps its capitals", cursor("Will ich haben", "das", false))
        expect(cursor("Then we go", "and", true) == " then we go ", "English gets a small letter in mid-sentence", cursor("Then we go", "and", true))
        expect(cursor("今日は雨です。", "明日", false) == "今日は雨です。", "no spaces around Japanese")
    }

    /// Settings and history from the version before this one.
    static func others() {
        func load(_ j: String) -> Settings { var s = try! JSONDecoder().decode(Settings.self, from: Data(j.utf8)); _ = s.migrateIfNeeded(home: URL(fileURLWithPath: "/nowhere")); return s }
        let a = load(#"{"schemaVersion":2,"model":"unified","language":"en","historyLimit":20,"imported":true,"importedWispr":true}"#)
        expect(a.model == .unified && a.historyLimit == 200 && a.keepRecordings && a.fullVolume && a.schemaVersion == Settings.currentSchemaVersion, "an update keeps the model you chose and makes the history longer", "\(a.model) \(a.historyLimit)")
        expect(load(#"{"schemaVersion":3,"unloadAfterMinutes":60}"#).unloadAfterMinutes == 0 && load(#"{"schemaVersion":3,"unloadAfterMinutes":15}"#).unloadAfterMinutes == 15 && load(#"{"schemaVersion":4,"unloadAfterMinutes":60}"#).unloadAfterMinutes == 60, "the model stays ready after an update, unless you chose a time")
        expect(load(#"{"schemaVersion":1,"historyLimit":50}"#).historyLimit == 50, "a history length you chose stays")
        // Everything from the app's earlier name comes along once, and never over something newer.
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("whisper-ultra-old-\(getpid())"), old = dir.appendingPathComponent("old"), new = dir.appendingPathComponent("new"); defer { try? fm.removeItem(at: dir) }
        for d in [old.appendingPathComponent("Voice"), new] { try? fm.createDirectory(at: d, withIntermediateDirectories: true) }
        for f in ["settings.json", "history.json", "Voice/a.flac"] { try? Data("old".utf8).write(to: old.appendingPathComponent(f)) }
        let first = Settings.takeOver(from: old, to: new)
        try? Data("new".utf8).write(to: new.appendingPathComponent("history.json"))
        expect(first == ["Voice", "history.json", "settings.json"] && Settings.takeOver(from: old, to: new).isEmpty && fm.fileExists(atPath: new.appendingPathComponent("Voice/a.flac").path)
            && (try? String(contentsOf: new.appendingPathComponent("history.json"), encoding: .utf8)) == "new" && fm.fileExists(atPath: old.appendingPathComponent("settings.json").path), "settings, history and recordings of the earlier name are copied once", "\(first)")
        let h = try? JSONDecoder().decode([HistoryItem].self, from: Data(#"[{"id":"5B1E1A3C-6F7B-4B7E-9C55-2B1D0C9A7E11","date":1,"text":"Hi","seconds":1,"ms":90}]"#.utf8))
        expect(h?.first?.text == "Hi" && h?.first?.meant == nil, "the old history still opens")
    }

    /// Turns the volume down, starts the microphone, and looks whether it is full meanwhile and back afterwards. Keeps no sound.
    static func volume() {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, let d = Microphone.pick([Settings.builtInMic]), let was = Microphone.volume(d.id) else { print("microphone: not available, skipped"); exit(0) }
        guard !Microphone.busy(d.id) else { print("microphone: another app is recording, so its volume is left alone; skipped"); exit(0) }
        let m = Microphone(); func on() -> Double { let w = DispatchSemaphore(value: 0); nonisolated(unsafe) var ms = -1.0; m.start([Settings.builtInMic]) { if case .success(let t) = $0 { ms = t }; w.signal() }; w.wait(); return ms }
        func off() { m.stop(); usleep(300_000) }
        m.prepare([Settings.builtInMic]); usleep(300_000)
        Microphone.setVolume(d.id, 0.4); usleep(100_000)
        let t = on(); let during = Microphone.volume(d.id) ?? 0; off(); let after = Microphone.volume(d.id) ?? 0
        expect(during > 0.99 && abs(after - 0.4) < 0.02, "full while listening, and back afterwards", "\(during) \(after)"); print(String(format: "        start took %.0f ms with turning it up", t))
        _ = on(); Microphone.setVolume(d.id, 0.7); off()
        expect(abs((Microphone.volume(d.id) ?? 0) - 0.7) < 0.02, "a volume chosen meanwhile stays")
        Microphone.setVolume(d.id, 1); usleep(100_000); _ = on(); Microphone.setVolume(d.id, 0.4); usleep(100_000); _ = on(); usleep(200_000)
        expect((Microphone.volume(d.id) ?? 0) > 0.99, "turned down by another app while the microphone stayed on: full again at the next key press", "\(Microphone.volume(d.id) ?? 0)"); off()
        Microphone.setVolume(d.id, 0.4); usleep(100_000); _ = on(); Microphone.setVolume(d.id, 0.3); usleep(100_000); _ = on(); usleep(200_000)
        let again = Microphone.volume(d.id) ?? 0; off()
        expect(again > 0.99 && abs((Microphone.volume(d.id) ?? 0) - 0.3) < 0.02, "turned down after we turned it up: full again, and back to the newer volume", "\(again)")
        Microphone.setVolume(d.id, 0.4); usleep(100_000); _ = on(); let note = try? Data(contentsOf: Microphone.volumeNote); off()
        let gone = !FileManager.default.fileExists(atPath: Microphone.volumeNote.path)
        try? note?.write(to: Microphone.volumeNote); Microphone.setVolume(d.id, 1); usleep(100_000); Microphone.repairVolume(); usleep(100_000)      // as after a crash
        expect(note != nil && gone && abs((Microphone.volume(d.id) ?? 0) - 0.4) < 0.02 && !FileManager.default.fileExists(atPath: Microphone.volumeNote.path), "after a crash: put back at the next start", "\(Microphone.volume(d.id) ?? 0)")
        m.setFullVolume(false); Microphone.setVolume(d.id, 0.4); _ = on()
        expect(abs((Microphone.volume(d.id) ?? 0) - 0.4) < 0.02, "switched off: left alone"); off()
        Microphone.setVolume(d.id, was); usleep(100_000)
        expect(abs((Microphone.volume(d.id) ?? 0) - was) < 0.02, "the volume is as it was before this check")
        exit(bad == 0 ? 0 : 1)
    }

    /// Runs the corrected recordings again with the model and dictionary of today: how many words are still wrong?
    static func mine(_ load: @escaping (Settings) -> SpeechEngine) {
        let s = Settings.load(), v = VoiceStore(), notes = v.queue.sync { v.notes(100_000).filter { $0.full != nil } }
        guard !notes.isEmpty else { print("No corrected recordings yet."); exit(0) }
        let e = load(s), p = Polish(settings: s); var then = 0, now = 0, total = 0, n = 0
        for x in notes {
            guard let sound = v.queue.sync(execute: { v.sound(x.id) }) else { continue }
            let got: [LiveTranscript.Word] = (try? e.thread.sync { let b = SoundBuffer(); b.append(sound); return try LiveTranscript(recognizer: e.engineForChecks!, sound: b, language: x.language, cleanMode: s.removeFillers, hints: e.hints(s)).pass(to: sound.count, final: true) }) ?? []
            n += 1; total += x.full!.split(whereSeparator: \.isWhitespace).count
            then += Learning.errors(x.text, x.full!); now += Learning.errors(Polish.text(p.run(got)), x.full!)
        }
        print(String(format: "%d corrected recordings, %d words. Wrong when dictated: %.1f%%. Wrong today: %.1f%%.", n, total, 100 * Double(then) / Double(max(1, total)), 100 * Double(now) / Double(max(1, total))))
        exit(0)
    }

    /// A talk that grows like a live one; wrong characters against the text. For Japanese and Chinese.
    static func talk(_ e: SpeechEngine, _ x: [Float], _ lang: String, _ ref: String) {
        let b = SoundBuffer(), t = LiveTranscript(recognizer: e.engineForChecks!, sound: b, language: lang, cleanMode: true); var w: [LiveTranscript.Word] = [], at = 0
        while at < x.count { let to = min(x.count, at + 11_200); b.append(Array(x[at..<to])); at = to; w = (try? e.thread.sync { try t.pass(to: at, final: at == x.count) }) ?? [] }
        var s = Settings(); s.language = lang
        let text = Polish.text(Polish(settings: s).run(w))
        func letters(_ s: String) -> [String] { s.filter { $0.isLetter || $0.isNumber }.map(String.init) }
        let a = letters(text).joined(separator: " "), r = letters(ref).joined(separator: " ")
        print(String(format: "%@ %.0f s: %.1f%% wrong characters, %d spaces\n", lang, Double(x.count) / 16_000, 100 * Double(Learning.errors(a, r)) / Double(letters(ref).count), text.filter { $0 == " " }.count), text)
    }
}
