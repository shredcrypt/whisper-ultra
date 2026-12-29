import FluidAudio
import Foundation
import WhisperUltraKit

/// Somebody who ticked the languages they speak is never taken for somebody else.
enum LanguageCheck {
    private static func is_(_ ok: Bool, _ what: String, _ got: String = "") { LearnCheck.expect(ok, what, got) }

    /// Without a folder: the rules, then the voices of this Mac. languages <folder>: every wav in it, read with English and Chinese ticked and with "Automatic".
    static func run(_ folder: String?) throws {
        if let folder { try measure(folder); exit(0) }
        rules(); letters(); readings()
        try spoken()
        print(LearnCheck.bad == 0 ? "languages: all right" : "languages: \(LearnCheck.bad) wrong"); exit(LearnCheck.bad == 0 ? 0 : 1)
    }

    static func rules() {
        var s = Settings()
        is_(s.among.isEmpty, "nothing is ticked at first")
        s.speak("en", true); s.speak("zh", true); s.speak("zh-hant", true)
        is_(s.languages == ["en", "zh-hant"] && s.language == "auto" && s.among == s.languages, "ticking chooses Automatic, and one kind of Chinese", "\(s.languages) \(s.language)")
        is_(Chinese.wantsTraditional("auto", among: s.among, mac: ["en"]) && !Chinese.wantsTraditional("auto", among: ["en", "zh"], mac: ["zh-Hant-TW"]), "the ticked Chinese says which characters")
        let again = try! JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
        is_(again == s, "kept in the settings file")
        s.language = "en"; is_(s.among.isEmpty && s.languages.count == 2, "a chosen language counts alone, the ticks stay")
        s.language = "auto"; s.model = .v3; is_(s.among.isEmpty, "only one model can be told")
        s.model = .cohere2Nano; s.speak("en", false); s.speak("zh-hant", false); is_(s.languages.isEmpty && s.among.isEmpty, "all of them off again")
        let odd = try! JSONDecoder().decode(Settings.self, from: Data(#"{"language":"auto","languages":["zh-TW","zh","EN-us","en","auto","sv","xx"]}"#.utf8))
        is_(odd.languages == ["zh-hant", "en"], "odd ones in the file are left out", "\(odd.languages)")
        func words(_ t: String, _ c: Float) -> [LiveTranscript.Word] { t.split(separator: " ").enumerated().map { .init(text: String($1), start: Double($0), end: Double($0) + 1, confidence: c) } }
        is_(LiveTranscript.isNoise(words("Wo ist der Bahnhof bitte", 0.8), language: "auto", among: ["en", "zh-hant"]), "a scrap of German is not typed")
        is_(!LiveTranscript.isNoise(words("Wo ist der Bahnhof bitte", 0.8), language: "auto", among: ["en", "de"]), "unless German is ticked")
        is_(!LiveTranscript.isNoise(words("我明天去找你。", 0.8), language: "auto", among: ["en", "zh-hant"]), "Chinese is typed")
        is_(!LiveTranscript.isNoise(words("I will see you tomorrow.", 0.8), language: "auto", among: ["en", "zh-hant"]), "English is typed")
    }
    static func letters() {
        for (piece, languages, want) in [
            ("▁hello", [.english], true), ("é", [.english], true), ("你好", [.english], false), ("你好", [.english, .chinese], true), ("こ", [.english, .chinese], false), ("こ", [.japanese], true),
            ("네", [.chinese], false), ("네", [.korean], true), ("¿", [.english, .chinese], false), ("¿", [.spanish], true), ("ß", [.english], false), ("ß", [.german], true), ("ệ", [.english], false),
            ("д", [.english, .german], false), ("،", [.english], false), ("λ", [.greek], true), ("，", [.chinese], true), ("。", [.chinese], true), ("<|endoftext|>", [.english], true), ("<0xE4>", [.english], false), ("<0xE4>", [.chinese], true), ("<0xF0>", [.english], true),
        ] as [(String, [CohereAsrConfig.Language], Bool)] { is_(CohereLanguages.canWrite(piece, languages) == want, "\(piece) in \(languages.map(\.rawValue))") }
    }

    /// Which of two readings of the same sound is taken.
    static func readings() {
        func better(_ a: String, _ x: Float, _ b: String, _ y: Float) -> Bool { CohereLanguages.isBetter((a, [x, x, x]), than: (b, [y, y, y])) }
        let both = "所以還有時間再檢查一次每個數字。I will send you the plan.", half = "I will send you the plan."
        is_(better(both, 0.95, half, 0.99) && !better(half, 0.99, both, 0.95), "no sentence is left out because the rest is surer")
        is_(!better(both, 0.5, half, 0.99), "but not for a guess")
        is_(better("Teddy is from Canada.", 0.9, "泰迪是弗朗姆看到的。", 0.6) && !better("泰迪是弗朗姆看到的。", 0.6, "Teddy is from Canada.", 0.9), "otherwise the surer one")
        is_(better("你好", 0.5, "", 0), "something rather than nothing")
    }

    private static func reader() -> SpeechEngine {
        let e = SpeechEngine(), ready = DispatchSemaphore(value: 0)
        e.onState = { if $0 == .ready { ready.signal() } }
        e.prepare(Settings()); ready.wait(); return e
    }
    /// Read piece by piece, like a dictation.
    private static func read(_ e: SpeechEngine, _ x: [Float], _ among: [String], live: Bool = false) throws -> (text: String, ms: Double) {
        try e.thread.sync {
            let b = SoundBuffer(), t = LiveTranscript(recognizer: e.engineForChecks!, sound: b, language: "auto", among: among); var at = 0
            if live { while x.count - at > 32_000 { b.append(Array(x[at..<(at + 32_000)])); at += 32_000; _ = try t.pass(to: at, final: false) } }
            b.append(Array(x[at...])); let s = nowMs(), w = try t.pass(to: x.count, final: true)
            return (w.map(\.text).joined(separator: " "), nowMs() - s)
        }
    }
    static func spoken() throws {
        guard let list = try? shell("/usr/bin/say", ["-v", "?"]), list.contains("zh_TW") else { print("languages: no Chinese voice on this Mac, so nothing was read aloud"); return }
        let voice = list.split(separator: "\n").first { $0.contains("zh_TW") && $0.hasPrefix("Meijia") }.map { _ in "Meijia" } ?? "Eddy (Chinese (Taiwan))"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func say(_ v: String, _ t: String) throws -> [Float] {
            let f = dir.appendingPathComponent(UUID().uuidString + ".wav").path
            _ = try shell("/usr/bin/say", ["-v", v, "-o", f, "--data-format=LEI16@16000", t]); return load(f)
        }
        func han(_ s: String) -> Int { s.filter { LiveTranscript.isSpaceless(String($0)) }.count }
        let e = reader(), both = ["en", "zh-hant"]
        let english = "I will send you the new plan tomorrow morning, and then we can talk about the price. The meeting with the bank was moved to Thursday, so there is enough time to check every number again. Please ask your sister whether she wants to come along."
        let chinese = "我明天早上會把新的計畫寄給你，然後我們可以討論價錢。跟銀行的會議改到星期四，所以還有時間再檢查一次每個數字。請問你的姊姊要不要一起來。"
        let en = try say("Samantha", english), zh = try say(voice, chinese), gap = [Float](repeating: 0, count: 9600)
        var r = try read(e, en, both, live: true); is_(han(r.text) == 0 && Learning.errors(r.text.lowercased(), english.lowercased()) <= 3, "English", r.text)
        r = try read(e, zh, both, live: true); is_(han(r.text) >= 55 && r.text.contains("計畫") && !r.text.contains(" "), "Traditional Chinese", r.text)
        // Both in one dictation, either way round, longer than one stretch.
        for (what, x) in [("English, then Chinese", en + gap + zh), ("Chinese, then English", zh + gap + en)] {
            r = try read(e, x, both, live: true)
            is_(han(r.text) >= 50 && r.text.contains("Thursday") && r.text.contains("星期四") && r.text.components(separatedBy: "Thursday").count == 2 && r.text.components(separatedBy: "星期四").count == 2, what, r.text)
        }
        // A German sentence, and only what may be written comes out.
        let de = try say("Anna", "Guten Morgen, wie geht es dir heute?")
        r = try read(e, de, ["ja"]); is_(!r.text.isEmpty, "one language alone", r.text)
        r = try read(e, zh, ["en"]); is_(han(r.text) == 0, "Chinese is never written when only English is ticked", r.text)
        r = try read(e, de, ["en", "de"]); is_(r.text.lowercased().contains("morgen"), "German when it is ticked", r.text)
        for (t, v) in [("Hello there.", voice), ("Four seven.", voice), ("Where is his home?", voice), ("Okay, see you.", voice), ("好的，謝謝。", voice), ("對，就是這樣。", voice)] {
            r = try read(e, try say(v, t), both); print("       ", t, "→", r.text)
        }
    }
    private static func shell(_ tool: String, _ args: [String]) throws -> String {
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        try p.run(); let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self)
    }
    static func measure(_ folder: String) throws {
        let e = reader()
        for f in try FileManager.default.contentsOfDirectory(atPath: folder).filter({ $0.hasSuffix(".wav") }).sorted() {
            let x = Array(load(folder + "/" + f).prefix(16_000 * 30))
            let a = try read(e, x, []), b = try read(e, x, ["en", "zh"])
            print(f, String(format: "%.0f\t%.0f", a.ms, b.ms), a.text, b.text, separator: "\t")
        }
    }
}
