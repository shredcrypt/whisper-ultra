import Foundation
import Observation
import WhisperUltraKit

/// Traditional Chinese: the characters that get typed, the texts of the app, and the words the app picks up by itself. Needs no model.
enum ChineseCheck {
    static func run() {
        characters(); marks(); typed(); names(); edits(); snippets(); choice(); own()
        print(LearnCheck.bad == 0 ? "chinese: all right" : "chinese: \(LearnCheck.bad) wrong"); exit(LearnCheck.bad == 0 ? 0 : 1)
    }
    private static func same(_ got: String, _ want: String, _ what: String) { LearnCheck.expect(got == want, what + ": " + want, "got " + got) }

    static func characters() {
        for (from, want) in [
            ("我的头发很长。", "我的頭髮很長。"), ("他发现了一个问题。", "他發現了一個問題。"), ("这里有两只猫。", "這裡有兩隻貓。"), ("我只有一百块。", "我只有一百塊。"), ("只是想问一下。", "只是想問一下。"),
            ("下周一开会。", "下週一開會。"), ("公司五周年庆。", "公司五週年慶。"), ("我周末在家里。", "我週末在家裡。"), ("离这里三公里。", "離這裡三公里。"), ("请回复我的邮件。", "請回覆我的郵件。"), ("他慢慢恢复健康。", "他慢慢恢復健康。"),
            ("中午吃牛肉面。", "中午吃牛肉麵。"), ("他在前面等你。", "他在前面等你。"), ("这个汤太咸了。", "這個湯太鹹了。"), ("我们要复习功课。", "我們要複習功課。"), ("天气很干燥。", "天氣很乾燥。"), ("他是干部。", "他是幹部。"),
            ("皇后住在后面。", "皇后住在後面。"), ("我要去台北。", "我要去台北。"), ("请尽快处理。", "請儘快處理。"), ("范先生来了。", "范先生來了。"), ("我想喝一杯咖啡。", "我想喝一杯咖啡。"),
        ] { same(Chinese.written(from, traditional: true), want, "characters") }
        let everyday = ChineseSentences.all.split(separator: "\n").map { $0.split(separator: "|").map(String.init) }
        for p in everyday { let got = Chinese.written(p[0], traditional: true); if got != p[1] { LearnCheck.expect(false, "characters: " + p[1], "got " + got) } }
        for p in everyday { let got = Chinese.written(p[1], traditional: true); if got != p[1] { LearnCheck.expect(false, "already traditional: " + p[1], "got " + got) } }
        LearnCheck.expect(everyday.count > 500, "\(everyday.count) everyday sentences")
        same(Chinese.written("这里有两只猫.", traditional: false), "这里有两只猫。", "simplified stays simplified")
        same(Chinese.written("今日は雨です。", traditional: true), "今日は雨です。", "Japanese is left alone")
        same(Chinese.written("Meet me at 3:30, please.", traditional: true), "Meet me at 3:30, please.", "English is left alone")
    }
    /// How many characters come out right: every line holds a sentence in simplified characters, a tab, and how it is written in Taiwan.
    static func measure(_ file: String) {
        var all = 0, wrong = 0, lines = 0, off = 0; let t = nowMs()
        for l in try! String(contentsOfFile: file, encoding: .utf8).split(separator: "\n") {
            let p = l.split(separator: "\t").map(String.init); guard p.count == 2 else { continue }
            let got = Chinese.written(p[0], traditional: true).filter(\.isLetter), want = p[1].filter(\.isLetter)
            let bad = got.count == want.count ? zip(got, want).filter { $0 != $1 }.count : 1
            all += want.count; lines += 1; wrong += bad; if bad > 0 { off += 1; print(p[0], got, want, separator: "\t") }
        }
        print(String(format: "%d of %d characters wrong (%.3f %%), in %d of %d sentences, %.1f s", wrong, all, Double(wrong) * 100 / Double(max(1, all)), off, lines, (nowMs() - t) / 1000)); exit(0)
    }
    static func marks() {
        for (from, want) in [
            ("你好,我是小明.", "你好，我是小明。"), ("现在几点了?", "現在幾點了？"), ("我们 3:30 见.", "我們 3:30 見。"), ("一共 1,200 元.", "一共 1,200 元。"), ("请看 example.com 这个网站.", "請看 example.com 這個網站。"),
            ("我用 Google Maps 找路.", "我用 Google Maps 找路。"), ("太好了!谢谢!", "太好了！謝謝！"),
        ] { same(Chinese.written(from, traditional: true), want, "marks") }
    }
    /// Words typed into the dictionary box, with the commas of every keyboard.
    static func typed() {
        for (from, want) in [
            ("王小明，陳怡君", "王小明|陳怡君"), ("王小明、陳怡君、台積電。", "王小明|陳怡君|台積電"), ("王小明 陳怡君", "王小明|陳怡君"), ("王小明\u{3000}陳怡君", "王小明|陳怡君"), ("Kubernetes, Ann Lee ,,", "Kubernetes|Ann Lee"),
            ("Google 地圖，LINE", "Google 地圖|LINE"), ("王 小 明", "王 小 明"), ("史蒂芬·金", "史蒂芬·金"), ("St. John, Node.js", "St. John|Node.js"), (" ， ", ""),
        ] { same(Settings.typedWords(from).joined(separator: "|"), want, "typed words") }
        var s = Settings(); s.dictionary = []; let long = String(repeating: "長", count: 51)
        var left = s.addTyped("王小明，\(long)，王小明，陳怡君")
        LearnCheck.expect(s.dictionary.map(\.term) == ["王小明", "陳怡君"] && left.tooLong == [long] && left.noRoom.isEmpty, "typed words: too long stays in the box", "\(s.dictionary.map(\.term)) \(left)")
        s.dictionary = (0..<99).map { .init(term: "w\($0)") }; left = s.addTyped("a1，b2，w5")
        LearnCheck.expect(s.dictionary.count == 100 && left.noRoom == ["b2"], "typed words: past 100 stays in the box", "\(left)")
    }
    static func names() {
        var s = Settings(); s.language = "zh-hant"
        s.dictionary = [.init(term: "王曉明"), .init(term: "佳穎", aliases: ["家營"])]
        func say(_ t: String) -> String { Polish.text(Polish(settings: s).run([.init(text: t, start: 0, end: 2, confidence: 0.9)])) }
        same(say("我跟王小明說了。"), "我跟王曉明說了。", "a name from the dictionary that sounds the same")
        same(say("家營今天沒來。"), "佳穎今天沒來。", "a misheard word from the dictionary")
        for t in ["今天天氣很好。", "國家營運很好。", "大家營業到九點。"] { same(say(t), t, "everything else stays") }
        same(say("跟家營說，國家營運交給家營。"), "跟佳穎說，國家營運交給佳穎。", "only where it is a name")
        for (from, want) in [("呃，我覺得可以。", "我覺得可以。"), ("我覺得，呃，這樣很好。", "我覺得，這樣很好。"), ("我呃想一下。", "我想一下。"), ("好的，呃。", "好的。"), ("額，等等。", "等等。"), ("呃。", ""), ("他一直打呃。", "他一直打呃。"), ("金額，等一下再說。", "金額，等一下再說。"), ("嗯，好。", "嗯，好。")] { same(say(from), want, "hesitation") }
        s.removeFillers = false; same(say("呃，好。"), "呃，好。", "hesitation stays when it is switched off"); s.removeFillers = true
        func lesson(_ heard: String, _ meant: String) -> Learning.Lesson { Learning.lesson(LearnCheck.note(heard, lang: "zh-hant"), meant: meant, others: [], settings: s) }
        func entries(_ l: Learning.Lesson) -> String { l.entries.map { $0.term + " < " + $0.aliases.joined(separator: ",") }.joined(separator: " | ") }
        LearnCheck.expect(lesson("我明天要去見陳怡軍。", "我明天要去見陳怡君。").entries.contains { "陳怡君".hasSuffix($0.term) }, "a corrected name is learned", entries(lesson("我明天要去見陳怡軍。", "我明天要去見陳怡君。")))
        let part = lesson("我明天要去見陳怡軍喝咖啡。", "陳怡君")
        LearnCheck.expect(part.full == "我明天要去見陳怡君喝咖啡。" && !part.entries.isEmpty, "also when only the name was typed", part.full + " " + entries(part))
        LearnCheck.expect(lesson("我明天要去見他。", "我後天不想去了。").entries.isEmpty, "another sentence teaches nothing", entries(lesson("我明天要去見他。", "我後天不想去了。")))
    }
    /// Changed in the app it was typed into, not in the history.
    static func edits() {
        for (was, now, meant, swaps) in [
            ("我明天要去見陳怡軍喝咖啡。", "我明天要去見陳怡君喝咖啡。", "我明天要去見陳怡君喝咖啡。", "陳怡軍>陳怡君"), ("跟王詩寒約好了。", "跟王詩涵約好了。", "跟王詩涵約好了。", "王詩寒>王詩涵"),
            ("請叫成恩過來。", "請叫承恩過來。", "請叫承恩過來。", "成恩>承恩"), ("謝謝雅竹。", "謝謝雅筑。", "謝謝雅筑。", "雅竹>雅筑"), ("請寄給林家榮，謝謝。", "麻煩你寄給林佳蓉，謝謝！", "請寄給林佳蓉，謝謝。", "林家榮>林佳蓉"),
            ("我要去見陳怡軍", "我要去見陳怡君明天早上八點", "我要去見陳怡君", "陳怡軍>陳怡君"), ("我用 Google Maps 找陳怡軍。", "我用 Google Maps 找陳怡君。", "我用 Google Maps 找陳怡君。", "陳怡軍>陳怡君"),
            ("我在說一次。", "我再說一次。", "我再說一次。", "在>再"),
            ("我們星期一開會。", "我們星期二開會。", nil, ""), ("這個很好吃。", "這個真的很好吃。", nil, ""), ("我明天要去見他。", "我後天不想去了。", nil, ""), ("我明天去。", "", nil, ""), ("請叫成恩過來。", "請叫ㄔㄥ恩過來。", nil, ""),
        ] as [(String, String, String?, String)] {
            let e = Learning.edit(was, now), got = e.swaps.map { $0.heard + ">" + $0.meant }.joined(separator: " ")
            LearnCheck.expect(e.meant == meant && got == swaps, "“\(was)” edited to “\(now)”: \(meant ?? "not misheard")", "got \(e)")
        }
        LearnCheck.expect(Learning.reworded("我們星期一開會。", "我們星期二開會。") && !Learning.reworded("這個很好吃。", "這個真的很好吃。") && !Learning.reworded("請叫成恩過來。", "請叫ㄔㄥ恩過來。"), "rewording is told apart from writing on and from half-typed sounds")
        LearnCheck.expect(Learning.canLearn(from: "你好嗎？", language: "zh-hant") && Learning.canLearn(from: "你好嗎？", language: "auto") && !Learning.canLearn(from: "今日は雨です。", language: "auto") && !Learning.canLearn(from: "Guten Morgen", language: "de"), "which texts are watched")
        var s = Settings(); s.language = "zh-hant"; s.autoLearn = true
        func teach(_ raw: String, _ was: String, _ now: String, _ past: [VoiceNote] = []) -> [DictionaryEntry] { let e = Learning.edit(was, now); return Learning.lesson(LearnCheck.note(raw, was, lang: "zh-hant"), meant: e.meant ?? was, others: past, settings: s, edit: e).entries }
        LearnCheck.expect(teach("跟王詩寒約好了。", "跟王詩寒約好了。", "跟王詩涵約好了。") == [.init(term: "王詩涵", aliases: ["王詩寒"])], "a fix in the other app is learned the first time", "\(teach("跟王詩寒約好了。", "跟王詩寒約好了。", "跟王詩涵約好了。"))")
        LearnCheck.expect(teach("我在說一次。", "我在說一次。", "我再說一次。").isEmpty, "a little word is not replaced everywhere")
        // Everyday words are right in other sentences: they are never replaced, however often.
        for (heard, meant) in [("他有權力。", "他有權利。"), ("他的反映很快。", "他的反應很快。"), ("關於來了。", "冠宇來了。"), ("我再加裡等你。", "我在家裡等你。"), ("請問何時能來。", "請問合適能來。"), ("這是高反映。", "這是高反應。"), ("他必需去。", "他必須去。")] {
            let e = Learning.edit(heard, meant), got = teach(heard, heard, meant, [LearnCheck.note(heard, meant: meant, lang: "zh-hant")])
            LearnCheck.expect(got.isEmpty, "“\(heard)” twice: no rule", "\(got)"); LearnCheck.expect(e.meant == meant && e.swaps.allSatisfy(\.stays), "“\(heard)”: says that others stay", "\(e)")
        }
        LearnCheck.expect(teach("我們明天布署。", "我們明天布署。", "我們明天部署。").isEmpty && teach("我們明天布署。", "我們明天布署。", "我們明天部署。", [LearnCheck.note("明天布署。", meant: "明天部署。", lang: "zh-hant")]) == [.init(term: "部署", aliases: ["布署"])], "a word that is always misspelled: the second time")
        LearnCheck.expect(teach("陳文化來了。", "陳文化來了。", "陳文華來了。", [LearnCheck.note("陳文化說的。", meant: "陳文華說的。", lang: "zh-hant")]) == [.init(term: "陳文華", aliases: ["陳文化"])], "a family name with a word behind it is a name")
        LearnCheck.expect(teach("這是化石。", "這是化石。", "這是滑石。", [LearnCheck.note("這是化石。", meant: "這是滑石。", lang: "zh-hant")]).isEmpty, "a rarer word stays a word too")
        // What could be a word: only the second time.
        let first = LearnCheck.note("跟曉明說。", meant: "跟曉銘說。", lang: "zh-hant")
        LearnCheck.expect(teach("曉明來了。", "曉明來了。", "曉銘來了。").isEmpty && Learning.edit("曉明來了。", "曉銘來了。").swaps.allSatisfy(\.everyday) && teach("曉明來了。", "曉明來了。", "曉銘來了。", [first]) == [.init(term: "曉銘", aliases: ["曉明"])], "a real word is only noted the first time", "\(Learning.edit("曉明來了。", "曉銘來了。")) \(teach("曉明來了。", "曉明來了。", "曉銘來了。", [first]))")
        let rule = Learning.Learned(term: "王詩涵", aliases: ["王詩寒"], isNew: true), back = Learning.edit("王詩涵來了。", "王詩寒來了。")
        LearnCheck.expect(Learning.undoes(back, rule, "王詩涵來了。", "王詩寒來了。")?.meant == "王詩寒" && Learning.undoes(Learning.edit("王詩涵來了。", "王詩涵走了。"), rule, "王詩涵來了。", "王詩涵走了。") == nil, "changed back: the rule goes")
        // The text box: something stands right next to it, without a space.
        var t = EditTrail(); let a = UUID(); _ = t.add(a, "我要見陳怡軍。", near: 2, in: "你好我要見陳怡軍。", at: 0)
        _ = t.read("你好我要見陳怡君。", at: 1000, sent: false, cursor: { 8 }); let calm = t.read("你好我要見陳怡君。", at: 1700, sent: false, cursor: { 8 })
        let gone = t.read("你好我要見陳怡君。", at: 2000, sent: false, cursor: { 9 })
        LearnCheck.expect(calm.isEmpty && gone.map(\.text) == ["我要見陳怡君。"] && gone[0].early, "only the dictated part, as soon as the cursor has left the character", "\(calm) \(gone)")
    }
    static func snippets() {
        var s = Settings(); s.language = "zh-hant"
        s.snippets = [.init(trigger: "插入我的信箱", expansion: "ming@example.com"), .init(trigger: "插入地址", expansion: "台北市信義路五段七號"), .init(trigger: "我的 LINE", expansion: "ming123"), .init(trigger: "插入結尾", expansion: "謝謝您。\n小明 敬上。")]
        func say(_ t: String) -> String { Polish.text(Polish(settings: s).run(t.split(separator: " ").enumerated().map { .init(text: String($1), start: Double($0), end: Double($0) + 1, confidence: 0.9) })) }
        for (from, want) in [
            ("請寄到插入我的信箱。", "請寄到 ming@example.com。"), ("插入我的信箱", "ming@example.com"), ("請寄到插入我的信箱謝謝。", "請寄到 ming@example.com 謝謝。"), ("地址是插入地址，請準時。", "地址是台北市信義路五段七號，請準時。"),
            ("加我的 LINE 吧。", "加 ming123 吧。"), ("加我的 LINEAR 吧。", "加我的 LINEAR 吧。"), ("先這樣，插入結尾。", "先這樣，謝謝您。\n小明 敬上。"), ("插入，我的信箱和插入地址。", "ming@example.com 和台北市信義路五段七號。"), ("我的信箱滿了。", "我的信箱滿了。"),
        ] { same(say(from), want, "snippet") }
        s.snippets.append(.init(trigger: "insert my email", expansion: "me@example.com")); s.language = "auto"
        same(say("Send it to insert my email, please."), "Send it to me@example.com, please.", "snippet")
        same(say("請寄到插入我的信箱。"), "請寄到 ming@example.com。", "snippet with “Automatic”")
    }
    static func choice() {
        func is_(_ ok: Bool, _ what: String) { LearnCheck.expect(ok, what) }
        is_(Settings.cleanLanguage("zh-TW") == "zh-hant" && Settings.cleanLanguage("zh_HK") == "zh-hant" && Settings.cleanLanguage("zh-Hans-CN") == "zh" && Settings.cleanLanguage("zh") == "zh" && Settings.cleanLanguage("en-US") == "en", "which Chinese a code stands for")
        is_(Settings.firstLanguage(mac: ["zh-Hant-TW", "en"]) == "zh-hant" && Settings.firstLanguage(mac: ["id-ID"]) == "en" && Settings.firstLanguage(mac: ["fr-FR"]) == "fr", "a new user starts with the Mac's language")
        is_(AppLanguage.auto.isChinese(mac: ["zh-Hant-TW"]) && !AppLanguage.auto.isChinese(mac: ["en-ID", "zh-Hant-TW"]) && AppLanguage.auto.isChinese(mac: ["id", "zh-Hant-HK"]) && !AppLanguage.auto.isChinese(mac: ["zh-Hans-CN"]), "the app speaks the Mac's language")
        is_(Chinese.wantsTraditional("zh-hant", mac: ["en"]) && !Chinese.wantsTraditional("zh", mac: ["zh-Hant-TW"]) && Chinese.wantsTraditional("auto", mac: ["en", "zh-Hant-TW"]) && !Chinese.wantsTraditional("auto", mac: ["en"]), "when Traditional characters are typed")
        is_([SpeechModel.cohere2Nano].allSatisfy { $0.supports(language: "zh-hant") } && !SpeechModel.v3.supports(language: "zh-hant"), "which model knows it")
        nonisolated(unsafe) var redrawn = false
        withObservationTracking { _ = L("Settings") } onChange: { redrawn = true }
        AppLanguage.showsChinese = true; defer { AppLanguage.showsChinese = false }
        is_(redrawn && L("Settings") == "設定", "an open window changes its language at once")
        is_(L("Learned: “{1}” becomes “{2}”.", "{2}", "B") == "學會了：「{2}」改成「B」。", "what somebody dictated is never filled in again")
        is_(shownNote("Put back · Left out 3 s of another voice") == "已放回 · 略過了 3 秒別人的聲音", "old notes are shown in the new language")
    }
    /// Names somebody keeps saying, found without anybody's help.
    static func own() {
        func note(_ t: String, _ sure: Float = 0.9, guest: Bool = false, lang: String = "en") -> VoiceNote {
            var n = VoiceNote(id: UUID(), date: Date(), seconds: 3, text: t, raw: t.split(separator: " ").map { .init(text: String($0), start: 0, end: 1, confidence: sure) }, language: lang, model: ""); if guest { n.guest = true }; return n
        }
        func is_(_ notes: [VoiceNote], _ want: [String], _ what: String, skip: Set<String> = []) { let got = OwnWords.find(notes, skip: skip); LearnCheck.expect(got == want, what, "\(got)") }
        let two = [note("I met Leocadia today."), note("We saw Leocadia's house.")]
        is_(two, ["Leocadia"], "a name said twice")
        is_([two[0]], [], "said once is not enough")
        is_([two[0], note("We saw Leocadia there.", 0.3)], [], "a guess does not count")
        is_([two[0], note("We saw Leocadia there.", guest: true)], [], "somebody else's words do not count")
        is_(two, [], "what was thrown out stays out", skip: ["leocadia"])
        is_([note("See you on Monday then."), note("It is on Monday again.")], [], "days are no names")
        is_([note("Hello there. Thanks a lot."), note("Well done. Thanks a lot.")], [], "a capital at the start of a sentence says nothing")
    }

    /// Every text of the app has its Traditional Chinese, with the same places to fill in, and none is left over or forgotten in the code.
    static func texts(_ folder: String) {
        var used = Set<String>(), bad: [String] = []
        let table = TraditionalChinese.texts
        func plain(_ s: String) -> String { s.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\") }
        let literal = #""((?:[^"\\\n]|\\.)*)""#
        let wrapped = try! NSRegularExpression(pattern: #"\b(?:L|later)\(\s*"# + literal), pair = try! NSRegularExpression(pattern: #"\("[a-z-]+", "([^"]+)"\)"#)
        let naked = try! NSRegularExpression(pattern: #"\b(?:Text|Button|Label|Toggle|Picker|Menu|TextField|Section|Row|Tab|help|tell|confirmationDialog|accessibilityLabel|accessibilityValue|add|step|withTitle:|title:|note:)\(?\s*"# + literal)
        let choice = try! NSRegularExpression(pattern: #"\bL\([^"()]*\?\s*""#)
        var files = 0
        for p in ["WhisperUltra", "WhisperUltraKit"].flatMap({ d in ((try? FileManager.default.contentsOfDirectory(atPath: "\(folder)/\(d)")) ?? []).map { "\(folder)/\(d)/\($0)" } }) where p.hasSuffix(".swift") && !p.hasSuffix("TraditionalChinese.swift") && !p.hasSuffix("AppChecks.swift") {
            files += 1
            let s = try! String(contentsOfFile: p, encoding: .utf8), n = s as NSString, all = NSRange(location: 0, length: n.length)
            func line(_ r: NSRange) -> String { (p as NSString).lastPathComponent + ":\(n.substring(to: r.location).components(separatedBy: "\n").count)" }
            for m in wrapped.matches(in: s, range: all) {
                let k = plain(n.substring(with: m.range(at: 1))); used.insert(k)
                if table[k] == nil { bad.append("no Chinese for “\(k)” (\(line(m.range)))") }
            }
            if let r = s.range(of: "static let languages") {
                let list = NSRange(r.lowerBound..<(s.range(of: "\n    ]", range: r.upperBound..<s.endIndex)?.lowerBound ?? s.endIndex), in: s)
                for m in pair.matches(in: s, range: list) { let k = n.substring(with: m.range(at: 1)); used.insert(k); if table[k] == nil { bad.append("no Chinese for the language \(k)") } }
            }
            for m in choice.matches(in: s, range: all) { bad.append("two texts in one L( ) (\(line(m.range)))") }
            if p.contains("/WhisperUltra/") {
                for m in naked.matches(in: s, range: all) {
                    let t = n.substring(with: m.range(at: 1)).replacingOccurrences(of: #"\\\([^)]*\)"#, with: "", options: .regularExpression)
                    if t.range(of: "[A-Za-z]{2}", options: .regularExpression) != nil, t != "Whisper Ultra" { bad.append("shown in English only: “\(t)” (\(line(m.range)))") }
                }
            }
        }
        func places(_ s: String) -> [String] { s.matches(of: #/\{\d\}/#).map { String($0.0) }.sorted() }
        for (k, v) in table {
            if !used.contains(k), k != "Left out {1} s of another voice" { bad.append("not used any more: “\(k)”") }
            if places(k) != places(v) { bad.append("not the same places to fill in: “\(k)”") }
            if v.isEmpty { bad.append("empty: “\(k)”") }
            if let s = v.applyingTransform(StringTransform("Hans-Hant"), reverse: false), s.count == v.count {
                for (a, b) in zip(v, s) where a != b && !"台裡群啟佣占了".contains(a) { bad.append("a simplified character? \(a) → \(b) in “\(v)”") }
            }
        }
        if files < 20 || used.count < 300 { bad.append("only \(files) files and \(used.count) texts were found in \(folder)") }
        for b in bad.sorted() { print("WRONG  ", b) }
        print(bad.isEmpty ? "texts: all \(table.count) are there in Traditional Chinese" : "texts: \(bad.count) wrong"); exit(bad.isEmpty ? 0 : 1)
    }
}
