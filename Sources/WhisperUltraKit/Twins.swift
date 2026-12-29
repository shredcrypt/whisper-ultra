import Foundation

/// Two that stand next to each other and are not the same thing: "Left knee, sorry, right knee", "Flat 9, um, 90 Harbour Row", "their, there, and they're", "We take cards, sorry, no cheques."
/// English only.
extension Stays {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let sounds = set("um uh er erm hmm")
    private static let turning = set("no sorry mean meant actually rather scratch wait strike correction")
    private static let dets = set("the a an my your his her our their this that")
    /// Written differently, said the same.
    static let same = ["their there they're theirs there's", "to too two", "our are hour hours", "where wear were we're", "your you're yours", "its it's", "by buy bye", "for four fore", "here hear", "write right rite", "than then", "affect effect", "know no now", "whose who's", "sea see", "one won"].map(set)
    static let doors = set("flat unit room lot office suite apartment house table bus size year page platform question chapter seat gate row aisle bay desk level floor block line track lane ward exit")

    static func twins(_ words: [Word], _ b: [String], pauses: [Character?], ends: [Bool]) -> [ClosedRange<Int>] {
        let n = b.count
        guard n >= 4 else { return [] }
        var out: [ClosedRange<Int>] = []
        func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
        func pause(_ k: Int) -> Character? { k >= 0 && k < n ? pauses[k] : "." }
        func full(_ w: String) -> Bool { !w.isEmpty && !Polish.isFunctionWord(w) }
        func figure(_ k: Int) -> Bool { k >= 0 && k < n && (Polish.isNumber(b[k]) || words[k].text.first?.isNumber == true) }
        func hold(_ a: Int, _ z: Int) { if a <= z { out.append(max(0, a)...min(n - 1, z)) } }
        for i in 0..<n where !b[i].isEmpty {
            let next = at(i + 1)
            // "We take cards, sorry, no cheques."
            if i > 1, notice(b, i, pause: pause, name: { words[$0].text.first?.isUppercase == true && Polish.isNameLike(words[$0].text) }) { var z = i + 2; while z < n - 1, pause(z) == nil { z += 1 }; hold(max(0, i - 2), z) }
            if let z = sounded(b, i, pause: pause) { hold(i, z); if i > 0, pause(i - 1) == nil { hold(i - 1, i) } }
            // "I want to, too, if there's room."
            if b[i] == "to", pause(i) == ",", next == "too", pause(i + 1) != nil, ["want", "wants", "wanted", "like", "love", "need", "have", "going", "hope", "hoping", "used", "able", "ought", "try", "trying"].contains(at(i - 1)) { hold(i - 1, i + 1) }
            // "Add the sugar to the flour."
            if ["to", "into", "onto", "with", "over"].contains(b[i]), i > 2, dets.contains(at(i - 2)), full(at(i - 1)), dets.contains(next), full(at(i + 2)), at(i - 1) != at(i + 2), full(at(i - 3)), !Tidy.places.contains(at(i - 3)), (i - 3...i + 1).allSatisfy({ pause($0) == nil }), !b[(i + 2)..<min(n, i + 24)].contains(where: turning.contains) { hold(i - 3, i + 2) }
            // "Did you do the to do list?", "Go to the in in tray."
            if next == "to", at(i + 2) == "do", ["list", "lists", "app", "items", "item"].contains(at(i + 3)), dets.contains(b[i]), pause(i) == nil, pause(i + 1) == nil, pause(i + 2) == nil { hold(max(0, i - 2), i + 3) }
            if b[i] == "in", ["tray", "box"].contains(next), at(i - 1) == "in", dets.contains(at(i - 2)), pause(i - 1) == nil { hold(i - 2, i + 1) }
            // "Flat 9, um, 90 Harbour Row", "Buy 6, um, 6 inch screws"
            if figure(i), pause(i) == ",", sounds.contains(next) {
                var k = i + 1; while k < n, sounds.contains(b[k]) { k += 1 }
                if k < n, twoNumbers(b, i, k, pause: pause) { hold(max(0, i - 1), i); hold(k, k + 1) }
            }
            // "I called them five times, five times, and nobody answered.", "a whole week, a whole week, for one signature"
            if pause(i) == ",", i > 1 { for k in 2...3 where i + k < n && i - k >= 0 && pause(i + k) == "," && b[(i - k + 1)...i].elementsEqual(b[(i + 1)...(i + k)]) && (figure(i - k + 1) && k == 2 && !figure(i) || ["whole", "entire", "single"].contains(at(i - 1)) && k == 3) && (i - k + 1..<i).allSatisfy({ pause($0) == nil }) && (i + 1..<i + k).allSatisfy({ pause($0) == nil }) { hold(i - k + 1, i + k) } }
            // "I love you, I love how you laugh.", "I hate it, I hate how it smells.": both are whole.
            if i > 1, pause(i) == ",", ["you", "it"].contains(b[i]), i == 2 || pause(i - 3) != nil || ["and", "but", "because", "so", "oh"].contains(at(i - 3)), ["i", "we", "they", "you", "he", "she"].contains(at(i - 2)), next == b[i - 2], at(i + 2) == b[i - 1], pause(i + 2) == nil, at(i + 3) != b[i], ["love", "hate", "like", "see", "saw", "know", "knew", "need", "miss", "missed", "trust", "hear", "heard", "feel", "felt", "loves", "hates", "likes", "loved", "hated", "liked", "get", "understand", "believe"].contains(b[i - 1]) { hold(i - 2, i + 2) }
            // "The thing is, sorry is not a word they use."
            if ["sorry", "actually", "wait", "like"].contains(b[i]), ["is", "was"].contains(next), pause(i) == nil, i > 1, pause(i - 1) == ",", ["is", "was"].contains(at(i - 1)) || sounds.contains(at(i - 1)) && ["is", "was"].contains(at(i - 2)) { hold(sounds.contains(at(i - 1)) ? i : i - 1, i + 1) }
            // "He went to Paris, actually stayed there a month."
            if b[i] == "actually" || b[i] == "rather" && at(i - 1) == "or", pause(i) == nil, let c = Optional(b[i] == "rather" ? i - 1 : i), c > 2, pause(c - 1) == ",", past(next), at(i + 2) != b[c - 1] {
                var s = c - 1; while s > 0, pause(s - 1) == nil { s -= 1 }
                if ["i", "he", "she", "we", "they", "it", "you"].contains(b[s]), b[(s + 1)..<c].contains(where: past), !b[(s + 1)..<c].contains(next), Tidy.places.contains(at(c - 2)) || at(c - 2) == "to" { hold(s, i + 1) }
            }
        }
        return out
    }
    private static func past(_ s: String) -> Bool { s.count > 4 && s.hasSuffix("ed") || Tidy.pasts.contains(s) }
    /// "…, sorry, no cheques": they are sorry that there are none.
    static func notice(_ b: [String], _ i: Int, pause: (Int) -> Character?, name: (Int) -> Bool) -> Bool {
        guard i > 0, i + 2 < b.count, b[i] == "sorry", b[i + 1] == "no", pause(i - 1) == ",", pause(i) == ",", pause(i + 1) == nil else { return false }
        let x = b[i + 2]
        // "There's no milk, sorry, no oat milk": the same thing, said better.
        if let k = (i + 2..<b.count).first(where: { pause($0) != nil }), k > i + 2, k < i + 6, b[k] == b[i - 1], (max(0, i - 4)..<i).contains(where: { ["no", "any"].contains(b[$0]) }) { return false }
        return !x.isEmpty && !Polish.isFunctionWord(x) && !Polish.isNumber(x) && x.first?.isNumber != true && !Polish.isMonthOrDay(x) && !Tidy.places.contains(x) && !dets.contains(x) && !name(i + 2) && !["wait", "scratch", "make", "today", "tomorrow", "tonight", "it's", "not", "actually"].contains(x) && !Swaps.ordinals.contains(x)
    }
    /// "their, there, and they're", "to, too and two": the last of them.
    static func sounded(_ b: [String], _ i: Int, pause: (Int) -> Character?) -> Int? {
        guard pause(i) == ",", i + 2 < b.count, let s = same.first(where: { $0.contains(b[i]) }), s.contains(b[i + 1]), b[i + 1] != b[i] else { return nil }
        var k = i + 2; if ["and", "or"].contains(b[k]) { k += 1 } else { return nil }
        return k < b.count && s.contains(b[k]) && b[k] != b[i] && b[k] != b[i + 1] ? k : nil
    }
    /// The number of a door and the one of the street, or how many and how big.
    static func twoNumbers(_ b: [String], _ i: Int, _ k: Int, pause: (Int) -> Character?) -> Bool {
        guard k + 1 < b.count, Polish.isNumber(b[k]) || b[k].first?.isNumber == true, pause(k) == nil, let next = Optional(b[k + 1]), !next.isEmpty, !Polish.isFunctionWord(next), !Polish.isNumber(next), !Polish.isMonthOrDay(next), !["please", "today", "tomorrow", "tonight", "now", "instead", "o'clock", "am", "pm"].contains(next) else { return false }
        let before = i > 0 ? b[i - 1] : ""
        if doors.contains(before) { return !(b[k].count == b[i].count && b[i].count > 1 && b[k].first == b[i].first) }
        let sizes = Set(["inch", "litre", "liter", "gram", "pound", "metre", "meter", "foot", "kilo", "watt", "euro", "dollar", "cent", "minute", "hour", "page", "millimetre", "centimetre", "mil", "ounce", "pint"])
        return sizes.contains(next) && k + 2 < b.count && !Polish.isFunctionWord(b[k + 2]) && pause(k + 1) == nil || b[..<i].suffix(4).contains("score") && Held.units.contains(next)
    }
}

extension Swaps.Text {
    private static let codes: Set<String> = ["gate", "seat", "room", "table", "flight", "bus", "platform", "flat", "unit", "row", "terminal", "exit", "order", "version", "train", "ticket", "bay", "desk"]
    private static let ours: Set<String> = ["we'll", "we", "let's", "i'll", "you", "we're"]

    func twin(_ i: Int) -> [Word]? {
        guard i > 0, mark(i - 1) == "," else { return nil }
        return knee(i) ?? tail(i) ?? butMean(i) ?? toTo(i) ?? andLike(i) ?? coded(i) ?? insteadDo(i) ?? justTo(i)
    }
    private func opening(_ i: Int) -> Int { (0..<i).last { ends($0) }.map { $0 + 1 } ?? 0 }
    /// "Left knee, sorry, right knee, please mark it."
    private func knee(_ i: Int) -> [Word]? {
        let e = past(i), p = i - 2
        guard e > i, p >= 0, p == 0 || ends(p - 1), e + 1 < n, mark(p) == nil, mark(e) == nil, mark(e + 1) != nil, b[p + 1] == b[e + 1], b[p] != b[e], content(b[p]), content(b[e]), content(b[p + 1]), !number(b[e]), !b[p].contains("'"), !b[e].contains("'"), !b[e].hasSuffix("ly"), Swaps.kinds.contains(where: { $0.contains(b[p]) && $0.contains(b[e]) }) || !Kinds.isDoing(b[p]) && !Kinds.isDoing(b[e]) || ["morning", "evening", "night", "day"].contains(b[p]) else { return nil }
        var x = w[e]; x.text = Polish.capitalised(x.text)
        return Array(w[..<p]) + [x] + w[(e + 1)...]
    }
    /// "01632 960 428, sorry, 960 482": only the end of it was wrong.
    private func tail(_ i: Int) -> [Word]? {
        let e = past(i)
        guard e > i, e + 1 < n, let r = (e..<n).first(where: { mark($0) != nil }), r - e >= 1 else { return nil }
        let group = { (k: Int) in !self.b[k].isEmpty && (self.b[k].allSatisfy(\.isNumber) || Swaps.Text.units.contains(self.b[k]) || self.b[k] == "zero" || self.b[k] == "oh") }
        let size = { (k: Int) in self.b[k].allSatisfy(\.isNumber) ? self.b[k].count : 1 }
        guard (e...r).allSatisfy(group) else { return nil }
        var p = i; while p > 0, group(p - 1), p == i || mark(p - 1) == nil { p -= 1 }
        let k = r - e + 1, old = i - p
        guard old > k, old > 2, zip((i - k)..<i, e...r).allSatisfy({ size($0) == size($1) }), !equal((i - k)..<i, e..<(r + 1)), (p..<i).contains(where: { size($0) > 1 }) || old > 3 else { return nil }
        return Array(w[..<(i - k)]) + w[e...]
    }
    /// "We said Monday, but, sorry, I mean Tuesday."
    private func butMean(_ i: Int) -> [Word]? {
        guard ["but", "so", "and"].contains(b[i]), mark(i) == ",", b[i - 1] != "no", b[i - 1] != "yes" else { return nil }
        let e = past(i + 1)
        guard e > i + 2, b[e - 1] == "mean", b[e - 2] == "i", mark(e - 1) == nil, let r = (e..<n).first(where: { mark($0) != nil }), ends(r), r - e < 3 else { return nil }
        return Array(w[..<i]) + w[(e - 2)...]
    }
    /// "from 5 to 1 to, to 15 to 1"
    private func toTo(_ i: Int) -> [Word]? {
        guard b[i] == "to", b[i - 1] == "to", mark(i) == nil, i > 1, number(b[i - 2]), number(at(i + 1)) else { return nil }
        return Array(w[..<(i - 1)]) + w[i...]
    }
    /// "candles and, like, forty chairs"
    private func andLike(_ i: Int) -> [Word]? {
        guard b[i] == "like", mark(i) == ",", ["and", "or"].contains(b[i - 1]), number(at(i + 1)) || Swaps.dets.contains(at(i + 1)) else { return nil }
        var x = w[i - 1]; x.text = bared(x.text)
        return Array(w[..<(i - 1)]) + [x] + w[(i + 1)...]
    }
    /// "Send it to the whole team, no, just to Anneke for now."
    private func justTo(_ i: Int) -> [Word]? {
        let e = past(i)
        guard e > i, e + 2 < n, b[i..<e].contains("no") || b[i..<e].contains("sorry") || b[i..<e].contains("actually"), ["just", "only"].contains(b[e]), Tidy.places.contains(b[e + 1]), mark(e) == nil, let r = (e..<n).first(where: { mark($0) != nil }), ends(r), r - e < 7, let p = (max(opening(i), i - 5)..<i).last(where: { b[$0] == b[e + 1] }), p > opening(i), open(p..<(i - 1)) else { return nil }
        return Array(w[..<p]) + w[e...]
    }
    /// "Gate B12, boarding at 10:05, I mean gate B21."
    private func coded(_ i: Int) -> [Word]? {
        let e = past(i), p = opening(i)
        guard e > i, e + 1 < n, Self.codes.contains(b[p]), b[e] == b[p], mark(e) == nil, ends(e + 1), mark(p) == nil, mark(p + 1) == ",", i - p > 3, i - p < 9, open((p + 2)..<(i - 1)), w[p + 1].text.contains(where: \.isNumber), w[e + 1].text.contains(where: \.isNumber) else { return nil }
        var x = w[e + 1], z = w[i - 1]; x.text = bared(x.text) + ","; z.text = bared(z.text) + String(w[e + 1].text.last!)
        return Array(w[..<(p + 1)]) + [x] + w[(p + 2)..<(i - 1)] + [z] + w[(e + 2)...]
    }
    /// "Set it to high, actually leave it on low.", "We'll go by bus, actually let's walk."
    private func insteadDo(_ i: Int) -> [Word]? {
        guard b[i] == "actually", mark(i) == nil, i + 2 < n, i > 2, let r = (i + 1..<n).first(where: { ends($0) }), r - i < 9, w[r].text.last != "?" else { return nil }
        let p = opening(i), v = b[i + 1]
        guard i - p < 9, open(p..<(i - 1)), Tidy.places.contains(b[i - 2]) || b[i - 2] == "to" || b[i - 2] == "by", !b[(i + 1)...r].contains(where: { ["too", "also", "and", "then", "as"].contains($0) }) else { return nil }
        guard v == "let's" && Self.ours.contains(b[p]) || Lists.isChore(b[p]) && ["wait", "leave", "keep", "hold", "forget"].contains(v) && v != b[p] else { return nil }
        var x = w[i + 1]; x.text = Polish.capitalised(x.text)
        return Array(w[..<p]) + [x] + w[(i + 2)...]
    }
}
