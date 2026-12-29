import Foundation

/// A sentence begun once more with "he" or "it" ("The invoice is, uh, it wasn't paid."), the wrong thing named again before the right one ("Not Friday, sorry, Saturday."),
/// "sorry" after the right one, only a new number ("the last five orders, no, the last ten"), and lists put right while they are said. English only.
extension Swaps.Text {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let begun = set("the a an my his her our their your")
    private static let he = set("he she it they we i you")
    private static let saying = set("problem thing issue point trouble truth question reason catch fact idea answer result plan rule news trick difference deal part guess worry fear feeling opinion advice concern hope dream goal rest story bottom moral rumour word joke theory assumption funny only one ones")
    private static let being = set("is was are were")
    private static let modals = set("can could will would may might")
    private static let whens = set("today tonight tomorrow yesterday morning afternoon evening night noon midnight later now monday tuesday wednesday thursday friday saturday sunday")
    private static let taking = [["scratch"], ["forget"], ["remove"], ["skip"], ["drop"], ["delete"], ["cross", "out"], ["cross", "off"], ["take", "off"], ["take", "out"], ["leave", "out"], ["no"], ["not"], ["no", "more"], ["without"]]
    private static let ending = [["end", "of", "list"], ["end", "of", "the", "list"], ["end", "list"], ["that's", "it"], ["that's", "all"], ["that", "is", "all"], ["that", "is", "it"]]
    private static let named = set("version size flight bus gate room page number level floor chapter platform track table seat line step option section unit apartment")

    func backAgain(_ i: Int) -> [Word]? {
        guard i > 0 else { return nil }
        if mark(i - 1) == "," {
            if let x = orNo(i) ?? sorryAfter(i) ?? pronoun(i) ?? begunAgain(i) { return x }
            if let x = notThat(i) ?? newFigure(i) ?? theSame(i) ?? labelled(i) { return x }
            if let x = twoFigures(i) ?? takenOff(i) { return x }
            return nil
        }
        guard ends(i - 1) else { return nil }
        return notThat(i) ?? sameDoing(i) ?? madeIt(i) ?? sorryAfter(i) ?? takenOff(i) ?? swapped(i)
    }

    private func hums(_ i: Int) -> Int { var e = i; while e < n, Swaps.sounds.contains(b[e]), !ends(e) { e += 1 }; return e }
    /// Past what takes something back, "hang on" and "or" too. The same place when nothing does.
    private func cued(_ i: Int) -> Int {
        var e = i, k = i
        while k < n {
            if (b[k] == "hang" || b[k] == "hold") && at(k + 1) == "on" { k += 2; if e > i { e = k }; continue }
            let p = past(k); guard p > k else { break }
            k = p; e = k
        }
        return e < n && b[i..<e].contains(where: { ["no", "sorry", "wait", "mean", "actually"].contains($0) }) ? e : i
    }
    private func stop(_ e: Int) -> Int? { (e..<n).first { mark($0) != nil } }
    private func ordinals(_ s: String) -> Bool { ordinal(s) || s.first?.isNumber == true && ["st", "nd", "rd", "th"].contains { s.hasSuffix($0) } }
    private func alike(_ x: String, _ y: String) -> Bool { ordinals(x) && ordinals(y) || number(x) && number(y) || Self.days.contains(x) && Self.days.contains(y) }
    private func lead(_ p: Int) -> Int { ["and", "but", "so", "because", "that", "then"].contains(at(p)) && mark(p) == nil ? p + 1 : p }
    private func clause(_ i: Int) -> Int { (0..<max(0, i - 1)).last { mark($0) != nil }.map { $0 + 1 } ?? 0 }
    private func set(_ k: Int, _ m: String) -> Word { var x = w[k]; x.text = bared(x.text) + m; return x }

    // MARK: Begun once more

    /// "Rolf brings the, he brings the big wheelbarrow", "The invoice is, uh, it wasn't paid", "My boss is, um, he's on holiday"
    private func pronoun(_ i: Int) -> [Word]? {
        let e = hums(i), p = lead(clause(i))
        guard e + 2 < n, i - p > 1, i - p < 8, mark(e) == nil else { return nil }
        let short = ["he's": "is", "she's": "is", "it's": "is", "they're": "are"], who = b[e], last = b[i - 1]
        if Self.begun.contains(last), !["her", "his", "that", "this", "these", "those", "some", "one", "all", "both", "any", "each", "more"].contains(last), Self.he.contains(who), !Tidy.helpers.contains(b[e + 1]) || ["has", "have", "had"].contains(b[e + 1]), let q = (p + 1..<i - 1).last(where: { b[$0] == b[e + 1] }), q - p < 4, !Self.he.contains(b[p]) || b[p] == who, mark(e + 1) == nil {
            return Array(w[..<q]) + w[(e + 1)...]
        }
        guard Self.being.contains(last), i - 1 - p < 6, short[who] != nil || ["he", "she", "it", "they"].contains(who) && (Tidy.helpers.contains(b[e + 1]) || Self.being.contains(b[e + 1]) || isNot(b[e + 1])) else { return nil }
        let name = i - 1 - p < 3 && w[(p)..<(i - 1)].allSatisfy { $0.text.first?.isUppercase == true && Polish.isNameLike($0.text) } && !Self.begun.contains(b[p])
        guard name || Self.begun.contains(b[p]) && i - 1 - p > 1, !b[p..<(i - 1)].contains(where: { Self.he.contains($0) || Tidy.helpers.contains($0) || Self.saying.contains($0) || ["that", "which", "who", "what", "and"].contains($0) }) else { return nil }
        let many = who.hasPrefix("they")
        guard many == (last == "were" || last == "are") || many && b[p..<i].contains("team"), !(name && who.hasPrefix("it")) else { return nil }
        // Without a hesitation only what can't be meant: "The kids were, they were already in bed".
        guard e > i || last == "was" || last == "were" || name else { return nil }
        guard let v = short[who] else { return Array(w[..<(i - 1)]) + w[(e + 1)...] }
        var x = w[i - 1]; x.text = v
        return Array(w[..<(i - 1)]) + [x] + w[(e + 1)...]
    }
    /// "I think it's, I think it was the cat", "and I was, I was at home", "We can, we could try"
    private func begunAgain(_ i: Int) -> [Word]? {
        let e = hums(i), c = clause(i), p = lead(c), k = i - 1 - p
        guard c == 0 || ends(c - 1) || p > c, k > 0, k < 5, e + k + 1 < n, equal(p..<(i - 1), e..<(e + k)), open(e..<(e + k + 1)) else { return nil }
        let old = b[i - 1], new = b[e + k], next = b[e + k + 1]
        let being: Set<String> = ["it's", "is", "was", "it", "he's", "she's", "they're", "are", "were", "that's"]
        guard k > 1 && being.contains(old) && (being.contains(new) || new == "that") && old != new || k == 1 && Self.he.contains(b[p]) && (old == new && ["was", "were"].contains(old) && (Tidy.places.contains(next) || Swaps.dets.contains(next)) || old != new && Self.modals.contains(old) && Self.modals.contains(new) && content(next)) else { return nil }
        return Array(w[..<p]) + [p == 0 || ends(p - 1) ? w[p] : small(w[e])] + w[(e + 1)...]
    }

    // MARK: The wrong one named again

    /// "We meet on Friday. Not Friday, sorry, Saturday.", "Send it to Nora, not Nora, I mean Nina.", "Ask Ulrich for the key. No, not Ulrich, ask Dieter."
    private func notThat(_ i: Int) -> [Word]? {
        let new = ends(i - 1)
        var a = i; if new { a = past(i) }
        guard at(a) == "not", mark(a) == nil, let m = stop(a + 1), mark(m) == ",", m - a < 5 else { return nil }
        var e = past(m + 1); let s = new ? since(i - 1) : since(i)
        let said = e > m + 1 && b[(m + 1)..<e].contains { ["sorry", "mean", "no", "actually"].contains($0) }
        guard s < i, let q = (s..<i).last(where: { $0 + m - a <= i && equal($0..<($0 + m - a), (a + 1)..<(m + 1)) }) else { return nil }
        let z = q + m - a                                                    // the old one is q..<z
        if !said { guard new, a > i, b[i..<a].contains("no"), let v = (s..<q).last(where: { b[$0] == at(e) }), v + 1 == q || v + 2 == q, Lists.isChore(b[e]) else { return nil }; e += 1; if v + 2 == q { guard at(e) == b[v + 1] else { return nil }; e += 1 } }
        guard new || z == i, let r = stop(e), r - e < 5, open(q..<(z - 1)), r >= e, !isNot(b[e]), !b[e...r].contains(where: { Self.he.contains($0) || Self.being.contains($0) || $0.contains("'") && !$0.hasSuffix("'s") }) else { return nil }
        guard Tidy.places.contains(b[q]) == Tidy.places.contains(b[e]) else { return nil }
        var y = Array(w[e...r]); y[0] = q == 0 || ends(q - 1) ? w[e] : small(w[e]); y[y.count - 1].text = bared(y[y.count - 1].text)
        if y.count > 1, ["one", "ones"].contains(b[r]), z < i, mark(z - 1) == nil, content(b[z]) { y.removeLast() }
        if let l = mark(z - 1) { y[y.count - 1].text += z < i || mark(r) != "," ? String(new ? l : mark(r) ?? l) : "," }
        var out = Array(w[..<q]) + y + w[z..<i], rest = r + 1
        if out.isEmpty { return nil }
        if mark(r) == ",", let l = out.last { out[out.count - 1].text = bared(l.text) + "," } else if new, let l = w[r].text.last { out[out.count - 1].text = bared(out[out.count - 1].text) + String(w[i - 1].text.last == "?" ? "?" : l) }
        // "Not Ruben, sorry, Robin. Robin and Fatima."
        if ends(r), rest < n, let f = (rest..<n).first(where: { ends($0) }), f - rest < 6, f > rest, out.count > f - rest {
            var said: [String] = []; for x in out.map({ Swaps.bare($0.text) }) where !Swaps.sounds.contains(x) && said.last != x { said.append(x) }
            if said.suffix(f - rest + 1).elementsEqual(b[rest...f]) { rest = f + 1 }
        }
        return out + w[rest...]
    }
    /// "Rename the variable to user count. Hmm, no, rename it to active users.", "Let's do the launch on the 7th. No, hang on, let's do the 9th."
    private func sameDoing(_ i: Int) -> [Word]? {
        let e = cued(i), s = since(i - 1)
        guard e > i, e + 2 < n, mark(e) == nil, let r = (e..<n).first(where: { ends($0) }), r - e < 9, w[r].text.last != "?", open(s..<(i - 1)), open(e..<r), i - s < 16, let v = (s..<min(i, s + 4)).first(where: { b[$0] == b[e] }), b[e] == "let's" || Lists.isChore(b[e]) else { return nil }
        if ["it", "them", "that"].contains(b[e + 1]), Tidy.places.contains(b[e + 2]), let p = (v + 2..<i - 1).last(where: { b[$0] == b[e + 2] }), !b[(p + 1)..<i].contains(where: { Tidy.places.contains($0) }), r > e + 2 {
            guard !b[(e + 3)...r].contains(where: { Tidy.places.contains($0) || ["and", "then", "if", "when"].contains($0) }) else { return nil }
            return Array(w[..<p]) + w[(e + 2)..<r] + [set(r, String(w[i - 1].text.last ?? "."))] + w[(r + 1)...]
        }
        if b[e] == "let's", b[e + 1] == at(v + 1) || ["do", "make", "say"].contains(b[e + 1]), alike(b[r], b[i - 1]), r - e < 5 {
            var a = e + 2; if ["it", "that"].contains(b[a]) { a += 1 }
            var p = i - 1 - (r - a); if p < i - 1, b[p] != b[a] { p = i - 1; a = r }
            guard a <= r, p > v + 1, p == i - 1 || b[p] == b[a] else { return nil }
            return Array(w[..<p]) + w[a...]
        }
        return nil
    }
    /// "…to 10:15? Actually, make it 10:30, I have a dentist thing.": two sentences, and the first of them is known.
    private func madeIt(_ i: Int) -> [Word]? {
        let e = cued(i)
        guard e > i, at(e) == "make", ["it", "that"].contains(at(e + 1)), let r = stop(e + 2), r - e < 6, mark(r) == ",", r + 2 < n, Self.he.contains(b[r + 1]) || b[r + 1].contains("'"), b[(e + 2)...r].contains(where: { number($0) || $0.first?.isNumber == true || Self.whens.contains($0) }) else { return nil }
        var a = w; a[r].text = bared(a[r].text) + "."; a[r + 1].text = Polish.capitalised(a[r + 1].text)
        return a
    }

    // MARK: "sorry" after the right one, and "or, no"

    private func orNo(_ i: Int) -> [Word]? { b[i] == "or" && mark(i) == "," && b[min(n - 1, i + 1)] == "no" && mark(i + 1) == "," ? Array(w[..<i]) + w[(i + 1)...] : nil }
    /// "No, to Vilnius, sorry, and stayed a week", "three to five days, uh, five to seven days, sorry, until", "on Monday. Uh, on Tuesday, sorry, I'm broke."
    private func sorryAfter(_ i: Int) -> [Word]? {
        if mark(i - 1) == ",", b[i] == "sorry", mark(i) == ",", i + 1 < n, let c = (max(1, i - 7)..<i).last(where: { mark($0 - 1) != nil && Self.thinking.contains(b[$0]) && mark($0) == "," }) ?? Optional(clause(i)), c > 0 {
            let e = Self.thinking.contains(b[c]) ? c + 1 : c, next = b[i + 1]
            var f = c; while f > 0, Self.thinking.contains(b[f - 1]), mark(f - 1) == "," { f -= 1 }
            // "May, no, June, sorry, July": the last one counts.
            guard e < i, i - e < 6, open(e..<(i - 1)), f > 0, !Self.he.contains(b[e]), !isNot(b[e]), !alike(b[i - 1], next), !(Polish.isPlan(b[i - 1]) && Polish.isPlan(next)), !(number(b[i - 1]) && number(next)) else { return nil }
            if b[f..<e].contains("no") { return ends(f - 1) && !(["and", "but", "so", "or"].contains(next)) ? nil : Array(w[..<i]) + w[(i + 1)...] }
            guard mark(f - 1) == "," else { return nil }
            var p = -1
            if Tidy.places.contains(b[e]) { p = (max(0, f - 6)..<f).last { b[$0] == b[e] } ?? -1 }
            else if number(b[e]), !number(b[i - 1]) { p = (max(0, f - 6)..<f).first { number(b[$0]) } ?? -1; guard b[f - 1] == b[i - 1] else { return nil } }
            guard p >= 0, open(p..<(f - 1)), number(b[i - 1]) && number(b[f - 1]) || b[e..<i].contains(where: number) && b[p..<f].contains(where: number) || alike(b[f - 1], b[i - 1]) else { return nil }
            var y = Array(w[e..<i]); y[0] = small(y[0])
            if Tidy.places.contains(next) || ["until", "till", "and", "that", "if", "when", "because"].contains(next) { y[y.count - 1].text = bared(y[y.count - 1].text) }
            return Array(w[..<p]) + y + w[(i + 1)...]
        }
        // In a sentence of its own.
        guard ends(i - 1) else { return nil }
        let e = past(i), s = since(i - 1)
        guard e > i, !["mean", "actually"].contains(b[e - 1]), let q = stop(e), q - e < 4, mark(q) == ",", at(q + 1) == "sorry", mark(q + 1) == ",", q + 2 < n else { return nil }
        var p = -1
        if Tidy.places.contains(b[e]) { p = (max(s, i - 5)..<i).last { b[$0] == b[e] } ?? -1 }
        else if b[e...q].allSatisfy({ Self.whens.contains($0) }) { p = i; while p > s, Self.whens.contains(b[p - 1]) { p -= 1 }; if p == i { p = -1 } }
        guard p > s, open(p..<(i - 1)), Self.whens.contains(b[i - 1]) == Self.whens.contains(b[q]), Tidy.places.contains(b[e]) || !Tidy.places.contains(b[p - 1]) else { return nil }
        var x = Array(w[e...q]); x[0] = small(x[0]); if Tidy.places.contains(b[q + 2]) { x[x.count - 1].text = bared(x[x.count - 1].text) }
        return Array(w[..<p]) + x + w[(q + 2)...]
    }

    // MARK: Only a new number

    /// "the last five orders, no, the last ten": ten orders
    private func newFigure(_ i: Int) -> [Word]? {
        var e = cued(i)
        guard e > i else { return nil }
        if at(e) == "the" { e += 1 }
        guard ["last", "first", "next", "top", "past", "previous", "bottom"].contains(at(e)), mark(e) == nil else { return nil }
        var r = e + 1; while r < n, number(b[r]) { r += 1; if mark(r - 1) != nil { break } }
        guard r > e + 1, mark(r - 1) != nil || ["and", "or", "so", "please", "only"].contains(at(r)), let q = (max(0, i - 8)..<i).last(where: { b[$0] == b[e] }) else { return nil }
        var z = q + 1; while z < i, number(b[z]) { z += 1 }
        guard z > q + 1, z < i, i - z < 4, open(q..<(i - 1)), content(b[i - 1]), !b[z..<i].contains(where: { Tidy.helpers.contains($0) || Self.he.contains($0) }) else { return nil }
        var new = Array(w[(e + 1)..<r]), kept = Array(w[z..<i]); let m = mark(r - 1).map(String.init) ?? ""
        new[new.count - 1].text = bared(new[new.count - 1].text); kept[kept.count - 1].text = bared(kept[kept.count - 1].text) + m
        return Array(w[..<(q + 1)]) + new + kept + w[r...]
    }
    /// "If more than ten, no, if more than five people come, we need", "When it's done, sorry, when it's merged, tell me"
    private func theSame(_ i: Int) -> [Word]? {
        let e = cued(i), p = lead(clause(i))
        guard e > i, e + 2 < n, i - p < 10, i - p > 1, ["if", "when", "because", "unless", "once", "before", "after"].contains(b[p]), b[e] == b[p], mark(e) == nil, let r = stop(e), mark(r) == ",", r - e > 1, r + 2 < n, !isNot(b[r + 1]), !Self.thinking.contains(b[r + 1]), !equal(p..<i, e..<(r + 1)), !(b[r + 1] == b[p]) else { return nil }
        return Array(w[..<p]) + [w[p]] + w[(e + 1)...]
    }
    /// "it's version 6, no, version 7 now"
    private func labelled(_ i: Int) -> [Word]? {
        let e = cued(i)
        guard e > i, i > 2, e + 2 < n, Self.named.contains(b[e]), b[e] == b[i - 2], mark(i - 2) == nil, mark(e) == nil, mark(e + 1) == nil, number(b[i - 1]), number(b[e + 1]), b[i - 1] != b[e + 1], ["now", "today", "instead", "in", "on", "for", "with", "and", "at", "from"].contains(b[e + 2]) else { return nil }
        return Array(w[..<(i - 1)]) + w[(e + 1)...]
    }
    /// "thirty five, uh, thirty eight units", "60, uh, 67 euros", "24 children, uh, 25, there's a new girl"
    private func twoFigures(_ i: Int) -> [Word]? {
        let e = hums(i)
        guard e > i, e < n, number(b[e]) else { return nil }
        var y = e; while y + 1 < n, mark(y) == nil, number(b[y + 1]) { y += 1 }
        guard mark(y) != nil || content(at(y + 1)) else { return nil }
        // the thing in between
        if number(at(i - 2)), !number(b[i - 1]), mark(i - 2) == nil, content(b[i - 1]), b[i - 1].hasSuffix("s") || ["people", "children", "women", "men"].contains(b[i - 1]), mark(y) != nil, !number(at(i - 3)), y == e, w[e].text.first?.isNumber == w[i - 2].text.first?.isNumber, b[e] != b[i - 2] {
            var x = w[e], z = w[i - 1]; x.text = bared(x.text); z.text = bared(z.text) + String(w[y].text.last!)
            return Array(w[..<(i - 2)]) + [x, z] + w[(y + 1)...]
        }
        guard number(b[i - 1]) else { return nil }
        var x = i - 1; while x > 0, mark(x - 1) == nil, number(b[x - 1]) { x -= 1 }
        let old = Array(b[x..<i]), new = Array(b[e...y]), before = at(x - 1)
        guard old != new, x > 0, mark(x - 1) == nil || !number(before), !number(before), !["pages", "rooms", "lines", "rows", "numbers", "chapters", "steps", "between", "and", "or", "from", "questions", "items", "versions", "years"].contains(before) else { return nil }
        let tens = Self.tens.contains(old[0]) && old[0] == new[0] && old.count == 2 && new.count == 2
        let digits = old.count == 1 && new.count == 1 && old[0].count > 1 && old[0].count == new[0].count && old[0].first == new[0].first && old[0].allSatisfy(\.isNumber) && new[0].allSatisfy(\.isNumber)
        guard tens || digits else { return nil }
        return Array(w[..<x]) + w[e...]
    }

    // MARK: Lists put right

    private func core(_ r: Range<Int>) -> [String] { Array(b[r].drop { Swaps.dets.contains($0) || ["some", "and", "please"].contains($0) }) }
    /// "milk, cheese, ham, scratch the ham, and olives", "…, bread. Actually, no bananas, we still have some."
    private func takenOff(_ i: Int) -> [Word]? {
        let inside = mark(i - 1) == ",", s = inside ? since(i) : since(i - 1)
        guard let h = (s..<i).first(where: { mark($0) == ":" }) else { return nil }
        var a = i; while a < n, Self.thinking.contains(b[a]) && !(b[a] == "no" && mark(a) == nil), !ends(a) { a += 1 }
        guard let cue = Self.taking.filter({ has($0, a) && open(a..<(a + $0.count)) }).max(by: { $0.count < $1.count }) else { return nil }
        guard cue != ["not"] || a > i, let z = stop(a + cue.count), z - a < 6 else { return nil }
        var what = core((a + cue.count)..<(z + 1)); if what.count > 1, let l = what.last, ["please", "off", "out", "again", "then"].contains(l) { what.removeLast() }
        guard !what.isEmpty else { return nil }
        // the items said so far
        var items: [Range<Int>] = [], p = h + 1
        for q in (h + 1)..<i where mark(q) != nil { items.append(p..<(q + 1)); p = q + 1 }
        let one = { (x: String) in x.count > 3 && x.hasSuffix("s") ? String(x.dropLast()) : x }
        let hits = items.filter { let c = self.core($0); return c.count >= what.count && c.suffix(what.count).map(one) == what.map(one) && (c.count == what.count || cue != ["no"]) }
        guard hits.count == 1, items.count > 1, let x = hits.first else { return nil }
        var r = z
        // "…, the hut has blankets", "…, we still have some": why it went goes with it.
        if mark(z) == ",", let q = stop(z + 1) {
            let c = b[(z + 1)...q]
            let why = c.count > 1 && (Self.he.contains(c.first!) || c.first!.contains("'") && Self.he.contains(String(c.first!.prefix { $0 != "'" })) || Swaps.dets.contains(c.first!) && c.dropFirst(2).contains { Tidy.helpers.contains($0) || Self.being.contains($0) })
            if inside { if why { r = q } } else { guard why, let l = (z + 1..<n).first(where: { ends($0) }), l - z < 14 else { return nil }; r = l }
        } else if !inside, !ends(z) { return nil }
        var left = Array(w[(h + 1)..<x.lowerBound]) + w[x.upperBound..<i]
        guard !left.isEmpty else { return nil }
        if !inside || ends(r) { left[left.count - 1].text = bared(left[left.count - 1].text) + (inside ? String(w[r].text.last ?? ".") : String(w[i - 1].text.last ?? ".")) }
        else if left[left.count - 1].text.last != "," { left[left.count - 1].text = bared(left[left.count - 1].text) + "," }
        return Array(w[...h]) + left + w[(r + 1)...]
    }
    /// "Number one, call Sven. Number two, call the garage. Actually, swap those, garage first, then Sven.", "… Actually, mow the lawn first."
    private func swapped(_ i: Int) -> [Word]? {
        guard let two = (0..<i).last(where: { has(["number", "two"], $0) }), let one = (0..<two).last(where: { has(["number", "one"], $0) }), !b[..<i].contains("three"), mark(one + 1) == ",", mark(two + 1) == ",", ends(two - 1) || mark(two - 1) == ",", let z = (i..<n).first(where: { ends($0) }) else { return nil }
        let e = past(i), first = Array(w[(one + 2)..<two]), second = Array(w[(two + 2)..<i])
        guard first.count > 0, second.count > 0, first.count < 12, second.count < 12, !(two + 2..<i - 1).contains(where: { ends($0) }) else { return nil }
        let swap = ["swap", "switch", "flip"].contains(at(e)) && ["those", "them", "these"].contains(at(e + 1)) && (mark(e + 1) != nil || ["two", "around", "round", "please"].contains(at(e + 2)))
        guard swap || e > i && z - e == second.count && b[z] == "first" && b[e..<z].elementsEqual(b[(two + 2)..<i]) else { return nil }
        var x = second, y = first
        x[x.count - 1].text = bared(x[x.count - 1].text) + String(first.last!.text.last!); y[y.count - 1].text = bared(y[y.count - 1].text) + String(second.last!.text.last!)
        return Array(w[..<(one + 2)]) + x + w[two..<(two + 2)] + y + w[(z + 1)...]
    }
    /// "Shopping list: yoghurt, the big one, honey, and oats.", "…, a lightbulb, 60 watts, tape", "…, tarp, end of list.": what belongs to the thing before it stays with it.
    func described() -> [Word]? {
        for h in 1..<max(1, n - 3) where mark(h) == ":" {
            let s = since(h), head = Array(b[s...h])
            guard head.count < 14, head.contains("list") || head.contains("following") || head.contains("things") || head.contains("items") || head.contains("need") || head.contains("buy") || head.contains("pack") || head.starts(with: ["to", "do"]), let z = (h + 1..<n).first(where: { ends($0) }), w[z].text.last == ".", !(h + 1..<z).contains(where: { mark($0) != nil && mark($0) != "," }) else { continue }
            var items: [[Word]] = [], p = h + 1, found = false
            var pieces: [Range<Int>] = []
            for q in (h + 1)...z where mark(q) != nil { pieces.append(p..<(q + 1)); p = q + 1 }
            guard pieces.count > 2, pieces.allSatisfy({ $0.count < 8 }) else { continue }
            for (k, r0) in pieces.enumerated() {
                var r = r0; if k > 0, b[r.lowerBound] == "and", r.count > 1 { r = (r.lowerBound + 1)..<r.upperBound }
                let c = Array(b[r]), before = k > 0 ? Array(b[pieces[k - 1]]) : []
                if k == pieces.count - 1, Self.ending.contains(c) { found = true; continue }
                let detail = k > 0 && (c.count > 1 && c.count < 5 && c[0] == "the" && ["one", "ones"].contains(c[c.count - 1])
                    // "cough syrup, the one without sugar", "milk, not the low fat one", "call Ada, my tax lady"
                    || c.count > 2 && c[0] == "the" && ["one", "ones"].contains(c[1]) || c.count > 1 && c[0] == "not"
                    || c.count > 1 && c.count < 5 && ["my", "our"].contains(c[0]) && !before.isEmpty && before.count > 1 && w[r.lowerBound - 1].text.first?.isUppercase == true && Polish.isNameLike(w[r.lowerBound - 1].text)
                    || c.count == 2 && (c[0] == "size" && !before.contains("size") || number(c[0]) && ["watts", "watt", "volts", "litres", "liters", "inches", "inch", "centimetres", "centimeters", "metres", "meters", "grams", "kilos", "percent", "degrees", "amps"].contains(c[1]) && !before.contains(where: number))
                    || c.count == 3 && c[1] == "not" && content(c[0]) && content(c[2])
                    || c.count > 2 && (c[0] == "if" && (Self.he.contains(c[1]) || c[1].contains("'")) || c[0] == "ideally" || c[0] == "preferably"))
                if detail, !items.isEmpty { found = true; items[items.count - 1][items[items.count - 1].count - 1].text = bared(items[items.count - 1].last!.text) + ","; items[items.count - 1] += w[r] }
                else { items.append(Array(w[r])) }
            }
            guard found, items.count > 1, !items.contains(where: { x in x.count > 1 && x.contains { Self.he.contains(Swaps.bare($0.text)) } && !x.contains { Swaps.bare($0.text) == "if" } }) else { continue }
            guard z + 1 < n else { return dashed(s, Array(w[s...h]), items, z + 1) }
            var line = [w[z + 1], w[z + 1]]; line[0].text = "New"; line[1].text = "line."
            return Array(dashed(s, Array(w[s...h]), items, z + 1).dropLast(n - z - 1)) + line + w[(z + 1)...]
        }
        return nil
    }
}
