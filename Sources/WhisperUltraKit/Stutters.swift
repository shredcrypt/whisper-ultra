import Foundation

/// Words caught twice ("in five, five minutes", "what I want, what I want to do is"), second thoughts with their reason behind them ("at eight, no, at nine, eight is too early"),
/// and lists led to in words ("Things to pack. Tents, stoves and maps.", "…, make that a numbered list"). English only.
extension Swaps.Text {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    static let thinking = set("um uh er erm hmm oh no wait actually sorry okay ok")
    private static let subjects = set("i you he she we they it")
    static let days = set("monday tuesday wednesday thursday friday saturday sunday mondays tuesdays wednesdays thursdays fridays saturdays sundays")
    private static let labels = set("room page gate number level floor chapter exit extension option table seat step line row platform version at by until around about before for")
    private static let bases = set("get have need want be make take give put keep think feel find")
    private static let shops = set("pharmacy supermarket groceries grocery bakery butcher attendees ingredients supplies toppings snacks participants guests errands chores")

    func early(_ i: Int) -> [Word]? {
        // "We hired five, five more are coming."
        if i > 0, number(b[i]), b[i - 1] == b[i], mark(i - 1) == ",", at(i + 1) == "more", Stays.counting.contains(at(i + 2)) { return nil }
        return firmer(i) ?? wider(i) ?? early2(i)
    }
    private func early2(_ i: Int) -> [Word]? { twin(i) ?? backAgain(i) ?? letters(i) ?? stutter(i) ?? caught(i) ?? twiceMade(i) ?? commanded(i) ?? newLines(i) }
    func earlyInside(_ i: Int) -> [Word]? { reasoned(i) ?? flipped(i) ?? andThen(i) ?? called(i) ?? noneOf(i) ?? limit(i) ?? numbers(i) ?? dated(i) }

    /// "Pharmacy. Ibuprofen, plasters, and that cough syrup.": looked for last, when every slip is out.
    func headings() -> [Word]? { described() ?? (1..<max(1, n - 2)).lazy.compactMap { self.headed($0) }.first }

    func since(_ i: Int) -> Int { (0..<i).last { ends($0) }.map { $0 + 1 } ?? 0 }
    func past(_ i: Int) -> Int { var e = i; while e < n, Self.thinking.contains(b[e]) || b[e] == "i" && at(e + 1) == "mean" { e += b[e] == "i" ? 2 : 1; if ends(e - 1) { return i } }; return e }
    func equal(_ x: Range<Int>, _ y: Range<Int>) -> Bool { x.lowerBound >= 0 && y.upperBound <= n && x.count == y.count && b[x].elementsEqual(b[y]) }
    func isNot(_ s: String) -> Bool { s == "not" || s == "never" || s.hasSuffix("n't") || s.hasSuffix("n’t") }
    func ordinal(_ s: String) -> Bool { Swaps.ordinals.contains(s) || ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth"].contains { s.hasSuffix("-" + $0) } }
    private func told(_ k: Int) -> Word { var x = w[k]; x.text = bared(x.text); return x }

    // MARK: Caught twice

    /// "W-w-what time"
    private func letters(_ i: Int) -> [Word]? {
        let p = w[i].text.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count > 2, let l = p.last, l.count > 1, let f = l.lowercased().first, p.dropLast().allSatisfy({ $0.count == 1 && $0.lowercased().first == f }) else { return nil }
        var a = w; a[i].text = p[0].first?.isUppercase == true ? Polish.capitalised(String(l)) : String(l)
        return a
    }
    /// "in five, five minutes", "most people get, get stuck", "one, one last thought"
    private func stutter(_ i: Int) -> [Word]? {
        guard i > 0, i + 1 < n, b[i] == b[i - 1], !b[i].isEmpty else { return nil }
        // "He's he's, he's really good"
        if mark(i - 1) == nil, mark(i) == ",", at(i + 1) == b[i], ["he's", "she's", "i'm", "we're", "they're", "it's"].contains(b[i]) { return Array(w[..<i]) + w[(i + 2)...] }
        guard mark(i) == nil else { return nil }
        let x = b[i], next = at(i + 1), before = at(i - 2), opens = i == 1 || ends(i - 2)
        let gone = Array(w[..<(i - 1)]) + [told(i - 1)] + w[(i + 1)...]
        guard mark(i - 1) == "," else { return nil }
        if number(x), !w[i].text.contains(where: \.isNumber), !number(next), opens || mark(i - 2) == nil, !number(before) {
            if Held.units.contains(next), ["in", "for", "after", "within", "about", "another", "like", "maybe", "only", "than", "takes", "take", "last", "next"].contains(before), !["a", "per", "each"].contains(at(i + 2)) { return gone }
            if !Self.labels.contains(before), ["last", "more", "other", "final", "single", "quick", "big", "small", "new"].contains(next) || x == "one" && before == "and" && content(next) { return gone }
        }
        if ["one", "ones"].contains(next), content(x), mark(i - 2) == ",", ["no", "sorry", "mean", "wait"].contains(before) { return gone }
        guard !opens, mark(i - 2) == nil else { return nil }
        if x == "to", w[i + 1].text.first?.isUppercase == true, Polish.isNameLike(w[i + 1].text) { return gone }
        if x == "only", content(next) { return gone }
        if ["less", "more"].contains(x), content(next), next != x, !["and", "or"].contains(before) { return gone }
        if ["one", "ones"].contains(next), Swaps.dets.contains(before), content(x) { return gone }
        if Self.bases.contains(x), content(next) || Swaps.dets.contains(next), Self.subjects.contains(before) || before == "to" || Tidy.helpers.contains(before) || before == "people", next != x { return gone }
        if x == "i", before == "and", i == 2 || mark(i - 3) != nil, content(next) || Tidy.helpers.contains(next) { return gone }
        return nil
    }
    /// "any way you could, you could deliver it", "What I want, what I want to do is", "in the in the browser"
    private func caught(_ i: Int) -> [Word]? {
        guard i > 1, i + 2 < n else { return nil }
        if mark(i - 1) == nil, Tidy.places.contains(b[i]), Swaps.dets.contains(b[i + 1]), equal((i - 2)..<i, i..<(i + 2)), mark(i - 2) == nil, mark(i) == nil, mark(i + 1) == nil, content(at(i + 2)) { return Array(w[..<i]) + w[(i + 2)...] }
        guard mark(i - 1) == "," else { return nil }
        for k in (2...5).reversed() where i - k >= 0 && i + k < n && equal((i - k)..<i, i..<(i + k)) && open((i - k)..<(i - 1)) && open(i..<(i + k)) {
            let p = i - k, opens = p == 0 || ends(p - 1), before = at(p - 1), next = b[i + k], so = p == 1 && ["so", "and", "but", "because"].contains(before) || opens
            let well = k == 2 && Self.subjects.contains(b[i]) && Tidy.helpers.contains(b[i + 1]) && before == "way"
                || k > 2 && b[i] == "what" && so && Self.subjects.contains(b[i + 1]) && next == "to"
                || k > 2 && b[i + k - 1] == "like" && ["feel", "felt"].contains(b[i + k - 2]) && so && Self.subjects.contains(b[i])
                || k == 2 && b[i] == "the" && ["one", "ones"].contains(b[i + 1]) && (Tidy.places.contains(next) || ["that", "who", "with"].contains(next))
                || k == 2 && b[i] == "in" && b[i + 1] == "front" && next == "of"
                || k == 2 && ["is", "was"].contains(b[i]) && ["that", "it", "this"].contains(b[i + 1]) && opens
            if well { return Array(w[..<p]) + [w[p]] + w[(i + 1)...] }
        }
        return nil
    }
    /// "Make it quick, um, make it painless.": both, unless the two are of one kind.
    private func twiceMade(_ i: Int) -> [Word]? {
        guard ["um", "uh", "er", "erm"].contains(b[i]), i > 2, mark(i - 1) == ",", equal((i - 3)..<(i - 1), (i + 1)..<(i + 3)), b[i + 1] == "make", b[i + 2] == "it", i + 3 < n, mark(i + 3) != nil, content(b[i - 1]), content(b[i + 3]), b[i - 1] != b[i + 3] else { return nil }
        guard !Swaps.kinds.contains(where: { $0.contains(b[i - 1]) && $0.contains(b[i + 3]) }), !Kinds.colours.contains(b[i - 1]), !number(b[i + 3]), b[i - 1].hasSuffix("er") == b[i + 3].hasSuffix("er") else { return nil }
        return Array(w[..<i]) + [small(w[i + 1])] + w[(i + 2)...]
    }

    // MARK: Second thoughts

    /// "at eight, no, at nine, eight is too early", "Paint it white, no, cream, white looks dirty", "to Maria, I mean Mario, not Marta"
    private func reasoned(_ i: Int) -> [Word]? {
        guard mark(i - 1) == "," else { return nil }
        let e = past(i)
        guard e > i, e < n, let r = (e..<n).first(where: { mark($0) != nil }), mark(r) == ",", r - e < 4, r + 1 < n else { return nil }
        let s = since(i)
        // "eighty a night, no, ninety, breakfast not included"
        if r == e, number(b[e]), i - 3 >= s, number(b[i - 3]), ["a", "per", "each"].contains(b[i - 2]), Held.units.contains(b[i - 1]) || ["night", "person", "head", "piece"].contains(b[i - 1]), open((i - 3)..<(i - 1)), !(i > 3 && number(b[i - 4])), !Held.units.contains(b[r + 1]) { return Array(w[..<(i - 3)]) + [told(e)] + w[(i - 2)..<i] + w[(r + 1)...] }
        // "until May 13, sorry, May 30, not April", "page 32, sorry, page 23, questions one to five"
        if r == e + 1, i - 2 >= s, b[e] == b[i - 2], number(b[r]), number(b[i - 1]), b[r] != b[i - 1], mark(i - 2) == nil, !Held.units.contains(b[r + 1]), !number(b[r + 1]), !Swaps.dets.contains(b[e]), !Tidy.places.contains(b[r + 1]), !Tidy.helpers.contains(b[r + 1]), !["is", "are", "was", "were", "of", "past", "near", "towards", "toward", "next"].contains(b[r + 1]) { return Array(w[..<(i - 1)]) + w[r...] }
        // "the Tuesday class, I mean the Thursday class, not both"
        if b[r + 1] == "not", r + 2 < n, ends(r + 2), r - e > 1, Swaps.dets.contains(b[e]), b[r] == b[i - 1], i - (r - e + 1) >= s, b[i - (r - e + 1)] == b[e], open((i - (r - e + 1))..<(i - 1)) { return Array(w[..<(i - (r - e + 1))]) + [small(w[e])] + w[(e + 1)...] }
        var p = -1
        if Tidy.places.contains(b[e]) { p = (max(s, i - 5)..<i).last { b[$0] == b[e] } ?? -1 }
        else if Swaps.dets.contains(b[e]) { p = (max(s, i - 4)..<i).last { b[$0] == b[e] } ?? -1 }
        else if r == e { p = i - 1 }
        guard p > s || p == s && p == i - 1, open(p..<(i - 1)), !equal(p..<i, e..<(r + 1)) else { return nil }
        var o = p; while o < i, Tidy.places.contains(b[o]) || Swaps.dets.contains(b[o]) { o += 1 }
        guard o < i else { return nil }
        var t = r + 1; if Swaps.dets.contains(b[t]) { t += 1 }
        // The old one comes back, and something is said about it.
        let k = i - o, back = equal(o..<i, t..<(t + k)) && t + k + 1 < n && mark(t + k - 1) == nil && !["and", "or", "for", "at", "on", "in"].contains(at(t + k))
        let name = { (j: Int) in self.w[j].text.first?.isUppercase == true && Polish.isNameLike(self.w[j].text) }
        let other = b[r + 1] == "not" && r == e && p == i - 1 && r + 2 < n && ends(r + 2) && (name(e) && name(i - 1) || number(b[e]) && number(b[i - 1]) || Self.days.contains(b[e]) && Self.days.contains(b[i - 1]))
        // "It was in April, no, May, it was May."
        if r == e, ["it", "it's"].contains(b[r + 1]), let z = (r + 1..<n).first(where: { mark($0) != nil }), ends(z), z - r < 5, b[z] == b[e], b[(r + 1)..<z].allSatisfy({ ["it", "it's", "was", "is", "in", "on", "at"].contains($0) }), Polish.isMonthOrDay(b[e]) && Polish.isMonthOrDay(b[i - 1]) || number(b[e]) && number(b[i - 1]) {
            var x = w[e]; x.text = bared(x.text) + String(w[z].text.last!)
            return Array(w[..<(i - 1)]) + [x] + w[(z + 1)...]
        }
        guard back || other else { return nil }
        var new = Array(w[e...r])
        if p == 0 || ends(p - 1) { new[0].text = Polish.capitalised(new[0].text) } else { new[0] = small(new[0]) }
        return Array(w[..<p]) + new + w[(r + 1)...]
    }
    /// "It's not Tuesday, sorry, it's Wednesday.", "Please don't call her today, no, call her tomorrow.": both are true, only the "sorry" goes.
    private func flipped(_ i: Int) -> [Word]? {
        guard mark(i - 1) == "," else { return nil }
        let e = past(i)
        guard e > i, e + 1 < n, let r = (e..<n).first(where: { mark($0) != nil }), r > e else { return nil }
        let s = since(i), p = (s..<(i - 1)).last { mark($0) != nil }.map { $0 + 1 } ?? s
        guard p < i, let q = (p..<i).first(where: { isNot(b[$0]) }), q + 1 < i, !b[e...r].contains(where: isNot), !b[e...r].contains(b[i - 1]) || i - 2 > q && !b[e...r].contains(b[i - 2]) && (content(b[i - 2]) || number(b[i - 2])), content(b[i - 1]) || number(b[i - 1]) || Polish.isMonthOrDay(b[i - 1]) || b[i - 1] == "one", content(b[r]) || number(b[r]) || Polish.isMonthOrDay(b[r]) || b[r] == "one", !["not", "if"].contains(b[e]) else { return nil }
        // "It's not good, no, it's excellent.": said for effect.
        guard b[i..<e].contains(where: { $0 != "no" }) || ["don't", "don’t"].contains(b[q]) else { return nil }
        let flat = { (s: String) in String(s.prefix { $0 != "'" && $0 != "’" }) }
        let one = flat(b[p]), new = flat(b[e]), verb = !Polish.isFunctionWord(b[e]) && b[p..<i].contains(b[e]) || Lists.isChore(b[e]), forbids = ["don't", "don’t", "can't", "can’t", "cannot"].contains(b[q]) || b[q] == "not" && ["do", "can", "could"].contains(at(q - 1))
        guard Self.subjects.contains(one) && one == new && e < r && (flat(b[e]) != b[e] && flat(b[p]) != b[p] || b[(q + 1)..<i].contains(b[e + 1]) && !["have", "has"].contains(b[e + 1]) || ["said", "meant"].contains(b[e + 1]))                                      // "We don't ship on Fridays, sorry, we ship on Mondays"
            || Swaps.dets.contains(b[p]) && ["it", "they", "he", "she"].contains(new) && e < r        // "The code isn't 1234, sorry, it's 4321"
            || forbids && verb && e < r && (b[p] == "please" || q <= p + 1 || b[p] == "you")         // "Do not use the front door, sorry, use the back door"
            || q == p && b[q] == "not" && b[e] == b[q + 1] && e < r else { return nil }              // "Not on Tuesday, sorry, on Thursday"
        return Array(w[..<i]) + [small(w[e])] + w[(e + 1)...]
    }
    /// "eggs, butter, and, sorry, salted butter", "Dan, Bea, and, I mean, Beatrice", "on Mondays and, no, Tuesdays and Thursdays"
    private func andThen(_ i: Int) -> [Word]? {
        guard b[i - 1] == "and", mark(i - 1) == "," else { return nil }
        let e = past(i)
        guard e > i, e < n else { return nil }
        if mark(i - 2) == nil {
            let alike = { (x: String, y: String) in Self.days.contains(x) && Self.days.contains(y) || self.number(x) && self.number(y) }
            guard alike(b[i - 2], b[e]), mark(e) == nil, at(e + 1) == "and", alike(at(e + 2), b[e]), mark(e + 2) != nil else { return nil }
            return Array(w[..<(i - 2)]) + w[e...]
        }
        guard mark(i - 2) == ",", let r = (e..<n).first(where: { mark($0) != nil }), ends(r), r - e < 5 else { return nil }
        let s = since(i)
        var all: [Range<Int>] = [], a = s
        for q in s..<(i - 1) where mark(q) == "," { all.append(a..<(q + 1)); a = q + 1 }
        guard let x = all.last, x.count < 5 else { return nil }
        let whose = b[i..<e].contains { ["no", "sorry", "mean"].contains($0) }
        // "The keys, the wallet, and, sorry, the car keys.": the keys were the car keys.
        if whose, all.count == 2, r > e, let first = all.first, Repair.stem(b[first.upperBound - 1]) == Repair.stem(b[r]), Repair.stem(b[x.upperBound - 1]) != Repair.stem(b[r]), !b[e...r].contains(where: { $0.contains("'") || Tidy.places.contains($0) }) {
            let p = Swaps.dets.contains(b[e]) ? first.last { Swaps.dets.contains(b[$0]) && first.upperBound - $0 < 4 } : first.upperBound - 1
            if let p {
                var a = Array(w[..<p]), it = Array(w[e...r]), and = w[i - 1], z = Array(w[x])
                it[0] = p == 0 || ends(p - 1) ? Word(text: Polish.capitalised(it[0].text), start: it[0].start, end: it[0].end, confidence: it[0].confidence) : small(it[0])
                it[it.count - 1].text = bared(it[it.count - 1].text); and.text = "and"; z[z.count - 1].text = bared(z[z.count - 1].text) + String(w[r].text.last!)
                a += it; return a + [and] + z + w[(r + 1)...]
            }
        }
        let old = b[x.upperBound - 1], new = b[r], near = old.count > 1 && new.count > 1 && (new.hasPrefix(old) || old.hasPrefix(new) || old.count > 2 && new.count > 2 && old.prefix(2) == new.prefix(2) && abs(old.count - new.count) < 2 && w[r].text.first?.isUppercase == true && w[x.upperBound - 1].text.first?.isUppercase == true)
        let like = Repair.stem(old) == Repair.stem(new) || near || Self.days.contains(old) && (Self.days.contains(new) || Self.days.contains(b[e]))
        var and = w[i - 1]; and.text = bared(and.text)
        guard like, all.count > 1 else {
            guard mark(e - 1) == "," || b[e - 1] == "mean", b[i..<e].contains(where: { ["no", "sorry", "mean"].contains($0) }), !b[e...r].contains(where: { Self.subjects.contains($0) || Tidy.helpers.contains($0) || $0.contains("'") && !$0.hasSuffix("'s") || ["that's", "it's", "is", "that"].contains($0) }) else { return nil }
            return Array(w[..<(i - 1)]) + [and] + w[e...]
        }
        var out = Array(w[..<x.lowerBound])
        if all.count == 2 { out[out.count - 1].text = bared(out[out.count - 1].text) }
        return out + [and] + w[e...]
    }
    /// "Order the chairs, actually hold off on the chairs." → "Hold off on the chairs."
    private func called(_ i: Int) -> [Word]? {
        guard mark(i - 1) == ",", i > 1 else { return nil }
        var e = past(i); let s = since(i)
        if e > i + 1, b[e - 1] == "wait", mark(e - 1) == nil, Tidy.places.contains(at(e)) { e -= 1 }                     // "actually wait for the box"
        guard e > i, e + 2 < n, let r = (e..<n).first(where: { mark($0) != nil }), ends(r), r - e > 1, r - e < 8, w[r].text.last != "?", open(s..<(i - 1)), b[r] == b[i - 1], content(b[r]), !b[s..<i].contains("and"), content(b[s]), i - s < 8 else { return nil }
        func led(_ k: Int) -> Bool { Swaps.dets.contains(at(k)) || Tidy.places.contains(at(k)) && Swaps.dets.contains(at(k + 1)) }
        guard b[e] == "wait" || has(["never", "mind"], e) || has(["hold", "off"], e) || content(b[e]) && !number(b[e]) && !["half", "quarter", "all", "both", "double", "twice", "most", "either", "neither"].contains(b[e]) && !Swaps.ordinals.contains(b[e]) && b[e] != b[s] && led(e + 1), Lists.isChore(b[s]) || led(s + 1) else { return nil }
        var x = w[e]; x.text = Polish.capitalised(x.text)
        return Array(w[..<s]) + [x] + w[(e + 1)...]
    }
    /// "Oat milk, bananas, actually no bananas, blueberries"
    private func noneOf(_ i: Int) -> [Word]? {
        guard mark(i - 1) == ",", i > 2 else { return nil }
        let e = past(i)
        guard e > i + 1, b[e - 1] == "no", mark(e - 1) == nil, let r = (e..<n).first(where: { mark($0) != nil }), r - e < 3 else { return nil }
        let p = i - (r - e + 1), s = since(i)
        guard p > s, equal(p..<i, e..<(r + 1)), mark(p - 1) == ",", open(p..<(i - 1)) else { return nil }
        var a = Array(w[..<p]); if ends(r) { a[a.count - 1].text = bared(a[a.count - 1].text) + String(w[r].text.last!) }
        return a + w[(r + 1)...]
    }
    /// "under two hundred words, actually under one hundred and fifty words"
    private func limit(_ i: Int) -> [Word]? {
        guard mark(i - 1) == "," else { return nil }
        let e = past(i), s = since(i)
        guard e > i, e + 2 < n, ["under", "below", "over", "above", "within", "about", "around", "for", "in", "at"].contains(b[e]), let r = (e..<n).first(where: { mark($0) != nil }), r - e > 1, let p = (max(s, i - 9)..<i).last(where: { b[$0] == b[e] }), i - p > 2, b[i - 1] == b[r] else { return nil }
        let figure = { (x: Range<Int>) in !x.isEmpty && self.b[x].allSatisfy { self.number($0) || $0 == "and" || $0 == "a" } }
        guard figure((p + 1)..<(i - 1)), figure((e + 1)..<r), open(p..<(i - 1)) else { return nil }
        return put(p, i, i, e, r)
    }
    /// "six chairs, uh, no, eight chairs for Sunday", "the trial is fourteen days, no, sorry, it's twenty-one days"
    private func numbers(_ i: Int) -> [Word]? {
        guard mark(i - 1) == ",", i > 2, number(b[i - 2]), mark(i - 2) == nil, content(b[i - 1]), !number(b[i - 1]), !number(b[i - 3]) else { return nil }
        var e = past(i)
        guard e > i, mark(e - 1) == ",", b[i..<e].contains(where: { ["no", "sorry", "wait", "mean"].contains($0) }) else { return nil }
        let its = ["it's", "it’s"].contains(at(e)); if its { e += 1 }
        guard number(at(e)), let r = (e..<min(n, e + 5)).first(where: { !number(b[$0]) && b[$0] != "and" }), Repair.stem(b[r]) == Repair.stem(b[i - 1]), open(e..<r), Set(b[e..<r]).count == r - e, its ? ["is", "was", "it's"].contains(b[i - 3]) && ends(r) : mark(r) == nil && !["is", "are", "was", "were", "will"].contains(at(r + 1)) else { return nil }
        return put(i - 2, i, i, e, r)
    }
    /// "after the thirtieth, uh, the thirty-first of July"
    private func dated(_ i: Int) -> [Word]? {
        guard mark(i - 1) == ",", i > 1, at(i - 2) == "the", ordinal(b[i - 1]) else { return nil }
        let e = past(i)
        guard e > i, at(e) == "the", mark(e) == nil, ordinal(at(e + 1)), at(e + 1) != b[i - 1], mark(e + 1) == nil, at(e + 2) == "of", Polish.isMonthOrDay(at(e + 3)) else { return nil }
        return put(i - 1, i, i, e + 1, e + 1)
    }

    // MARK: Lists

    /// What was found, said the way lists are asked for: "New line, dash, tents."
    func dashed(_ from: Int, _ head: [Word], _ items: [[Word]], _ rest: Int, counted: Bool = false) -> [Word] {
        var out = Array(w[..<from]); let names = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        if !head.isEmpty { out += head; out[out.count - 1].text = bared(out[out.count - 1].text) + ":" }
        for (k, item) in items.enumerated() {
            guard let f = item.first else { continue }
            for t in counted ? ["Number", names[min(k, 9)] + ","] : ["New", "line,", "dash,"] { var x = f; x.text = t; out.append(x) }
            var y = item; y[y.count - 1].text = bared(y[y.count - 1].text) + "."
            out += y
        }
        return out + w[rest...]
    }
    /// The items of `a...z`, cut at the commas and at the last "and".
    private func cut(_ a: Int, _ z: Int) -> [[Word]]? {
        guard a < z, !(a..<z).contains(where: { mark($0) != nil && mark($0) != "," }), w[z].text.last == "." else { return nil }
        var out: [[Word]] = [], p = a
        for q in a...z where mark(q) == "," || q == z {
            var x = Array(w[p...q]); if out.count > 0, Swaps.bare(x[0].text) == "and" { x.removeFirst() }
            if q == z, b[p] != "and", let k = x.indices.last(where: { $0 > 0 && Swaps.bare(x[$0].text) == "and" }), k + 1 < x.count, x.count < 7 { out.append(Array(x[..<k])); x = Array(x[(k + 1)...]) }
            guard !x.isEmpty else { return nil }
            p = q + 1
            if x.count == 1, Swaps.sounds.contains(Swaps.bare(x[0].text)), q < z { continue }
            out.append(x)
        }
        return out.count > 2 && out.allSatisfy { $0.count < 9 && !Self.thinking.contains(Swaps.bare($0[0].text)) } ? out : nil
    }
    /// "Things to pack for the baby. Diapers, wipes, and the blue blanket.", "Pharmacy. Ibuprofen, plasters, and that cough syrup."
    private func headed(_ i: Int) -> [Word]? {
        guard i > 0, i + 2 < n, ends(i - 1), w[i - 1].text.last == "." else { return nil }
        let s = since(i - 1), h = Array(b[s..<i])
        guard h.count < 13, open(s..<(i - 1)) else { return nil }
        if h.count > 2, h.suffix(2).elementsEqual(["as", "follows"]) {
            var items: [[Word]] = [], k = i
            while k + 1 < n, Self.days.contains(b[k]), mark(k) == ",", let z = (k + 1..<n).first(where: { ends($0) }), z - k < 6, open((k + 1)..<z) { var x = Array(w[k...z]); x[0].text = bared(x[0].text) + ":"; items.append(x); k = z + 1 }
            if items.count > 1 { return dashed(s, Array(w[s..<i]), items, k) }
        }
        let following = h.contains("following") && (h.contains("things") || h.contains("items")) && !h.contains(where: isNot)
        let things = ["things", "stuff", "items"].contains(h[0]) && h.count > 2 && ["to", "we", "i"].contains(h[1])
        let list = h.count > 2 && h.count < 8 && (h[0] == "buy" || h[0] == "shopping" || h[0] == "packing") && h[1] == "list" && h[2] == "for"
        let found = h.count > 2 && h.count < 6 && h[0].hasSuffix("s") && ["i", "we"].contains(h[1]) && ["found", "noticed", "saw"].contains(h[2])
        guard following || things || list || found || h.count == 1 && Self.shops.contains(h[0]), let z = (i..<n).first(where: { ends($0) }), let items = cut(i, z) else { return nil }
        guard found || items.allSatisfy({ x in !x.contains { Self.subjects.contains(Swaps.bare($0.text)) || ["is", "are", "was", "were"].contains(Swaps.bare($0.text)) } }) else { return nil }
        return dashed(s, Array(w[s..<i]), items, z + 1)
    }
    /// "Tents, stoves, lamps and maps. Make that a numbered list."
    private func commanded(_ i: Int) -> [Word]? {
        guard i > 3, ends(i - 1), w[i - 1].text.last == ".", i + 1 < n, let z = (i..<n).first(where: { ends($0) }), z == n - 1, z - i < 6 else { return nil }
        var c = b[i...z].filter { !["please", "as", "a", "it", "that", "this", "into", "make", "turn", "format", "bulleted", "bullet"].contains($0) }
        let asks = b[i...z].contains { ["make", "turn", "format", "please", "as"].contains($0) }, counted = c.contains("numbered")
        c.removeAll { $0 == "numbered" }
        guard asks, c == ["list"] || c == ["points"] else { return nil }
        let s = since(i - 1)
        if let q = (s..<(i - 1)).first(where: { mark($0) == ":" || w[$0].text.last == ":" }) { return cut(q + 1, i - 1).map { dashed(s, Array(w[s...q]), $0, n, counted: counted) } }
        // "We need to call Ilse, Bram, and Joost.": what leads to the first one stands over the list.
        var v = s
        if let x = [["we", "need", "to", "call"], ["we", "need", "to", "buy"], ["i", "need", "to", "call"], ["i", "need", "to", "buy"], ["we", "need"], ["i", "need"], ["please", "invite"], ["invite"], ["buy"], ["pack"], ["call"]].first(where: { has($0, s) }) { v = s + x.count }
        guard let items = cut(v, i - 1), items.allSatisfy({ x in x.count < 7 && !x.contains { Self.subjects.contains(Swaps.bare($0.text)) } }) else { return nil }
        return dashed(s, Array(w[s..<v]), items, n, counted: counted)
    }
    /// "Agenda for Monday, colon, budget, new line, hiring, new line, office move.", "Bullet list. The hotel is booked. Next bullet, we need a visa."
    private func newLines(_ i: Int) -> [Word]? {
        let list = i > 0 && ends(i - 1) && (b[i - 1] == "list" && i - since(i - 1) == 2 && ["new", "bullet"].contains(at(i - 2)))
        let colon = i > 1 && b[i - 1] == "colon" && mark(i - 1) == "," && mark(i - 2) == ","
        guard list || colon else { return nil }
        func sign(_ k: Int) -> Bool { mark(k) == nil && mark(k + 1) == "," && k > i && mark(k - 1) != nil && (at(k) == "new" && at(k + 1) == "line" || at(k) == "next" && at(k + 1) == "bullet") }
        let z = colon ? (i..<n).first { ends($0) } ?? n - 1 : n - 1, cuts = (i..<z).filter(sign)
        guard !cuts.isEmpty, !(i..<cuts[0]).contains(where: { b[$0] == "dash" }) else { return nil }
        var items: [[Word]] = [], p = i
        for q in cuts + [z + 1] { guard p < q, q - p < 25 else { return nil }; items.append(Array(w[p..<q])); p = q + 2 }
        let s = since(i - 1)
        return colon ? dashed(s, Array(w[s..<(i - 1)]), items, z + 1) : dashed(i - 2, [], items, z + 1)
    }
}
