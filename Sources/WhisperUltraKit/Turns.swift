import Foundation

/// Second thoughts that reach further back: "Write welcome home on the cake. Actually, make it welcome back.", "on the ninth of April, sorry, May, the ninth of May",
/// "Invite Kim and Paul. No, not Paul. Kim and Steve.", "start the workers, no, run the tests first, then start the workers". English only.
extension Swaps.Text {
    typealias Word = Swaps.Word
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let subjects = set("i you he she we they it")
    private static let long: [[String]] = ["out in front of", "in front of", "next to", "on top of", "across from", "close to", "far from", "outside of", "inside of", "out of", "to the left of", "to the right of"].map { $0.split(separator: " ").map(String.init) }
    private static let short = set("behind inside outside under above below beside between opposite near by at in on over")
    private static let styles: [Set<String>] = Swaps.kinds + [set("bold italic underlined plain regular"), set("public private"), set("optional required mandatory"), set("vertical horizontal"), set("uppercase lowercase"), set("daily weekly monthly yearly")]

    func turned(_ i: Int) -> [Word]? { again(i) ?? makeIt(i) ?? notThem(i) ?? signs(i) ?? listAsked(i) ?? numbered(i) ?? bit(i) ?? phrase(i) }
    func turnedInside(_ i: Int) -> [Word]? {
        if let x = ordinal(i) ?? renamed(i) ?? closer(i) ?? counted(i) { return x }
        if let x = quoted(i) ?? whole(i) ?? whereTo(i) ?? made(i) { return x }
        if let x = haveIt(i) ?? order(i) { return x }
        return nil
    }

    private func start(_ i: Int) -> Int { (0..<i).last { ends($0) }.map { $0 + 1 } ?? 0 }
    /// Behind "um", "no", "sorry" and the like, where every word before the last pause is one of them.
    private func behind(_ i: Int) -> Int { var e = i; while e < n, Self.thinking.contains(b[e]) || b[e] == "i" && at(e + 1) == "mean" { e += b[e] == "i" ? 2 : 1 }; return e }
    private func same(_ x: Range<Int>, _ y: Range<Int>) -> Bool { x.lowerBound >= 0 && y.upperBound <= n && x.count == y.count && b[x].elementsEqual(b[y]) }

    /// "so can, can you do it?", "When is, is the next bus?", "too many, too many onions"
    private func again(_ i: Int) -> [Word]? {
        guard i > 1, mark(i - 1) == ",", i + 2 < n else { return nil }
        if b[i] == b[i - 1], Tidy.helpers.contains(b[i]), mark(i) == nil, mark(i - 2) == "," && Self.subjects.contains(b[i + 1]) || mark(i - 2) == nil && (["so", "but", "and", "because", "then"].contains(b[i - 2]) && Self.subjects.contains(b[i + 1]) || ["when", "where", "how", "why"].contains(b[i - 2]) && (i == 2 || ends(i - 3))) {
            return Array(w[..<(i - 1)]) + w[i...]
        }
        if ["too", "so", "how", "very"].contains(b[i]), ["many", "much", "few", "little"].contains(b[i + 1]), same((i - 2)..<i, i..<(i + 2)), mark(i - 2) == nil, mark(i + 1) == nil, content(b[i + 2]) { return Array(w[..<(i - 2)]) + [w[i - 2]] + w[(i + 1)...] }
        return nil
    }
    /// "Please make the button blue. No, actually, make it green, blue looks like a link.", "Use the title fix typo in header. Actually, make it fix typo in footer."
    private func makeIt(_ i: Int) -> [Word]? {
        guard i > 2, ends(i - 1), w[i - 1].text.last != "?" else { return nil }
        let c = behind(i)
        guard at(c) == "make", ["it", "that"].contains(at(c + 1)), mark(c) == nil, mark(c + 1) == nil, c + 2 < n, c == i || mark(c - 1) == "," || b[c - 1] == "actually" else { return nil }
        let e = c + 2, r = (e..<n).first { mark($0) != nil } ?? n - 1, s = start(i - 1), k = r - e + 1
        guard k < 8, w[r].text.last != "?" else { return nil }
        var p = -1
        if k == 1 {
            guard let kind = Self.styles.first(where: { $0.contains(b[e]) }) else { return nil }
            let was = (s..<i).filter { kind.contains(b[$0]) }
            guard was.count == 1, b[was[0]] != b[e], !b[s..<i].contains(where: { $0 == "not" || $0.hasSuffix("n't") }) else { return nil }
            p = was[0]
        } else {
            guard content(b[e]), let q = (s + 1..<max(s + 1, i - k + 1)).last(where: { b[$0] == b[e] && open($0..<($0 + k - 1)) && !same($0..<($0 + k), e..<(e + k)) }), zip(q..<(q + k), e...r).filter({ b[$0] != b[$1] }).count <= 2 else { return nil }
            p = q
        }
        guard ends(r) || mark(r) == ",", c > i || k > 1 || ends(r) else { return nil }
        var a = Array(w[..<i])
        for j in 0..<k { let tail = a[p + j].text.last.map { ",.?!;:…".contains($0) } == true ? String(a[p + j].text.last!) : ""; var x = w[e + j]; x.text = bared(x.text) + tail; x.start = a[p + j].start; x.end = a[p + j].end; a[p + j] = j == 0 && a[p].text.first?.isUppercase != true ? small(x) : x }
        // A reason follows: "…, blue looks like a link"
        if mark(r) == "," { a[i - 1].text = bared(a[i - 1].text) + "," }
        return a + w[(r + 1)...]
    }
    /// "Invite Kim and Paul. No, not Paul. Kim and Steve.", "We need red and white wine. Oh wait, not white, just red."
    private func notThem(_ i: Int) -> [Word]? {
        guard i > 3, ends(i - 1), w[i - 1].text.last == "." else { return nil }
        let c = behind(i)
        guard c > i, at(c) == "not", mark(c) == nil, let r = (c + 1..<n).first(where: { mark($0) != nil }), r - c <= 2 else { return nil }
        let k = r - c, s = start(i - 1)
        guard let x = (s + 2..<max(s + 2, i - k + 1)).last(where: { same($0..<($0 + k), (c + 1)..<(r + 1)) }), b[x - 1] == "and", content(b[x - 2]), i - x - k <= 1 else { return nil }
        // Behind it one short reason: "he's in Madrid"
        var z = r
        if mark(r) == ",", ["just", "only"].contains(at(r + 1)), at(r + 2) == b[x - 2], ends(r + 2) {
            var a = Array(w[..<(x - 1)]) + w[(x + k)..<i]
            a[a.count - 1].text = bared(a[a.count - 1].text) + "."
            return a + w[(r + 3)...]
        }
        if mark(r) == ",", Self.subjects.contains(String(at(r + 1).prefix { $0 != "'" })), let q = (r + 1..<n).first(where: { mark($0) != nil }), ends(q), q - r < 7 { z = q }
        guard ends(z), z + 3 < n, b[z + 1] == b[x - 2], b[z + 2] == "and", let q = (z + 3..<n).first(where: { mark($0) != nil }), ends(q), q - z <= 5, x + k == i else { return nil }
        return Array(w[..<x]) + w[(z + 3)...]
    }

    // MARK: Lists

    /// "Tasks for Omar. Dash, call the printer. Dash, check the proofs.": every one of them opens a line.
    private func signs(_ i: Int) -> [Word]? {
        func sign(_ k: Int) -> Int { ["dash", "hyphen", "bullet"].contains(at(k)) && mark(k) == "," && (k == 0 || ends(k - 1)) ? 1 : at(k) == "bullet" && at(k + 1) == "point" && mark(k + 1) == "," && (k == 0 || ends(k - 1)) ? 2 : 0 }
        guard sign(i) > 0 else { return nil }
        let all = (0..<n).filter { sign($0) > 0 }
        guard all.count > 1, all[0] == i, all.allSatisfy({ $0 + 2 < n }) else { return nil }
        var out: [Word] = [], k = 0
        while k < n {
            let l = sign(k)
            if l > 0 { for t in ["New", "line,", "dash,"] { var x: Word = w[k]; x.text = t; out.append(x) }; k += l } else { out.append(w[k]); k += 1 }
        }
        return out
    }
    /// "Please make a list. Tent, sleeping bags, the small stove, and matches."
    private func listAsked(_ i: Int) -> [Word]? {
        guard i > 1, i + 3 < n, ends(i - 1), w[i - 1].text.last == ".", b[i - 1] == "list", let s = Optional(start(i - 1)), i - s <= 6, b[s..<i].contains(where: { ["make", "start", "create", "write"].contains($0) }), !b[s..<i].contains(where: { ["i", "we", "don't", "not", "you", "they"].contains($0) }) else { return nil }
        let z = (i..<n).first { ends($0) } ?? n - 1, cuts = (i..<z).filter { mark($0) == "," }
        guard cuts.count > 1, !(i..<z).contains(where: { mark($0) != nil && mark($0) != "," }), w[z].text.last != "?" else { return nil }
        var a = i
        for q in cuts + [z] { guard q - a < 6, !b[a...q].contains(where: { Self.subjects.contains($0) || Tidy.helpers.contains($0) || $0.contains("'") }) else { return nil }; a = q + 1 }
        var out = w; out[i - 1].text = bared(out[i - 1].text) + ":"
        return out
    }
    /// "Number three, sorry, number three is the broken export.", "Second, um, second is the invoice."
    private func numbered(_ i: Int) -> [Word]? {
        func sign(_ k: Int) -> Int { at(k) == "number" && number(at(k + 1)) ? 2 : ["first", "second", "third", "fourth", "fifth", "sixth"].contains(at(k)) ? 1 : 0 }
        let l = sign(i)
        guard l > 0, i == 0 || ends(i - 1), mark(i + l - 1) == "," else { return nil }
        let c = behind(i + l)
        guard c > i + l, same(i..<(i + l), c..<(c + l)), mark(c - 1) == ",", c + l + 1 < n, i > 0, (0..<i).contains(where: { sign($0) == l && ($0 == 0 || ends($0 - 1)) }) else { return nil }
        let e = at(c + l) == "is" && mark(c + l - 1) == nil ? c + l + 1 : c + l
        var out = Array(w[..<(i + l)]); out += w[e...]
        if e < n { out[i + l] = Word(text: Polish.capitalised(w[e].text), start: w[e].start, end: w[e].end, confidence: w[e].confidence) }
        return out
    }
    /// The piece between two pauses that ends at `z`.
    private func pieces(_ i: Int) -> [Range<Int>] {
        let s = start(i), from = (s..<i).last { mark($0) == ":" }.map { $0 + 1 } ?? s
        var out: [Range<Int>] = [], a = from
        for q in from..<i where mark(q) == "," { out.append(a..<(q + 1)); a = q + 1 }
        return out
    }
    private func core(_ r: Range<Int>) -> [String] { b[r].drop { ["and", "the", "a", "an", "some", "then"].contains($0) }.map { $0 } }
    /// "…, bread, and make that two breads", "…, celery, oh, and make it three onions"
    private func made(_ i: Int) -> [Word]? {
        var c = i; while c < n, ["and", "oh", "um", "uh", "actually", "no", "wait"].contains(b[c]) { c += 1 }
        guard at(c) == "make", ["it", "that"].contains(at(c + 1)), c + 3 < n, mark(i - 1) == ",", let r = (c..<n).first(where: { mark($0) != nil }), ends(r), r - c < 9, figureLike(c + 2) || ["a", "some"].contains(b[c + 2]) else { return nil }
        let all = pieces(i), noun = b[r]
        guard all.count > 1, content(noun), let x = all.last(where: { ($0.count <= 4) && Repair.stem(b[$0.upperBound - 1]) == Repair.stem(noun) }) else { return nil }
        var new = Array(w[(c + 2)...r]); new[new.count - 1] = plain(new[new.count - 1]); new[new.count - 1].text += ","
        if w[x.lowerBound].text.first?.isUppercase == true { new[0].text = Polish.capitalised(new[0].text) }
        let lead = b[x.lowerBound] == "and" ? 1 : 0
        var a = Array(w[..<(x.lowerBound + lead)]) + new + w[x.upperBound..<i]
        a[a.count - 1].text = bared(a[a.count - 1].text) + String(w[r].text.last!)
        return a + w[(r + 1)...]
    }
    /// "coffee, tea, sugar, wait, we have sugar, and honey"
    private func haveIt(_ i: Int) -> [Word]? {
        guard mark(i - 1) == "," else { return nil }
        let c = behind(i)
        guard c > i, ["we", "i", "we've", "i've"].contains(at(c)), let r = (c..<n).first(where: { mark($0) != nil }), r - c <= 5, mark(c - 1) != nil else { return nil }
        var v = c + 1; while v < r, ["already", "still", "have", "got", "some", "enough", "the", "do"].contains(b[v]) { v += 1 }
        let all = pieces(i)
        guard v > c + 1, all.count > 2, let x = all.last, !core(x).isEmpty, core(x) == Array(b[v...r]) else { return nil }
        var a = Array(w[..<x.lowerBound])
        if ends(r) { a[a.count - 1].text = bared(a[a.count - 1].text) + String(w[r].text.last!) }
        return a + w[(r + 1)...]
    }
    /// "…, run the migration, start the workers, no, run the smoke tests first, then start the workers."
    private func order(_ i: Int) -> [Word]? {
        guard mark(i - 1) == "," else { return nil }
        let c = behind(i)
        guard c > i, mark(c - 1) != nil, let f = (c..<n).first(where: { mark($0) != nil }), mark(f) == ",", b[f] == "first", f - c > 1, f - c < 9 else { return nil }
        var t = f + 1; if at(t) == "and" { t += 1 }
        guard at(t) == "then", let r = (t..<n).first(where: { mark($0) != nil }), r > t else { return nil }
        let all = pieces(i), one = core(c..<f), two = core((t + 1)..<(r + 1))
        guard all.count > 1, all.contains(where: { core($0) == two }) else { return nil }
        var a = Array(w[..<all[0].lowerBound]); let up = w[all[0].lowerBound].text.first?.isUppercase == true
        for p in all where core(p) != one && core(p) != two { a += w[p].enumerated().filter { $0.offset > 0 || bare2($0.element) != "and" }.map(\.element) }
        var x = Array(w[c..<f]); x[x.count - 1].text = bared(x[x.count - 1].text) + ","; a += x
        a += w[(t + 1)...]
        if up { let k = all[0].lowerBound; a[k].text = Polish.capitalised(a[k].text) }
        return a
    }
    private func bare2(_ x: Word) -> String { Polish.bare(x.text) }

    // MARK: Said again as a whole

    /// "at gate four, no, five, gate five", "the ninth of April, sorry, May, the ninth of May"
    private func whole(_ i: Int) -> [Word]? {
        guard mark(i - 1) == "," else { return nil }
        let e = behind(i)
        guard e > i, e < n, mark(e) == ",", b[e] != b[i - 1], content(b[e]) || number(b[e]) || Polish.isMonthOrDay(b[e]) else { return nil }
        for m in (2...5).reversed() where i - m >= 0 && e + m < n {
            guard b[e + m] == b[e], same((i - m)..<(i - 1), (e + 1)..<(e + m)), open((i - m)..<(i - 1)), open((e + 1)..<(e + m)) else { continue }
            var x = w[e + 1]; if w[i - m].text.first?.isUppercase == true { x.text = Polish.capitalised(x.text) }
            return Array(w[..<(i - m)]) + [x] + w[(e + 2)...]
        }
        return nil
    }
    /// "behind the station, no, in front of the station", "next to the window, no, across from the window"
    private func whereTo(_ i: Int) -> [Word]? {
        guard mark(i - 1) == "," else { return nil }
        let e = behind(i)
        guard e > i, e + 2 < n else { return nil }
        func lead(_ k: Int) -> Int { Self.long.filter { has($0, k) }.map(\.count).max() ?? (Self.short.contains(at(k)) ? 1 : 0) }
        let l = lead(e), r = (e..<n).first { mark($0) != nil } ?? n - 1
        guard l > 0, e + l < r, Swaps.dets.contains(b[e + l]), open(e..<(e + l)) else { return nil }
        let k = r - e - l + 1, q = i - k
        guard k <= 4, q > 1, same(q..<i, (e + l)..<(r + 1)), open(q..<(i - 1)), let p = (max(1, q - 4)..<q).first(where: { $0 + lead($0) == q && lead($0) > 0 }), l > 1 || q - p > 1, !b[p..<q].elementsEqual(b[e..<(e + l)]) else { return nil }
        return put(p, i, i, e, r)
    }

    /// "And butter. No, scratch that last bit.": the same as "scratch that".
    private func bit(_ i: Int) -> [Word]? {
        guard ["scratch", "delete", "strike", "remove"].contains(b[i]), i > 1, mark(i - 1) != nil || ["no", "actually", "wait"].contains(b[i - 1]), at(i + 1) == "that", at(i + 2) == "last", ["bit", "one", "part", "sentence", "line", "item"].contains(at(i + 3)), open(i..<(i + 3)), ends(i + 3) || mark(i + 3) == "," else { return nil }
        // Which part, when two things were said? That is for the reader to see.
        let now = start(i), s = now > 0 ? start(now - 1) : 0
        if now > 0, ends(i + 3) { if b[s] == "and", now - s < 7 { return Array(w[..<s]) + w[(i + 4)...] }; if b[s..<now].contains("and") { return nil } }
        var a = w; a[i].text = w[i].text.first?.isUppercase == true ? "Scratch" : "scratch"; a[i + 1].text = "that" + w[i + 3].text.dropFirst(bared(w[i + 3].text).count)
        a.removeSubrange((i + 2)...(i + 3))
        return a
    }
    /// "… in one night. Scratch that. In two nights.", "… with the sofa at about four. No, with the table."
    private func phrase(_ i: Int) -> [Word]? {
        guard i > 3, ends(i - 1), w[i - 1].text.last != "?" else { return nil }
        var e = has(["scratch", "that"], i) ? i + 2 : behind(i)
        if e == i { return nil }
        while e < n, Self.thinking.contains(b[e]) { e += 1 }
        guard e + 1 < n, mark(e - 1) != nil, ["with", "in", "on", "at", "for", "from", "by", "to"].contains(b[e]), let r = (e..<n).first(where: { mark($0) != nil }), ends(r), w[r].text.last != "?", r - e < 4 else { return nil }
        let s = start(i - 1), all = (s + 1..<i).filter { b[$0] == b[e] }
        guard all.count == 1, let p = all.first, i - p < 8, open(p..<(i - 1)) else { return nil }
        let q = (p + 1..<i).first { Tidy.places.contains(b[$0]) } ?? i, k = q - p
        if q == i, number(b[e + 1]), k == r - e + 1, k > 2, number(b[p + 1]) || b[p + 1] == "a", Repair.stem(b[r]) == Repair.stem(b[i - 1]) { return put(p, i, i, e, r) }
        guard q < i, b[q] != "of", k == 3, r - e == 2, Swaps.dets.contains(b[p + 1]), Swaps.dets.contains(b[e + 1]), content(b[p + 2]), content(b[r]), b[p + 2] != b[r], !Tidy.places.contains(b[r]) else { return nil }
        return put(p, q, i, e, r)
    }
    /// "for the third, make that the fourth, at eight"
    private func ordinal(_ i: Int) -> [Word]? {
        guard mark(i - 1) == "," else { return nil }
        let c = behind(i), e = at(c) == "make" && ["that", "it"].contains(at(c + 1)) ? c + 2 : c
        guard e > c, e + 1 < n, open(i..<(e + 1)) || c > i, b[e] == "the", Swaps.ordinals.contains(b[e + 1]), Swaps.ordinals.contains(b[i - 1]), at(i - 2) == "the", mark(e + 1) != nil else { return nil }
        var a = put(i - 1, i, i, e + 1, e + 1)
        if mark(e + 1) == ",", Tidy.places.contains(at(e + 2)) || at(e + 2) == "of" { a[i - 1].text = bared(a[i - 1].text) }
        return a
    }
    /// "It was the last chapter, I mean the chapter before last."
    private func renamed(_ i: Int) -> [Word]? {
        guard mark(i - 1) == ",", i > 2 else { return nil }
        let e = behind(i)
        guard e > i, e + 2 < n, b[e] == "the", b[i - 3] == "the", mark(i - 3) == nil, mark(i - 2) == nil, content(b[i - 1]), b[e + 1] == b[i - 1], mark(e) == nil, mark(e + 1) == nil, Tidy.places.contains(b[e + 2]) || ["that", "after", "before", "next"].contains(b[e + 2]), let r = (e..<n).first(where: { mark($0) != nil }), r - e < 7 else { return nil }
        return put(i - 3, i, i, e, r)
    }
    /// "The best, sorry, second best thing", "a coat, no, winter coat"
    private func closer(_ i: Int) -> [Word]? {
        guard mark(i - 1) == ",", i > 1, Swaps.dets.contains(b[i - 2]), mark(i - 2) == nil, content(b[i - 1]) else { return nil }
        let e = behind(i)
        guard e > i, mark(e - 1) == ",", e + 1 < n, mark(e) == nil, b[e + 1] == b[i - 1], content(b[e]), !Kinds.isDoing(b[e]) || Swaps.ordinals.contains(b[e]), !Tidy.helpers.contains(b[e]) else { return nil }
        return Array(w[..<(i - 1)]) + [small(w[e])] + w[(e + 1)...]
    }
    /// "We'll need two vans, no, one very big van."
    private func counted(_ i: Int) -> [Word]? {
        guard mark(i - 1) == ",", i > 3, content(b[i - 1]), number(b[i - 2]) || ["a", "an"].contains(b[i - 2]), mark(i - 2) == nil, !number(b[i - 1]) else { return nil }
        let e = behind(i)
        guard e > i, mark(e - 1) == ",", e < n, number(b[e]), let r = (e..<n).first(where: { mark($0) != nil }), (2...3).contains(r - e), Repair.stem(b[r]) == Repair.stem(b[i - 1]), !["once", "twice", "times"].contains(b[i - 3]), !b[(e + 1)..<r].contains(where: { ["a", "an", "times"].contains($0) || Tidy.places.contains($0) || number($0) }) else { return nil }
        return put(i - 2, i, i, e, r)
    }
    /// Change "cheap" to "low cost", no, "good value" in the headline.
    private func quoted(_ i: Int) -> [Word]? {
        func sign(_ c: Character?) -> Bool { c.map { "\"“”".contains($0) } ?? false }
        func shut(_ k: Int) -> Bool { sign(w[k].text.reversed().first { !",.?!;:".contains($0) }) }
        guard shut(i - 1), let p = (max(0, i - 6)..<i).last(where: { sign(w[$0].text.first) }), w[i - 1].text.contains(",") else { return nil }
        let e = behind(i)
        guard e > i, e < n, sign(w[e].text.first), let r = (e..<min(n, e + 6)).first(where: { shut($0) }) else { return nil }
        return Array(w[..<p]) + w[e...r] + w[(r + 1)...]
    }
}
