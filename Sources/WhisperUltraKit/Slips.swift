import Foundation

/// Plain slips of the tongue: a small word said twice around a pause, a sentence broken off at its "the" or "to", and a word put right
/// that was put right before. English only; what may have been meant stays.
enum Slips {
    typealias Word = LiveTranscript.Word
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let persons = set("i you he she we they it")
    private static let cue = set("no nope wait sorry actually oh um uh er")
    private static let places = set("for of with at from about to into in on by under over near behind between through against without")
    private static let asking = set("what who whom where which how whatever whoever that why one ones thing things something anything nothing everything someone anyone")

    // MARK: Said twice

    /// "still on for, for lunch", "a, an appointment", "It's a, it's an amazing place", "the best, the best meal I've had", "Tell him, tell him that I said hi",
    /// "Did you see the, did you get my message?", "We'll need to we'll have to cancel"
    static func stutters(_ words: [Word]) -> [Word] {
        guard words.count > 3 else { return words }
        var w = words, i = 0, t = Swaps.Text(w)
        while i + 2 < w.count {
            guard let n = said(t, i), n > 0, i + n < w.count, !w[i..<(i + n)].contains(where: \.kept) else { i += 1; continue }
            var next = w[i + n]
            if i == 0 || t.ends(i - 1) || w[i].text.first?.isUppercase == true && t.b[i] != "i" { next.text = Polish.capitalised(next.text) } else if t.b[i] != "i" { next = t.small(next) }
            w[i + n] = next; w.removeSubrange(i..<(i + n)); t = Swaps.Text(w); i = max(0, i - 1)
        }
        return w
    }
    /// How many words from `i` on are said anew by what follows them.
    private static func said(_ t: Swaps.Text, _ i: Int) -> Int? {
        let b = t.b, first = i == 0 || t.ends(i - 1), s = t.since(i)
        if t.mark(i) == ",", t.mark(i + 1) == nil {
            // "a, an appointment"
            if ["a", "an"].contains(b[i]), ["a", "an"].contains(b[i + 1]) { return 1 }
            // "on, on my cell", "a book about, about birds". It ends its part in "what it is for, for now", "someone to talk to, to be honest", "come on, on the double"
            // and wherever `hangs` says so.
            if places.contains(b[i]), b[i + 1] == b[i], i > s, t.mark(i - 1) == nil, i + 2 < t.n, !b[s..<i].contains(where: asking.contains),
               !set("least last once sure now example instance all most times first ten that what fact one").contains(b[i + 2]), !(b[i] == "to" && ["be", "tell"].contains(b[i + 2])),
               !["is", "was", "are", "were", "be"].contains(b[i - 1]), !hangs(t, s, i), !persons.contains(b[i - 1]) || ["you", "it"].contains(b[i - 1]) {
                let verb = Kinds.isDoing(b[i - 1]) || Tidy.pasts.contains(b[i - 1]) || b[i - 1].hasSuffix("ing") || b[i - 1].hasSuffix("ed")
                if !verb || Swaps.dets.contains(b[i + 2]) && !["in", "on", "over", "by", "through"].contains(b[i]) && b[i - 1] != "come" { return 1 }
                if ["for", "of", "from", "with", "at", "into"].contains(b[i]), !(i > s + 1 && b[i - 2] == "to") { return 1 }
            }
        }
        // "It's a, it's an amazing place", "I have a, I have an idea"
        for n in 2...4 where i + 2 * n < t.n && t.mark(i + n - 1) == "," && ["a", "an"].contains(b[i + n - 1]) && ["a", "an"].contains(b[i + 2 * n - 1]) {
            if b[i..<(i + n - 1)].elementsEqual(b[(i + n)..<(i + 2 * n - 1)]), t.open(i..<(i + n - 1)), t.open((i + n)..<(i + 2 * n)) { return n }
        }
        // "Did she, did she really say that?", "Did you eat, did you eat already?"
        if first, Tidy.helpers.contains(b[i]), persons.contains(b[i + 1]), let c = (i + 1..<min(t.n - 2, i + 6)).first(where: { t.mark($0) != nil }), t.mark(c) == ",", case let k = c + 1 - i, i + 2 * k < t.n, b[i...c].elementsEqual(b[(c + 1)..<(c + 1 + k)]), t.open((c + 1)..<(c + 1 + k)) { return k }
        // "I will, I'll let you know."
        if first, t.mark(i + 1) == ",", persons.contains(b[i]), let short = ["will": "'ll", "would": "'d", "have": "'ve", "are": "'re"][b[i + 1]], b[i + 2] == b[i] + short, t.mark(i + 2) == nil, i + 3 < t.n { return 2 }
        // "He's a good, a really good cook."
        if ["a", "an", "the"].contains(b[i]), t.mark(i) == nil, t.mark(i + 1) == ",", i + 5 < t.n, ["a", "an", "the"].contains(b[i + 2]), ["really", "very", "pretty", "truly"].contains(b[i + 3]), b[i + 4] == b[i + 1], t.open((i + 2)..<(i + 5)) { return 2 }
        // "It was the best, the best meal I've ever had."
        if Swaps.dets.contains(b[i]), i > s, t.mark(i - 1) == nil, t.mark(i) == nil, t.mark(i + 1) == ",", i + 4 < t.n, b[i + 2] == b[i], b[i + 3] == b[i + 1], t.open((i + 2)..<(i + 4)),
           b[i + 1].hasSuffix("est") && b[i + 1].count > 4 || ["best", "worst", "only", "first", "last", "same", "whole", "next"].contains(b[i + 1]), Kinds.isThing(b[i + 4]), !Polish.isFunctionWord(b[i + 4]) { return 2 }
        // "Tell him, tell him that I said hi."
        if first, i + 5 < t.n, t.mark(i) == nil, t.mark(i + 1) == ",", b[i + 2] == b[i], b[i + 3] == b[i + 1], set("him her them me us").contains(b[i + 1]), set("tell ask show remind let give send").contains(b[i]), t.open((i + 2)..<(i + 5)), set("that to what if when where about how why know the a my your our").contains(b[i + 4]) { return 2 }
        // "Did you see the, did you get my message?", "I need the, I think we need the red one"
        if first, let c = (i + 2..<max(i + 2, min(t.n - 3, i + 9))).first(where: { t.mark($0) != nil }), t.mark(c) == ",", c + 3 < t.n, t.open((c + 1)..<(c + 3)) {
            let head = { (k: Int) -> Bool in persons.contains(String(b[k].prefix { $0 != "'" })) || Tidy.helpers.contains(b[k]) && persons.contains(b[k + 1]) }
            let aside = set("know mean don't guess think").contains(b[c + 2])
            if ["the", "a", "an", "my", "your", "our", "his", "their"].contains(b[c]), head(i), head(c + 1), b[c + 1] == b[i] || Tidy.helpers.contains(b[i]) && Tidy.helpers.contains(b[c + 1]), !aside { return c + 1 - i }
        }
        // "We'll need to we'll have to cancel": nothing begins with "to we'll".
        // "I'm going to, I'm just slow" says both: behind a pause a "to" has to come again.
        if first || t.mark(i - 1) == ",", let c = b[i].firstIndex(of: "'"), persons.contains(String(b[i][..<c])), let z = (i + 1..<max(i + 1, min(t.n - 3, i + 5))).first(where: { b[$0] == "to" && b[$0 + 1].hasPrefix(b[i][...c]) }), t.open(i..<z), t.mark(z) == nil || t.mark(z) == "," && b[(z + 2)..<min(t.n, z + 6)].contains("to") { return z + 1 - i }
        // "I think that, I think we should wait.", "So, so what happened next?"
        if first, let c = (i + 1..<max(i + 1, min(t.n - 2, i + 5))).first(where: { t.mark($0) != nil }), t.mark(c) == ",", c - i >= 2, persons.contains(b[i]), ["that", "the", "a", "if", "like"].contains(b[c]), c + 1 + c - i < t.n, b[i..<c].elementsEqual(b[(c + 1)..<(c + 1 + c - i)]), t.open((c + 1)..<(c + 1 + c - i)) { return c + 1 - i }
        if first, b[i] == "so", t.mark(i) == ",", b[i + 1] == "so", t.mark(i + 1) == nil, ["what", "how", "why", "when", "where", "who", "i", "we", "you", "they", "can", "could", "the"].contains(b[i + 2]) { return 1 }
        // "We have to, we really have to go now." "I want to, I really do." ends there.
        if first, persons.contains(b[i]), let z = (i + 1..<max(i + 1, min(t.n - 4, i + 4))).first(where: { t.mark($0) != nil }), t.mark(z) == ",", b[z] == "to", b[z + 1] == b[i], let v = (z + 2..<min(t.n - 2, z + 5)).first(where: { b[$0] == b[z - 1] }), b[v + 1] == "to", t.open((z + 1)..<(v + 2)) { return z + 1 - i }
        return nil
    }

    /// The small word at `i` ends its part and the next one starts a new one: "The man I came with, with the hat, is Joe", "Turn the lights on, on your way out".
    private static func hangs(_ t: Swaps.Text, _ s: Int, _ i: Int) -> Bool {
        let b = t.b
        if ["way", "own"].contains(t.at(i + 3)) { return true }
        if ["on", "in", "over", "by", "through"].contains(b[i]), i > s + 1, Swaps.dets.contains(b[i - 2]) { return true }
        return (s + 2..<max(s + 2, i)).contains { k in
            persons.contains(String(b[k].prefix { $0 != "'" })) && !Polish.isFunctionWord(b[k - 1]) && Swaps.dets.contains(b[k - 2]) && t.mark(k - 1) == nil
        }
    }

    // MARK: Put right, and put right again

    static func putRight(_ words: [Word]) -> [Word] {
        guard words.count > 4, words.contains(where: { cue.contains(Polish.bare($0.text)) || Polish.bare($0.text) == "mean" }) else { return words }
        var w = words, i = 2, t = Swaps.Text(w)
        while i < w.count - 1 {
            if t.mark(i - 1) != nil, !t.ends(i - 1), let e = behind(t, i), let x = firstAgain(t, i, e) ?? otherSide(t, i, e) ?? amount(t, i, e) ?? orNot(t, i, e) ?? letter(t, i, e) ?? itIs(t, i, e) { w = x; t = Swaps.Text(w); i = 2; continue }
            i += 1
        }
        return w
    }
    /// Where the new words begin behind "no", "wait, no", "actually" or "I mean" at `i`.
    private static func behind(_ t: Swaps.Text, _ i: Int) -> Int? {
        var e = i, yes = false
        while e < t.n - 1 {
            if t.b[e] == "i", ["mean", "meant"].contains(t.at(e + 1)) { e += 2; yes = true } else if cue.contains(t.b[e]) { yes = yes || !["um", "uh", "er", "oh"].contains(t.b[e]); e += 1 } else { break }
            if t.ends(e - 1) { return nil }
        }
        return yes && e < t.n ? e : nil
    }
    /// "green, no, blue, no, green", "Friday, no Saturday, no actually Friday is right": back to what was said first.
    private static func firstAgain(_ t: Swaps.Text, _ i: Int, _ e: Int) -> [Word]? {
        guard let f = (e + 1..<max(e + 1, min(t.n - 1, e + 5))).first(where: { t.mark($0 - 1) != nil }), !t.ends(f - 1), let g = behind(t, f) else { return nil }
        for k in (1...3).reversed() where i - k > 0 && g + k <= t.n && t.b[g..<(g + k)].elementsEqual(t.b[(i - k)..<i]) && t.open((i - k)..<(i - 1)) {
            guard !t.b[(i - k)..<i].allSatisfy(Polish.isFunctionWord) else { continue }
            var z = g + k - 1
            if t.mark(z) == nil, ["is", "was"].contains(t.at(z + 1)), ["right", "correct", "fine", "better", "best", "good"].contains(t.at(z + 2)), t.mark(z + 2) != nil || z + 2 == t.n - 1 { z += 2 }
            guard t.mark(z) != nil || z == t.n - 1 else { continue }
            var last = t.plain(t.w[i - 1]); last.text += t.w[z].text.last.map { ".?!".contains($0) ? String($0) : "" } ?? ""
            return Array(t.w[..<(i - 1)]) + [last] + t.w[(z + 1)...]
        }
        return nil
    }
    /// "Turn left at the bank, no, right at the bank."
    private static func otherSide(_ t: Swaps.Text, _ i: Int, _ e: Int) -> [Word]? {
        let other = ["left": "right", "right": "left"], s = t.since(i - 1)
        guard let old = other[t.b[e]], let o = (s..<i).last(where: { t.b[$0] == old }), o > s, i - o > 1, t.open(o..<(i - 1)), e + i - o <= t.n, t.b[(o + 1)..<i].elementsEqual(t.b[(e + 1)..<(e + i - o)]) else { return nil }
        return Array(t.w[..<o]) + [t.small(t.w[e])] + t.w[(e + 1)...]
    }
    /// "We had like ten, no, like twenty people."
    private static func amount(_ t: Swaps.Text, _ i: Int, _ e: Int) -> [Word]? {
        guard set("like about around maybe almost nearly roughly over under only").contains(t.b[e]), t.number(t.at(e + 1)), let o = (max(1, i - 4)..<(i - 1)).last(where: { t.b[$0] == t.b[e] }), t.b[(o + 1)..<i].allSatisfy(t.number), t.open(o..<(i - 1)), !t.ends(o - 1) else { return nil }
        return Array(t.w[..<o]) + [t.small(t.w[e])] + t.w[(e + 1)...]
    }
    /// "I think we should, no, we shouldn't launch yet."
    private static func orNot(_ t: Swaps.Text, _ i: Int, _ e: Int) -> [Word]? {
        guard Tidy.helpers.contains(t.b[i - 1]), persons.contains(t.b[i - 2]), t.mark(i - 2) == nil, t.b[e] == t.b[i - 2], t.mark(e) == nil, [t.b[i - 1] + "n't", t.b[i - 1] == "can" ? "can't" : t.b[i - 1] == "will" ? "won't" : ""].contains(t.at(e + 1)), t.mark(e + 1) == nil, e + 2 < t.n, !["yes", "no", "yeah", "if", "what", "as", "than", "how", "where", "so"].contains(t.at(i - 3)) else { return nil }
        var x = t.w[e]; if i == 2 || t.ends(i - 3) { x.text = Polish.capitalised(x.text) } else { x = t.small(x) }
        return Array(t.w[..<(i - 2)]) + [x] + t.w[(e + 1)...]
    }
    /// "The answer is Paris, no, it's Rome.", "My favourite was blue, no wait, it's green.": one "is" is enough. "The shop is closed, wait, it's raining." says two things.
    private static func itIs(_ t: Swaps.Text, _ i: Int, _ e: Int) -> [Word]? {
        let one = t.b[e] == "it's", many = t.b[e] == "they're", no = t.b[i..<e].contains("no")
        guard one || many || ["he's", "she's"].contains(t.b[e]), t.mark(e) == nil, e + 1 < t.n, !set("not only just too so fine okay ok true all").contains(t.b[e + 1]) else { return nil }
        let s = t.since(i - 1)
        guard let v = (max(s + 1, i - 5)..<max(s + 1, i - 1)).last(where: { (many ? ["are", "were"] : ["is", "was"]).contains(t.b[$0]) }), t.open(v..<(i - 1)), v - s <= 6, !set("it that this there what he she they you we these those").contains(t.b[v - 1]), t.b[v + 1] != "not",
              let z = (e + 1..<min(t.n, e + 6)).first(where: { t.mark($0) != nil || $0 == t.n - 1 }) else { return nil }
        let old = t.w[v + 1], new = t.w[e + 1], big = { (x: Word) in x.text.first?.isUppercase == true }, det = Swaps.dets.contains
        let alike = big(old) && big(new) || t.number(t.b[v + 1]) && t.number(t.b[e + 1]) || Kinds.colours.contains(t.b[v + 1]) && Kinds.colours.contains(t.b[e + 1]) || det(t.b[v + 1]) && det(t.b[e + 1]) || no && places.contains(t.b[v + 1]) && t.b[v + 1] == t.b[e + 1]
        guard no || !t.b[e...z].contains("now") || big(new), alike || (one || many) && !places.contains(t.b[v + 1]) && Swaps.dets.contains(t.b[s]) && no && z - e <= 3 && i - v <= 4 else { return nil }
        return Array(t.w[...v]) + t.w[(e + 1)...]
    }
    /// "Let's go with A, no, C."
    private static func letter(_ t: Swaps.Text, _ i: Int, _ e: Int) -> [Word]? {
        func one(_ k: Int) -> Bool { t.b[k].count == 1 && t.w[k].text.first?.isUppercase == true && t.w[k].text.first?.isLetter == true && t.b[k] != "i" }
        // "I got an A, no, a B in maths."
        if one(i - 1), e + 1 < t.n, one(e + 1), ["a", "an"].contains(t.b[i - 2]), ["a", "an"].contains(t.b[e]), i > 2, t.mark(i - 2) == nil, t.mark(e) == nil, t.b[i - 1] != t.b[e + 1] { return Array(t.w[..<(i - 2)]) + [t.small(t.w[e])] + t.w[(e + 1)...] }
        guard one(i - 1), one(e), t.b[i - 1] != t.b[e], t.mark(e) != nil, t.mark(i - 2) == nil, !one(i - 2), !["and", "or", "not"].contains(t.b[i - 2]) else { return nil }
        return Array(t.w[..<(i - 1)]) + t.w[e...]
    }
}
