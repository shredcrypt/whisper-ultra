import Foundation
import NaturalLanguage

/// The model writes Chinese with simplified characters and narrow marks. Here it becomes what a reader in Taiwan or Hong Kong expects,
/// and what was corrected by hand is put right. Everything is done on this Mac.
public enum Chinese {
    static func isHan(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        return (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v) || (0x20000...0x323AF).contains(v)
    }
    private static func isWideMark(_ c: Character) -> Bool { "，。？！：；、「」『』（）《》…".contains(c) }

    /// Which characters are wanted: chosen in Settings, or with "Automatic" what this Mac is set to.
    public static func wantsTraditional(_ language: String, among: [String] = [], mac: [String] = Locale.preferredLanguages) -> Bool {
        if let chosen = among.map(Settings.cleanLanguage).first(where: { $0.hasPrefix("zh") }) { return chosen == "zh-hant" }
        return switch Settings.cleanLanguage(language) {
        case "zh-hant": true
        case "auto": AppLanguage.showsChinese || mac.first { $0.lowercased().hasPrefix("zh") || $0.lowercased().hasPrefix("yue") }.map(AppLanguage.isTraditional) == true
        default: false
        }
    }

    // MARK: Characters and marks

    /// Leaves everything alone that is not Chinese; Japanese uses the same characters, but never without kana.
    static func written(_ words: [(text: String, confidence: Float)], traditional: Bool) -> [(text: String, confidence: Float)] {
        let all = words.map(\.text).joined()
        guard all.contains(where: isHan), !all.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) }) else { return words }
        let wide = widen(words.map(\.text), mostly: LiveTranscript.isSpaceless(all))
        var out: [(text: String, confidence: Float)] = []
        for (w, t) in zip(words, wide) {
            let text = traditional ? self.traditional(t) : t
            // Nothing stands between a wide mark and what follows it.
            if let l = out.last, let a = l.text.last, let b = text.first, isWideMark(a) || isWideMark(b) || (LiveTranscript.isSpaceless(a) && LiveTranscript.isSpaceless(b)) {
                let n = Float(l.text.count), m = Float(text.count)
                out[out.count - 1] = (l.text + text, (l.confidence * n + w.confidence * m) / (n + m))
            } else { out.append((text, w.confidence)) }
        }
        return out
    }
    public static func written(_ text: String, traditional: Bool) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            written(line.split(separator: " ").map { (String($0), 1) }, traditional: traditional).map(\.text).joined(separator: " ")
        }.joined(separator: "\n")
    }
    /// "你好,我是小明." → "你好，我是小明。" A price, a time and an address keep their narrow marks.
    private static func widen(_ words: [String], mostly: Bool) -> [String] {
        let marks: [Character: Character] = [",": "，", ".": "。", "?": "？", "!": "！", ":": "：", ";": "；"]
        let flat = words.enumerated().flatMap { i, w in w.map { (i, $0) } }
        var out = [String](repeating: "", count: words.count)
        for (k, (i, c)) in flat.enumerated() {
            guard let wide = marks[c] else { out[i].append(c); continue }
            let before = k > 0 ? flat[k - 1].1 : nil, after = k + 1 < flat.count ? flat[k + 1] : nil
            let glued = after.map { $0.0 == i && ($0.1.isNumber || ($0.1.isASCII && $0.1.isLetter) || marks[$0.1] != nil || $0.1 == "/") } ?? false
            let chinese = before.map { isHan($0) || isWideMark($0) } ?? false
            out[i].append((chinese || (mostly && !glued && before != ".")) && !(glued && before?.isNumber == true) ? wide : c)
        }
        return out
    }
    /// One simplified character can stand for several traditional ones (头发 → 頭髮, 发现 → 發現), so whole words are looked up.
    /// What depends on more than the word is put right after it.
    static func traditional(_ s: String) -> String {
        guard s.contains(where: isHan) else { return s }
        let c = Array(s), book = Self.book
        // Already traditional, from Apple's clean-up: only what is left of simplified characters is changed.
        if c.lazy.filter(book.onlyTraditional.contains).count > c.lazy.filter({ book.characters[$0] != nil && !book.both.contains($0) }).count {
            return String(c.map { book.both.contains($0) ? $0 : book.characters[$0] ?? $0 })
        }
        // The fewest words that make up the text, of those the most even and most common ones: 十几|分钟, not 十几分|钟, and 没|回复, not 没回|复.
        var cost = [Int](repeating: .max, count: c.count + 1), from = [Int](repeating: 0, count: c.count + 1), word = [String?](repeating: nil, count: c.count + 1)
        cost[0] = 0
        for i in c.indices {
            func reach(_ n: Int, _ w: String?, common: Int = 0) {
                let k = cost[i] + 1000 + n * n - common * 2
                if k <= cost[i + n] { cost[i + n] = k; from[i + n] = i; word[i + n] = w }
            }
            reach(1, nil)
            guard let longest = book.longest[c[i]], longest > 1, i + 1 < c.count else { continue }
            for n in 2...max(2, min(longest, c.count - i)) { if let w = book.words[String(c[i..<(i + n)])] { reach(n, w.text, common: w.common) } }
        }
        var parts: [String] = [], at = c.count
        while at > 0 { parts.append(word[at] ?? String(book.characters[c[at - 1]] ?? c[at - 1])); at = from[at] }
        var t = parts.reversed().joined()
        for (r, b) in rules { t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: b) }
        return t
    }
    private struct Book { var characters: [Character: Character] = [:], words: [String: (text: String, common: Int)] = [:], longest: [Character: Int] = [:], both = Set<Character>(), onlyTraditional = Set<Character>() }
    /// Only read when traditional characters are wanted.
    private static let book: Book = {
        var b = Book()
        func plain(_ s: Substring) -> String { String(s.map { b.characters[$0] ?? $0 }) }
        func add(_ list: String, atLeast: Int = 0) {
            for w in list.split(whereSeparator: { $0 == " " || $0 == "\n" }) {
                let digit = w.last!.wholeNumberValue ?? 0, p = (digit > 0 ? w.dropLast() : w).split(separator: "="), k = String(p[0])
                let rank = max(digit, atLeast, b.words[k]?.common ?? 0)
                b.words[k] = (p.count > 1 ? String(p[1]) : plain(p[0]), rank)
                b.longest[k.first!] = max(b.longest[k.first!] ?? 0, k.count)
            }
        }
        for w in ChineseWords.characters.description.split(separator: " ") { b.characters[w.first!] = w.last! }
        b.both = Set(ChineseWords.both.description)
        b.onlyTraditional = Set(ChineseWords.traditional.description)
        b.words.reserveCapacity(52_000)
        add(ChineseWords.words.description); add(own, atLeast: 2); if !inHongKong { add("网络=網路", atLeast: 2) }
        return b
    }()
    private static let inHongKong = Locale.preferredLanguages.contains { $0.contains("HK") || $0.contains("MO") }
    /// Words the dictionary lacks, or writes in a way that is unusual in Taiwan today.
    private static let own = """
        是只=是只 个中=個中 一出=一出 一出戏=一齣戲 一出好戏=一齣好戲 一出闹剧=一齣鬧劇 西后=西後 长发生=長發生 换发=換發 换发型=換髮型 换发色=換髮色 县里港=縣里港 卡里=卡裡 记本里=記本裡 课本里=課本裡 书本里=書本裡 剧本里=劇本裡 电线杆=電線桿 转台=轉台 疗愈=療癒
        浪冲走=浪沖走 这么大只=這麼大隻 那么大只=那麼大隻 好大只=好大隻 总汇三明治=總匯三明治 晒成干=曬成乾 提升=提升 布局=布局 布告=布告 布告栏=布告欄
        唯一只有=唯一只有 干净=乾淨 管干净=管乾淨 什么好干=什麼好幹 姓钟=姓鍾 冲一下=沖一下 家具=家具 家具行=家具行 雇用=僱用 蛋卷=蛋捲 蛋卷冰淇淋=蛋捲冰淇淋 胡同=胡同 赞叹=讚嘆 折好=摺好 折起来=摺起來 折衣服=摺衣服 折棉被=摺棉被
        葱花=蔥花 葱花面包=蔥花麵包 借由=藉由 半导体=半導體 向往=嚮往 回避=迴避 拐杖=拐杖 相冲突=相衝突 如干脆=如乾脆 来复习=來複習 回复原状=回復原狀 回复健康=回復健康 回复体力=回復體力 回复平静=回復平靜 胡须=鬍鬚
        了解=了解 不了解=不了解 计划=計畫 计划书=計畫書 筹划=籌畫 宣布=宣布 公布=公布 公布栏=公布欄 分布=分布 发布=發布 发布会=發布會 散布=散布 颁布=頒布 遍布=遍布 链接=連結 占=占 占领=占領 占用=占用 占有=占有 独占=獨占
        年历史=年歷史 托福=托福 回归=回歸 回归现实=回歸現實 回复=回覆 我回复=我回覆 请回复=請回覆 恢复=恢復 回复正常=回復正常 自制力=自制力 制程=製程 制氨=製氨 自制节目=自製節目 断舍离=斷捨離 闹哄哄=鬧哄哄 一哄而散=一哄而散 破表=破表 斗内=斗內 斗六=斗六 斗南=斗南
        干嘛=幹嘛 干吗=幹嘛 干话=幹話 干什么=幹什麼 成干=成乾 柿子干=柿子乾 干柿子=乾柿子 面干=麵乾 擦干=擦乾 吹干=吹乾 晒干=曬乾 晾干=晾乾 烘干=烘乾 冲咖啡=沖咖啡 冲杯=沖杯 冲一杯=沖一杯 冲两杯=沖兩杯 冲茶=沖茶 冲泡=沖泡 冲奶粉=沖奶粉 冲牛奶=沖牛奶 冲个澡=沖個澡
        冲个凉=沖個涼 冲凉=沖涼 冲澡=沖澡 冲完澡=沖完澡 冲水=沖水 冲马桶=沖馬桶 冲厕所=沖廁所 冲走=沖走 冲掉=沖掉 冲干净=沖乾淨 冲洗=沖洗 冲昏头=沖昏頭 冲冲冲=衝衝衝 面店=麵店 面馆=麵館 面摊=麵攤 面包=麵包 面包店=麵包店 面条=麵條 面团=麵團 面粉=麵粉 面食=麵食 面线=麵線
        馄饨面=餛飩麵 意面=意麵 拉面=拉麵 乌龙面=烏龍麵 凉面=涼麵 干面=乾麵 汤面=湯麵 泡面=泡麵 炒面=炒麵 拌面=拌麵 煮面=煮麵 牛肉面=牛肉麵 阳春面=陽春麵 方便面=方便麵 担仔面=擔仔麵 鸡丝面=雞絲麵 锅烧面=鍋燒麵 意大利面=義大利麵 义大利面=義大利麵 好凶=好兇 很凶=很兇 太凶=太兇 凶巴巴=兇巴巴
        松了=鬆了 鞋带松=鞋帶鬆 系好=繫好 系紧=繫緊 系上=繫上 系鞋带=繫鞋帶 系领带=繫領帶 系安全带=繫安全帶 系着=繫著 卤肉=滷肉 卤肉饭=滷肉飯 卤味=滷味 卤蛋=滷蛋 合伙=合夥 合伙人=合夥人 书签=書籤 标签=標籤 沉迷=沉迷 深沉=深沉 阴沉=陰沉 沉睡=沉睡 沉默=沉默 点赞=點讚 按赞=按讚 赞助=贊助 赞成=贊成 赞同=贊同 参赞=參贊
        老板娘=老闆娘 尽快=儘快 尽量=儘量 尽早=儘早 尽管=儘管 手写=手寫 柜台=櫃檯 抽烟=抽菸 吸烟=吸菸 香烟=香菸 朱砂=朱砂 手游=手遊 社游=社遊 重制=重製 范冰冰=范冰冰 范玮琪=范瑋琪 于美人=于美人 后里=后里
        """
    private static let titles = "(?=先生|小姐|女士|太太|老師|教授|醫師|醫生|律師|經理|總經理|主任|委員|同學|阿姨|叔叔|伯伯|董事長|大哥|大姐|媽媽|爸爸|爺爺|奶奶)"
    private static let end = "(?=[，。？！：；、\\s]|$)"
    private static let rules: [(NSRegularExpression, String)] = [
        // "這隻花貓" is a cat, "這只花了五分鐘" is "only".
        ("(?<=[這那])隻(?=[是有能要會好剩需想可不為應在得對讓用算限差管說因賣寫做去看買給夠到占佔拿講聽留考喝住賺愛懂知記認收付學教試吃]|花(?![貓狗豹紋色白斑]))", "只"),
        ("(?<=哪)只(?!是|有|能)", "隻"), ("(?<=[這那兩幾])只(?=[的都也很太真比叫][^，。]|小|大|黑|白|灰|手|腳|眼|耳)", "隻"), ("(?<=[這那兩幾])只" + end, "隻"),
        ("不準(?=[^，。？！：；、\\s的了嗎吧啊啦喔確時備則])", "不准"), ("[菸煙]鬥", "菸斗"),
        ("回復(?=(?:你|您|我|他|她)?的?(?:郵件|電郵|信件|訊息|信息|消息|簡訊|短信|留言|評論|問題|客|電話|LINE)|你|您|我|他|她|一下)", "回覆"),
        ("(?<=還沒|快|全|有點|杯子|毛巾|鞋子|褲子|嘴巴|喉嚨|衣服|頭髮|油漆|地板|口|吹|晒|曬|弄|擦)幹(?=[，。？！\\s了嗎]|$)", "乾"), ("颳(?!風|大風|颱|起|著|強)", "刮"),
        ("(?<=[很好太超真有點])困(?![難擾惑境在住於獸])", "睏"), ("(?<![被受圍])困(?=了|的時候|死)", "睏"),
        // Family names in front of a title.
        ("(?<![示模規師典風防軌就])範" + titles, "范"), ("(?<=[是找叫問和跟給請與見的，。！？：、\\s]|^)於" + titles, "于"), ("(?<![點分秒時敲撞警鬧台])[鐘鍾]" + titles, "鍾"),
        ("(?<![糊])塗" + titles, "涂"), ("(?<![旅郊出導巡環夜春秋畢])遊" + titles, "游"), ("(?<![其業剩多])餘" + titles, "余"),
        ("週(?=杰倫|一鳴|星馳|潤發|子瑜|董(?!事)|華健|迅|恩來|渝民|湯豪|興哲|處除三害|慧敏|海媚|冬雨|深)", "周"),
        // A place is a 里, the inside is 裡.
        ("(?<=[0-9]|[0-9]\\s)裡(?!面|頭|邊)", "里"), ("裡(?=守望相助|活動中心|辦公處|長辦公|民大會|民活動)", "里"), ("(?<![0-9零一二三四五六七八九十百千萬幾]|[0-9]\\s)海里", "海裡"),
        ("(?<=[這那]台|[一這那]支|[一這那]塊|[一這那]隻)表(?![演示達現格單情面])", "錶"), ("(?<=[很太好真])沖(?![洗水泡澡咖茶])", "衝"), ("(?<=有)云" + end, "雲"),
        // Noodles, not faces.
        ("(?<![上下裡外前後對方東西南北表])面(?=[很真太超不最更也都還蠻滿挺好非常]{0,3}(?:好吃|難吃))", "麵"), ("(?<=有點|有一點|太|很|好)松" + end, "鬆"),
        ("(?<=吃|吃完)面(?=前[，先要請])", "麵"), ("(?<=[買賣要])面" + end, "麵"),
        ("(?<=[碗吃煮加])面(?![對前臨試具部談子孔板積面向試])", "麵"), ("(?<=吃[了過點完著碗的個])面(?![對前臨試具部談子孔板積向])", "麵"), ("(?<=吃什麼|吃哪種|吃這種|吃一點|想吃點|吃泡|碗的|包的)面(?![對前臨試具部談子孔板積向])", "麵"),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    // MARK: Corrections

    /// "王小明" from the dictionary, heard as "王曉明". Chinese has no spaces, so whole words cannot be looked up the way English ones are.
    struct Names: Sendable {
        private let swaps: [(from: String, to: String)], names: [(text: [Character], sound: [String])]
        init?(_ entries: [DictionaryEntry]) {
            let han = entries.filter { $0.term.count >= 2 && $0.term.contains(where: Chinese.isHan) }
            guard !han.isEmpty else { return nil }
            swaps = han.flatMap { e in e.aliases.filter { $0.count >= 2 && $0.contains(where: Chinese.isHan) }.map { ($0, e.term) } }.sorted { $0.0.count > $1.0.count }
            // Two syllables sound like too many other words; from three on, the same sounds with the same tones are the name.
            names = han.filter { $0.term.count >= 3 && $0.term.allSatisfy(Chinese.isHan) }.map { (Array($0.term), $0.term.map { Chinese.sound($0) }) }
        }
        func spell(_ text: String) -> String {
            guard text.contains(where: Chinese.isHan) else { return text }
            var t = text
            for s in swaps where t.contains(s.from) && !(s.to.contains(s.from) && t.contains(s.to)) {
                var c = Array(t), words: [Range<Int>]?; let from = Array(s.from), to = Array(s.to)
                for i in stride(from: c.count - from.count, through: 0, by: -1) where c[i] == from[0] && Array(c[i..<min(c.count, i + from.count)]) == from {
                    if words == nil { words = Chinese.joined(t) }
                    if !Chinese.cuts(i..<(i + from.count), words!) { c.replaceSubrange(i..<(i + from.count), with: to) }
                }
                t = String(c)
            }
            guard !names.isEmpty else { return t }
            var c = Array(t), words: [Range<Int>]?; let sounds = c.map { Chinese.sound($0) }
            for n in names where c.count >= n.text.count {
                for i in 0...(c.count - n.text.count) where sounds[i] == n.sound[0] && Array(sounds[i..<(i + n.text.count)]) == n.sound && Array(c[i..<(i + n.text.count)]) != n.text {
                    if words == nil { words = Chinese.joined(t) }
                    if !Chinese.cuts(i..<(i + n.text.count), words!) { c.replaceSubrange(i..<(i + n.text.count), with: n.text) }
                }
            }
            return String(c)
        }
    }
    /// The everyday words in a text that a name must not cut through: "家營" is not there in "國家營運".
    private static func joined(_ t: String) -> [Range<Int>] { let c = Array(t); return tokens(t).filter { $0.count >= 4 || $0.count >= 2 && everyday(String(c[$0])) } }
    private static func cuts(_ r: Range<Int>, _ words: [Range<Int>]) -> Bool {
        words.contains { ($0.lowerBound < r.lowerBound && r.lowerBound < $0.upperBound) || ($0.lowerBound < r.upperBound && r.upperBound < $0.upperBound) }
    }
    /// Is this a word that everybody says? Looked up right in the list, so that it takes no memory.
    static func everyday(_ s: String) -> Bool {
        guard (2...3).contains(s.count), let key = s.applyingTransform(StringTransform("Hant-Hans"), reverse: false).map({ Array($0.utf8) }), key.count == s.count * 3 else { return false }
        let list = s.count == 2 ? ChineseWords.everyday2 : ChineseWords.everyday3
        return list.withUTF8Buffer { all in
            var low = 0, high = all.count / key.count
            while low < high {
                let mid = (low + high) / 2, word = all[(mid * key.count)..<((mid + 1) * key.count)]
                if word.elementsEqual(key) { return true }
                if word.lexicographicallyPrecedes(key) { low = mid + 1 } else { high = mid }
            }
            return false
        }
    }
    /// How one character sounds, with its tone.
    static func sound(_ c: Character) -> String {
        isHan(c) ? String(c).applyingTransform(.mandarinToLatin, reverse: false) ?? String(c) : String(c)
    }
    private static func bare(_ s: String) -> String { s.folding(options: .diacriticInsensitive, locale: nil) }

    /// Only the wrong name was typed: the whole sentence with it in the one place that sounds the same. Nil when there is none, or more than one.
    static func whole(_ part: String, in heard: String) -> String? {
        let p = Array(part.filter { !$0.isWhitespace && !$0.isPunctuation }), h = Array(heard)
        guard p.count >= 2, p.count * 10 < h.count * 6, p.allSatisfy(isHan) else { return nil }
        let want = p.map { bare(sound($0)) }, sounds = h.map { bare(sound($0)) }
        let at = (0...(h.count - p.count)).filter { Array(sounds[$0..<($0 + p.count)]) == want }
        guard at.count == 1 else { return nil }
        return String(h[..<at[0]] + p + h[(at[0] + p.count)...])
    }
    /// A word that sounds like what was heard but is written with other characters. Nothing else is learned: another word means it was reworded.
    /// An everyday word is right in other sentences, so it is never replaced ("反映" for "反應"). What could be a word has to be corrected the same way twice.
    static func lesson(heard: String, meant: String, past: [VoiceNote]) -> [DictionaryEntry] {
        let a = heard.filter { !$0.isWhitespace && !$0.isPunctuation }, b = meant.filter { !$0.isWhitespace && !$0.isPunctuation }
        let x = Array(a), y = Array(b)
        // The same number of characters: only then does each one stand for the one at its place.
        guard x.count == y.count, x.count >= 2, x != y, b.contains(where: isHan) else { return [] }
        let off = x.indices.filter { x[$0] != y[$0] }
        guard off.count * 2 <= x.count + 2, off.allSatisfy({ isHan(x[$0]) && isHan(y[$0]) && bare(sound(x[$0])) == bare(sound(y[$0])) }) else { return [] }
        var out: [DictionaryEntry] = []
        for r in words(y, around: off, heard: x) where r.count >= 2 {
            let term = String(y[r]), alias = String(x[r])
            guard !out.contains(where: { $0.term == term }) else { continue }
            let after = fixes(alias, term)
            if after == 1 || after == 2 && past.contains(where: { n in (n.full ?? n.meant)?.contains(term) == true && n.heardWords.map(\.text).joined().contains(alias) }) { out.append(.init(term: term, aliases: [alias])) }
        }
        return out
    }
    /// After how many corrections `alias` is replaced everywhere. Nil: never.
    static func fixes(_ alias: String, _ term: String) -> Int? {
        let c = Array(alias), t = Array(term)
        guard c.count >= 2, !everyday(alias) else { return nil }
        // "何時能", "再加" and "高反映" are only everyday words that stand next to each other.
        let parts = tokens(alias), said = c.contains(where: little.contains)
        if parts.contains(where: { $0.count >= 2 }), parts.allSatisfy({ $0.count >= 2 ? everyday(String(c[$0])) : little.contains(c[$0.lowerBound]) }) { return nil }
        // "陳文化" for "陳文華": a family name with a word behind it is most likely a name.
        if c.count == 3, t.count == 3, c[0] == t[0], everyday(String(t[1...])) { return little.contains(c[0]) ? nil : 2 }
        if everyday(term) { return said || isWord(alias) ? nil : 2 }
        return isWord(alias) || said && c.count == 2 ? 2 : 1
    }
    private static func isWord(_ s: String) -> Bool { tokens(s).count == 1 }
    /// The words that the changed characters belong to. macOS takes most names apart ("王/詩/涵"), so those are put together again.
    private static func words(_ y: [Character], around off: [Int], heard x: [Character]) -> [Range<Int>] {
        let all = tokens(String(y))
        func alone(_ i: Int) -> Bool { all.contains { $0 == i..<(i + 1) } && isHan(y[i]) }
        func joins(_ i: Int) -> Bool { y.indices.contains(i) && alone(i) && !little.contains(y[i]) }
        var out: [Range<Int>] = []
        for i in off where !out.contains(where: { $0.contains(i) }) {
            guard let own = all.first(where: { $0.contains(i) }) else { continue }
            // A family name and two characters.
            if let p = [i - 2, i - 1, i].first(where: { p in
                p >= 0 && p + 2 < y.count && surnames.contains(y[p]) && !(p > 0 && y[p - 1] == y[p]) && y[p...(p + 2)].allSatisfy(isHan) && !little.contains(y[p + 1]) && !little.contains(y[p + 2])
                    && all.allSatisfy { $0.lowerBound >= p + 3 || $0.upperBound <= p + 3 }
            }) { out.append(p..<(p + 3)); continue }
            if own.count >= 2 { if own.count <= 8 { out.append(own) }; continue }
            // A first name on its own. "再" for "在" is no name.
            if little.contains(y[i]) || little.contains(x[i]) { out.append(own) }
            else if joins(i + 1) { out.append(i..<(i + 2)) } else if joins(i - 1) { out.append((i - 1)..<(i + 1)) } else { out.append(own) }
        }
        return out
    }
    private static let surnames = Set("陳林黃張李王吳劉蔡楊許鄭謝洪郭邱曾廖賴徐周葉蘇莊呂江何蕭羅高潘簡朱鍾彭游詹胡施沈余盧梁趙顏柯翁魏孫戴范方宋鄧杜傅侯曹薛丁卓阮馬董温溫唐藍石蔣古紀姚連馮歐程湯黎田康姜汪白鄒尤巫鐘涂龔嚴韓袁夏邵錢陸伍鄺關譚麥霍陈黄张吴刘杨许郑谢赖叶苏庄吕萧罗简钟卢赵颜孙邓冯欧汤邹龚严韩钱陆邝关谭麦")
    /// Said all the time on their own, so they are never a part of a first name.
    private static let little = Set("的得地了着著過在再是事有又也已以我你您他她它們這那哪個些此其之就都很太最更不沒无無別要會能可想去來到從給對跟和與及或但而因為所把被讓叫請用做作坐座說話講問看見找等打寫讀聽吃喝買賣拿放走跑開關上下左右前後里裡外中內大小多少好壞新舊高低快慢年月日天時分秒點半次件張本位只隻條塊元錢號樓一二兩三四五六七八九十百千萬零幾每各某誰什麼怎嗎呢吧啊喔嗯啦呀才剛正常先還再後")

    /// "呃" is the Chinese "uh". "打呃" and "呃逆" are hiccups, and "額" is only one when it stands on its own.
    static func withoutHesitation(_ s: String) -> String {
        var t = s
        for (r, to) in hesitation { t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: to) }
        return t
    }
    private static let hesitation: [(NSRegularExpression, String)] = [
        ("(?<=^|[，。？！、；：…])[呃額额]+[，、…]+", ""), ("[，、…]+[呃額额]+(?=[。？！])", ""), ("(?<!打)呃+(?!逆)[，、…]*", ""),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    // MARK: Changed in the other app

    /// Is this a text in Chinese? Japanese has kana in it.
    static func isText(_ s: String) -> Bool {
        let han = s.filter(isHan).count
        return han > 0 && !s.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) } && han >= s.split { !($0.isLetter && !isHan($0)) }.count      // "我用 Google Maps 找路"
    }
    /// Where two texts differ, character by character, without marks and spaces.
    private static func differ(_ x: [Character], _ y: [Character]) -> [(was: Range<Int>, now: Range<Int>)] {
        var p = 0, s = 0
        while p < min(x.count, y.count), x[p] == y[p] { p += 1 }
        while s < min(x.count, y.count) - p, x[x.count - 1 - s] == y[y.count - 1 - s] { s += 1 }
        let a = Array(x[p..<(x.count - s)]), b = Array(y[p..<(y.count - s)]), n = a.count, m = b.count
        guard n > 0, m > 0 else { return n + m > 0 ? [(p..<(p + n), p..<(p + m))] : [] }
        var d = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { d[i][0] = Int32(i) }
        for j in 0...m { d[0][j] = Int32(j) }
        for i in 1...n { for j in 1...m { d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)) } }
        var i = n, j = m, same: [(Int, Int)] = []
        while i > 0, j > 0 {
            if a[i - 1] == b[j - 1], d[i][j] == d[i - 1][j - 1] { i -= 1; j -= 1; same.append((i, j)) }
            else if d[i][j] == d[i - 1][j - 1] + 1 { i -= 1; j -= 1 }
            else if d[i][j] == d[i - 1][j] + 1 { i -= 1 } else { j -= 1 }
        }
        var out: [(was: Range<Int>, now: Range<Int>)] = [], u = 0, v = 0
        for (f, g) in same.reversed() + [(n, m)] {
            if f > u || g > v { out.append(((p + u)..<(p + f), (p + v)..<(p + g))) }
            u = f + 1; v = g + 1
        }
        return out
    }
    private static func letters(_ s: [Character]) -> [Int] { s.indices.filter { !s[$0].isWhitespace && !s[$0].isPunctuation } }
    /// The text with only the misheard characters put right: those that were changed into others that sound the same.
    static func edit(_ pasted: String, _ edited: String) -> Learning.Edit {
        var out = Learning.Edit(), text = Array(pasted.trimmingCharacters(in: .whitespacesAndNewlines))
        let at = letters(text), x = at.map { text[$0] }, new = Array(edited), y = letters(new).map { new[$0] }
        guard !x.isEmpty, !y.isEmpty, x.count <= 1200, y.count <= 2400 else { return out }
        let all = differ(x, y)
        // Hardly anything stayed: something else was written.
        guard all.reduce(0, { $0 + $1.was.count }) * 2 <= x.count + 2 else { return out }
        var fixed = x, off: [Int] = []
        for c in all where !c.was.isEmpty && c.now.count >= c.was.count {
            let was = Array(x[c.was]), n = was.count
            // Written on right before or behind it: the part that sounds like it stands for it.
            for part in [Array(y[c.now].prefix(n)), Array(y[c.now].suffix(n))] where zip(was, part).allSatisfy({ isHan($0) && isHan($1) && bare(sound($0)) == bare(sound($1)) }) {
                for (k, i) in c.was.enumerated() where part[k] != x[i] { fixed[i] = part[k]; off.append(i) }
                break
            }
        }
        guard !off.isEmpty else { return out }
        for i in off { text[at[i]] = fixed[i] }
        out.meant = String(text)
        out.swaps = words(fixed, around: off, heard: x).map { .init(heard: String(x[$0]), meant: String(fixed[$0]), known: fixes(String(x[$0]), String(fixed[$0])) == 2) }
        return out
    }
    /// Was a word swapped for another one? While somebody is still typing its sounds (ㄅㄆㄇ, pinyin), that is not known yet.
    static func reworded(_ pasted: String, _ edited: String) -> Bool {
        let a = Array(pasted), b = Array(edited), x = letters(a).map { a[$0] }, y = letters(b).map { b[$0] }
        guard x.count <= 1200, y.count <= 2400 else { return false }
        return differ(x, y).contains { !$0.was.isEmpty && !$0.now.isEmpty && y[$0.now].allSatisfy(isHan) }
    }
    static func put(_ swaps: [Learning.Edit.Swap], into heard: String) -> String? {
        var t = heard
        for s in swaps { guard let r = t.range(of: s.heard) else { return nil }; t.replaceSubrange(r, with: s.meant) }
        return t
    }
    /// Words in a text without spaces, as places of characters.
    private static func tokens(_ s: String) -> [Range<Int>] {
        let t = NLTokenizer(unit: .word); t.string = s; t.setLanguage(.traditionalChinese)
        return t.tokens(for: s.startIndex..<s.endIndex).map { s.distance(from: s.startIndex, to: $0.lowerBound)..<s.distance(from: s.startIndex, to: $0.upperBound) }
    }
}
