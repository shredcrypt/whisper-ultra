import Foundation

/// Said alike on purpose: "some of it is paid, some of it is partly paid", "it's four for four", "I will write a will", "Mark, can you mark the boxes?"
/// English only.
extension Stays {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let shares = set("some half part most all both none each many few one two three plenty lots")
    private static let who = set("i we you he she they it")
    private static let dets = set("the a an my your his her our their")
    private static let pairs: Set<[String]> = [["up", "down"], ["in", "out"], ["back", "forth"], ["left", "right"], ["on", "off"], ["round", "round"], ["there", "back"]]
    static let counting = set("are is were was than will to came on in went")
    /// How many quotation marks there are.
    static func quotes(_ words: [Word]) -> Int { words.reduce(0) { $0 + $1.text.filter("\"“”".contains).count } }

    static func firm(_ words: [Word], _ b: [String], pauses: [Character?], ends: [Bool]) -> [ClosedRange<Int>] {
        let n = b.count
        guard n >= 4 else { return [] }
        var out: [ClosedRange<Int>] = []
        func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
        func pause(_ k: Int) -> Character? { k >= 0 && k < n ? pauses[k] : "." }
        func starts(_ k: Int) -> Bool { k <= 0 || k <= n && ends[k - 1] }
        func open(_ r: Range<Int>) -> Bool { !r.contains { pause($0) != nil } }
        func full(_ w: String) -> Bool { !w.isEmpty && !Polish.isFunctionWord(w) }
        func stop(_ k: Int) -> Int { (max(0, k)..<n).first { pauses[$0] != nil } ?? n - 1 }
        func hold(_ a: Int, _ z: Int) { if a <= z { out.append(max(0, a)...min(n - 1, z)) } }
        func figure(_ s: String) -> Bool { Polish.isNumber(s) || s.first?.isNumber == true }
        for i in 0..<n where !b[i].isEmpty {
            let next = at(i + 1)
            // "Some of it is done, some of it is half done", "Half the class passed, half the class nearly passed"
            if shares.contains(b[i]), starts(i) || pause(i - 1) == "," {
                let c = stop(i), d = stop(c + 1)
                if pause(c) == ",", c - i > 2, c + 3 < n, at(c + 1) == b[i], at(c + 2) == next, full(b[c]), !figure(b[c]), d - c > c - i || !b[i...c].elementsEqual(b[(c + 1)...d]), d - c >= c - i, next == "of" || next == "the" || Polish.isNumber(b[i]) && b[i...c].contains(where: { ["is", "are", "was", "were", "has", "have"].contains($0) }) { hold(i, d) }
            }
            // "It's four for four for the home side."
            if figure(b[i]), ["for", "to", "by"].contains(next), at(i + 2) == b[i], open(i..<(i + 2)), !figure(at(i + 4)), ["it's", "was", "is", "went", "are", "she's", "he's", "they're", "we're", "go", "now", "at"].contains(at(i - 1)) { hold(i - 1, i + 2) }
            // "We hired five, five more are coming."
            if figure(b[i]), pause(i) == ",", next == b[i], at(i + 2) == "more", pause(i + 1) == nil, counting.contains(at(i + 3)) { hold(i - 1, i + 3) }
            // "He talks and talks and says nothing."
            if next == "and", at(i + 2) == b[i], at(i + 3) == "and", open(i..<(i + 3)), full(b[i]), b[i].hasSuffix("s") && Kinds.isDoing(String(b[i].dropLast())) || b[i].hasSuffix("ed") || Tidy.pasts.contains(b[i]), i > 0, pause(i - 1) == nil { hold(i, i + 3) }
            // "Mark, can you mark the boxes?"
            if starts(i), pause(i) == ",", full(b[i]), Tidy.helpers.contains(next), who.contains(at(i + 2)), b[(i + 2)..<min(n, i + 6)].contains(b[i]) { hold(i, i + 2) }
            // "a just outcome", "I will write a will", "Please book a book for me.", "Present the present."
            if full(b[i]) || b[i] == "will" || b[i] == "just" || b[i] == "still", !["want", "need", "have", "get", "go", "do", "make", "think", "know", "say", "got", "had", "really", "actually", "maybe", "well", "like"].contains(b[i]), !dets.contains(at(i - 1)) {
                for j in (i + 2)..<max(i + 2, min(n - 1, i + 4)) where b[j] == b[i] && dets.contains(b[j - 1]) && open(i..<j) && b[j + 1] != next && !dets.contains(b[j + 1]) && !who.contains(b[j + 1]) && !["them", "him", "me", "us"].contains(b[j + 1]) && !(j == i + 3 && dets.contains(next)) { hold(i, j); break }
            }
            // "honest with us and with yourself"
            if Tidy.places.contains(b[i]) || ["with", "for", "to"].contains(b[i]), at(i + 2) == "and", at(i + 3) == b[i], open(i..<(i + 3)), !next.isEmpty, at(i + 4) != next, !at(i + 4).isEmpty { hold(i, i + 4) }
            // "I would not, not under any circumstances, lend it.", "I'm not, not today."
            if b[i] == "not", pause(i) == ",", next == "not", pause(i + 1) == nil, ["today", "tonight", "now", "ever", "anymore", "yet", "under", "again"].contains(at(i + 2)) || at(i + 3) == "any" || at(i + 2) == "in" && at(i + 4) == "million" { hold(i - 1, i + 2) }
            // "Carry on, on Mondays we rest."
            if b[i] == "on", pause(i) == ",", next == "on", Polish.isMonthOrDay(at(i + 2)) || at(i + 2).hasSuffix("days"), who.contains(at(i + 3)) || dets.contains(at(i + 3)) { hold(i - 1, i + 3) }
            // "From Monday, the Monday after next, the gate stays locked."
            if Polish.isMonthOrDay(b[i]), pause(i) == ",", next == "the", at(i + 2) == b[i], ["after", "before"].contains(at(i + 3)) { hold(i, i + 3) }
            // "Actually, sorry, one more question.": nothing is put right there.
            if b[i] == "one", ["more", "last", "other", "final"].contains(next), ["thing", "question", "point", "item", "note", "request"].contains(at(i + 2)), pause(i - 1) == ",", let s = (0...i).last(where: { starts($0) }), i - s < 5, b[s..<i].allSatisfy({ ["oh", "actually", "sorry", "wait", "um", "uh", "no", "and", "hold", "on", "so", "okay"].contains($0) }) { hold(s, i + 2) }
            // "Each to each", "Up and down, up and down, like a yo-yo."
            if b[i] == "each", next == "to", at(i + 2) == "each" { hold(i, i + 2) }
            if next == "and", pairs.contains([b[i], at(i + 2)]), pause(i + 2) == ",", at(i + 3) == b[i], at(i + 4) == "and", at(i + 5) == at(i + 2) { hold(i, i + 5) }
            // "Three weeks, three weeks I waited."
            if starts(i), figure(b[i]), pause(i + 1) == ",", at(i + 2) == b[i], at(i + 3) == next, pause(i + 3) == nil, who.contains(at(i + 4)) || who.contains(String(at(i + 4).prefix { $0 != "'" })) { hold(i, i + 4) }
            if ["and", "or"].contains(b[i]) {
                // "a cook, a porter and, on Fridays, a cleaner"
                if i > 0, pause(i - 1) == nil, pause(i) == ",", ["on", "in", "at", "for", "during", "after", "before", "if", "when", "once", "sometimes", "with", "from"].contains(next), !["um", "uh"].contains(next) {
                    let c = stop(i + 1)
                    if pause(c) == ",", c - i < 6, c + 1 < n, dets.contains(at(c + 1)) || full(at(c + 1)), at(c + 1) != next { hold(i, i) }
                }
                // "eggs and flour, oh, and yeast"
                if pause(i + 1) == ",", ["oh", "ah"].contains(at(i + 2)), at(i + 3) == "and", full(next) { hold(i, i + 1); hold(i + 3, i + 4) }
                // "by card, or, uh, is it cash only?"
                if i > 0, pause(i) == ",", ["um", "uh", "er"].contains(next), ["is", "are", "do", "does", "can", "should", "will", "did"].contains(at(i + 2)) { hold(i, i); hold(i + 2, i + 3) }
            }
            // "I'm not sure. Or rather, I'm sure and I don't like it."
            if b[i] == "or", i > 0, starts(i), next == "rather", pause(i + 1) == ",", b[max(0, i - 6)..<i].contains(where: { $0 == "not" || $0.hasSuffix("n't") }), who.contains(String(at(i + 2).prefix { $0 != "'" })) || at(i + 2) == "not" { hold(i - 1, i + 2) }
        }
        return out
    }
}

extension Swaps.Text {
    private static let great = ["hundred", "thousand", "million", "billion"], doing: Set<String> = ["buy", "order", "get", "bring", "grab", "add", "pack", "send", "take", "pick", "book", "print", "need", "want", "clean", "fix", "wash"]
    private func figure(_ s: String) -> Bool { number(s) || s.first?.isNumber == true }
    private func told(_ k: Int, _ m: String) -> Word { var x = w[k]; x.text = bared(x.text) + m; return x }
    private func begins(_ k: Int) -> Word { var x = w[k]; x.text = Polish.capitalised(x.text); return x }
    private func pastAll(_ i: Int) -> Int {
        var e = i
        while e < n {
            if Self.great.contains(b[e]) { break }
            if Swaps.sounds.contains(b[e]) || ["no", "sorry", "wait", "actually", "oh", "well"].contains(b[e]), mark(e) == "," { e += 1; continue }
            if b[e] == "i", ["mean", "meant"].contains(at(e + 1)) { e += 2; continue }
            if ["scratch", "strike"].contains(b[e]), at(e + 1) == "that", mark(e + 1) == "," { e += 2; continue }
            break
        }
        return e
    }

    func firmer(_ i: Int) -> [Word]? {
        guard i > 1, i + 1 < n else { return nil }
        if mark(i - 1) == "," { return thousand(i) }
        guard ends(i - 1) else { return nil }
        let e = pastAll(i)
        guard e > i, e < n, !ends(e - 1) else { return nil }
        return theirs(i, e) ?? dayAfter(i, e) ?? justThat(i, e) ?? noMore(i, e)
    }
    /// "six thousand, well, six and a half", "ten thousand, well, ten and a bit"
    private func thousand(_ i: Int) -> [Word]? {
        let e = pastAll(i), g = b[i - 1]
        guard e > i, Self.great.contains(g), figure(b[i - 2]), figure(at(e)), mark(e) == nil, at(e + 1) == "and", at(e + 2) == "a", ["half", "quarter", "bit"].contains(at(e + 3)), !Self.great.contains(at(e + 4)) else { return nil }
        let z = e + 3
        if b[z] == "bit" { return b[e] == b[i - 2] ? Array(w[..<(i - 1)]) + [told(i - 1, "")] + w[(e + 1)...] : nil }
        guard mark(z) != nil || !content(at(z + 1)) else { return nil }
        var x = w[z]; x.text = g + (w[z].text.last.map { ",.?!;".contains($0) ? String($0) : "" } ?? "")
        var out = Array(w[..<(i - 2)]); out += w[e..<z]; out += [told(z, ""), x]; out += w[(z + 1)...]
        return out
    }
    /// "Sam has the spare key. Sorry, I mean Sam's mum."
    private func theirs(_ i: Int, _ e: Int) -> [Word]? {
        guard b[i..<e].contains("mean") || b[i..<e].contains("sorry"), b[e].hasSuffix("'s"), w[e].text.first?.isUppercase == true, let r = (e..<n).first(where: { mark($0) != nil }), ends(r), r > e, r - e < 4 else { return nil }
        let name = String(b[e].dropLast(2)), s = since(i - 1)
        guard name.count > 1, let k = (s..<i).first(where: { b[$0] == name && w[$0].text.first?.isUppercase == true }), !(s..<i).contains(where: { $0 != k && b[$0] == name }) else { return nil }
        let m = w[k].text.last.map { ",.?!;".contains($0) ? String($0) : "" } ?? ""
        var out = Array(w[..<k]); out += w[e..<r]; out.append(told(r, m)); out += w[(k + 1)..<i]; out += w[(r + 1)...]
        return out
    }
    /// "The new hire starts Monday. Sorry, I mean the Monday after."
    private func dayAfter(_ i: Int, _ e: Int) -> [Word]? {
        guard b[e] == "the", at(e + 1) == b[i - 1], Polish.isMonthOrDay(b[i - 1]), ["after", "before"].contains(at(e + 2)), mark(e + 1) == nil else { return nil }
        return Array(w[..<(i - 1)]) + [small(w[e])] + w[(e + 1)...]
    }
    /// "Buy a drill and a saw. Scratch that, just the saw."
    private func justThat(_ i: Int, _ e: Int) -> [Word]? {
        let s = since(i - 1)
        guard ["just", "only"].contains(b[e]), mark(e) == nil, Swaps.dets.contains(at(e + 1)) || figure(at(e + 1)), let r = (e..<n).first(where: { mark($0) != nil }), ends(r), r - e < 6 else { return nil }
        var v = s; while v < i, Self.he.contains(b[v]) || ["please", "can", "could", "to", "also"].contains(b[v]) { v += 1 }
        guard v < i, Self.doing.contains(b[v]), open(v..<(v + 1)), b[v..<i].contains("and"), b[r] == b[i - 1] || !b[(v + 1)..<i].contains(where: Self.he.contains) else { return nil }
        let z = b[v] == "pick" && at(v + 1) == "up" ? v + 1 : v
        return Array(w[...z]) + [small(w[e])] + w[(e + 1)...]
    }
    /// "We need milk and eggs. Actually, no eggs, we have plenty."
    private func noMore(_ i: Int, _ e: Int) -> [Word]? {
        // "No, no glue": the first one only turns it back.
        let o = e, s = since(i - 1)
        guard b[o] == "no", mark(o) == nil else { return nil }
        // "Buy eggs. Actually, no eggs, we have plenty.", "That's fine. No, no sugar for me."
        let plainNo = Array(w[..<i]) + [begins(o)] + w[(o + 1)...]
        guard at(o + 1) == b[i - 1], content(b[i - 1]) else { return b[i] == "no" && o == i + 1 && content(at(o + 1)) ? plainNo : nil }
        var p = i - 1; if p > s, Swaps.dets.contains(b[p - 1]) { p -= 1 }
        if p == s + 1, Self.doing.contains(b[s]) { return Array(w[..<s]) + [begins(o)] + w[(o + 1)...] }
        guard p > 2 else { return nil }
        guard b[p - 1] == "and" || b[p - 1] == "or", content(b[p - 2]), mark(p - 1) == nil, p - 2 >= since(i - 1) else { return nil }
        var out = Array(w[..<(p - 2)]); out += [told(p - 2, String(w[i - 1].text.last!)), begins(o)]; out += w[(o + 1)...]
        return out
    }
    private static let he: Set<String> = ["i", "we", "you", "he", "she", "they", "it"]
}
