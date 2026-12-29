import Foundation

/// Said once more to be sure ("Friday, uh, Saturday, I mean Saturday"), an example after a hesitation ("a warm colour, like, um, orange"), the words between the old number and the end of the
/// sentence ("two cakes to the party, sorry, three cakes if Hugo helps"), and corrections in a sentence of their own. English only.
extension Swaps.Text {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let he = set("he she it they we i you")
    private static let whens = set("today tonight tomorrow yesterday morning afternoon evening night noon midnight later now monday tuesday wednesday thursday friday saturday sunday soon early weekend")
    private static let labels = set("version size flight bus gate room page number level floor chapter platform track table seat line step section unit apartment")
    private static let goingTo = ["i was going to", "i was gonna", "i wanted to", "i was about to", "we were going to", "we were gonna", "i just wanted to", "i'm going to", "i was just going to"].map { $0.split(separator: " ").map(String.init) }

    func wider(_ i: Int) -> [Word]? {
        guard i > 0 else { return nil }
        if mark(i - 1) == "," {
            if let x = example(i) ?? toBeSure(i) ?? twiceNamed(i) ?? corrected(i) { return x }
            if let x = begun(i) ?? orNo(i) ?? moreLike(i) ?? between(i) { return x }
            return again(i)
        }
        guard ends(i - 1) else { return nil }
        return notThat(i) ?? sameSpan(i) ?? meantAfter(i) ?? makeIt(i)
    }
    private func hums(_ i: Int) -> Int { var e = i; while e < n, Swaps.sounds.contains(b[e]), !ends(e) { e += 1 }; return e }
    private func stop(_ e: Int) -> Int? { e < 0 ? nil : (e..<max(e, n)).first { mark($0) != nil } }
    private func set(_ k: Int, _ m: String) -> Word { var x = w[k]; x.text = bared(x.text) + m; return x }
    private func cue(_ i: Int) -> Int { let e = past(i); return e > i && b[i..<min(e, n)].contains(where: { ["no", "sorry", "wait", "mean", "actually"].contains($0) }) ? e : i }
    private func figure(_ s: String) -> Bool { number(s) || s.first?.isNumber == true }

    /// "We need tools, like, uh, hammers and saws.": the "like" is no filler there.
    private func example(_ i: Int) -> [Word]? {
        guard b[i] == "like", mark(i) == ",", i > 1, i + 1 < n else { return nil }
        var e = i + 1; let from = e
        while e < n { if Swaps.sounds.contains(b[e]), mark(e) != nil, !ends(e) { e += 1 } else if b[e] == "you", at(e + 1) == "know", mark(e + 1) == "," { e += 2 } else { break } }
        guard e < n, e > from, !b[e].isEmpty else { return nil }
        let l = b[i - 1], x = b[e], s = since(i), said = Array(b[s..<i])
        let any = said.suffix(4).contains { ["something", "anything", "someone", "somewhere", "stuff", "things"].contains($0) }
        guard any || l == "other" || content(l) && Kinds.isThing(l) && !l.hasSuffix("ly"), !Self.whens.contains(l) else { return nil }
        if figure(x) { return any || said.count < 4 ? nil : Array(w[..<i]) + [set(i, "")] + w[e...] }
        guard any || said.contains(where: { Tidy.helpers.contains($0) || Tidy.pasts.contains($0) || ["is", "are", "was", "were", "has", "have"].contains($0) }) || Kinds.isDoing(said[0]) || said.dropFirst().contains(where: { Kinds.isDoing($0) }) else { return nil }
        guard content(x) || Swaps.dets.contains(x), !Self.whens.contains(x), !x.hasSuffix("ly"), !["really", "very", "super", "so", "totally", "just", "all", "together", "alone", "everything", "nothing", "that", "this", "again", "twice", "once", "never", "always"].contains(x), !Tidy.pasts.contains(x), !Tidy.helpers.contains(x), !x.contains("'"), !(x.count > 4 && x.hasSuffix("ed")) else { return nil }
        guard !x.hasSuffix("ing") || l.hasSuffix("s") || any || l == "other" else { return nil }
        // "My boss, like, um, the other day"
        if Swaps.dets.contains(x), b[e..<min(n, e + 4)].contains(where: { Self.whens.contains($0) || ["day", "week", "time", "way", "whole"].contains($0) }) { return nil }
        return Array(w[..<i]) + [set(i, "")] + w[e...]
    }
    /// "on Thursday, uh, Friday, I mean Friday", "the small, no, the medium, yes, the medium"
    private func toBeSure(_ i: Int) -> [Word]? {
        let e = past(i)
        guard e > i, let r = stop(e), mark(r) == ",", r - e < 4, !(e...r).contains(where: { Self.he.contains(b[$0]) }) else { return nil }
        var q = r + 1
        if at(q) == "i", at(q + 1) == "mean" { q += 2 } else if ["yes", "yeah", "sorry"].contains(at(q)), mark(q) == "," { q += 1 } else { return nil }
        while q < n, Swaps.sounds.contains(b[q]) { q += 1 }
        let z = q + r - e
        guard z < n, equal(e..<(r + 1), q..<(z + 1)), mark(z) != nil, open(q..<z) else { return nil }
        return Array(w[..<r]) + [set(r, String(w[z].text.last!))] + w[(z + 1)...]
    }
    /// "Ask Nina, sorry, Tina, Tina has the key."
    private func twiceNamed(_ i: Int) -> [Word]? {
        let e = cue(i)
        guard e > i, e + 2 < n, mark(e) == ",", b[e] == b[e + 1], mark(e + 1) == nil, name(e), name(i - 1), b[e] != b[i - 1], Tidy.helpers.contains(b[e + 2]) || ["is", "was"].contains(b[e + 2]) || b[e + 2].hasSuffix("s") else { return nil }
        return Array(w[..<(i - 1)]) + [w[e]] + w[(e + 1)...]
    }
    private func name(_ k: Int) -> Bool { w[k].text.first?.isUppercase == true && Polish.isNameLike(w[k].text) }
    /// "platform 6, correction, platform 9": said like "no".
    private func corrected(_ i: Int) -> [Word]? {
        guard b[i] == "correction", mark(i) == ",", i + 1 < n else { return nil }
        let x = b[i - 1], y = b[i + 1]
        guard figure(x) && (figure(y) || Self.labels.contains(y) && at(i - 2) == y) || Self.days.contains(x) && Self.days.contains(y) || Tidy.places.contains(y) && b[max(0, i - 5)..<i].contains(y) || name(i - 1) && name(i + 1) else { return nil }
        var a = w; a[i].text = "no,"; return a
    }
    /// "I was going to, well, I wanted to ask"
    private func begun(_ i: Int) -> [Word]? {
        var e = i; while e < n, Swaps.sounds.contains(b[e]) || ["well", "actually", "okay"].contains(b[e]), mark(e) == "," { e += 1 }
        let s = since(i)
        guard e > i, e + 2 < n, b[i..<e].contains("well") || b[i..<e].contains("actually"), ["i", "we"].contains(String(b[e].prefix { $0 != "'" })), mark(e) == nil, let g = Self.goingTo.first(where: { $0[0].first == b[e].first && i - s >= $0.count && b[(i - $0.count)..<i].elementsEqual($0) }), i - g.count == s || ["so", "and", "but"].contains(b[s]) && i - g.count == s + 1 else { return nil }
        let p = i - g.count
        var x = w[e]; if p == s { x.text = Polish.capitalised(x.text) }
        return Array(w[..<p]) + [x] + w[(e + 1)...]
    }
    /// "I would move that to the end, or no, I would drop it completely."
    private func orNo(_ i: Int) -> [Word]? {
        let s = since(i), e = i + 2
        guard b[i] == "or", mark(i) == nil, at(i + 1) == "no", mark(i + 1) == ",", i - s > 3, e + 3 < n, Self.he.contains(b[s]), equal(s..<(s + 2), e..<(e + 2)), open(s..<(i - 1)) else { return nil }
        let points = ["it", "that", "this", "them", "those"], z = (e..<n).first { ends($0) } ?? n - 1
        guard !b[e...z].contains(where: points.contains) || b[s..<i].contains(where: points.contains) else { return nil }
        return Array(w[..<s]) + [w[s]] + w[(e + 1)...]
    }
    /// "ten minutes, no, more like twenty minutes", "200 lines, no, more than 300 lines"
    private func moreLike(_ i: Int) -> [Word]? {
        var e = past(i); let heard = e > i
        if !heard { e = i }
        guard heard, mark(e - 1) != nil || b[e - 1] == "mean", ["more", "less", "fewer", "closer"].contains(at(e)), ["like", "than", "to"].contains(at(e + 1)), mark(e) == nil, mark(e + 1) == nil, b[i..<e].contains(where: { ["no", "sorry", "actually", "wait", "mean"].contains($0) }) || at(e + 1) == "like", figure(at(e + 2)) else { return nil }
        var z = e + 2; while z + 1 < n, mark(z) == nil, figure(b[z + 1]) { z += 1 }
        let thing = figure(b[i - 1]) ? nil : i - 1
        var p = thing.map { $0 - 1 } ?? i - 1
        guard p > 0, figure(b[p]), mark(p) == nil || thing == nil else { return nil }
        while p > 1, mark(p - 1) == nil, figure(b[p - 1]) { p -= 1 }
        if p > 1, ["about", "around", "roughly", "maybe", "like", "only"].contains(b[p - 1]), mark(p - 1) == nil { p -= 1 }
        guard p > 0, at(e + 1) != "than" || !["no", "is"].contains(b[p - 1]) else { return nil }
        if let t = thing {
            if mark(z) == nil, at(z + 1) == b[t] { return Array(w[..<p]) + w[e...] }
            guard mark(z) != nil else { return nil }
            var out = Array(w[..<p]); out += w[e..<z]; out += [set(z, ""), set(t, String(w[z].text.last!))]; out += w[(z + 1)...]
            return out
        }
        return Array(w[..<p]) + w[e...]
    }
    /// "two cakes to the party, sorry, three cakes if Hugo helps": the party stays.
    private func between(_ i: Int) -> [Word]? {
        let e = cue(i)
        guard e > i, figure(at(e)), mark(e) == nil else { return nil }
        var v = e; while v + 1 < n, mark(v) == nil, figure(b[v + 1]) { v += 1 }
        v += 1
        guard v + 1 < n, content(b[v]), mark(v) == nil, ["if", "when", "because", "unless", "as", "since"].contains(b[v + 1]) else { return nil }
        guard let t = (max(1, i - 9)..<(i - 1)).last(where: { b[$0] == b[v] && figure(b[$0 - 1]) }), t + 2 < i, Tidy.places.contains(b[t + 1]), open(t..<(i - 1)), !b[(t + 1)..<i].contains(where: { Self.he.contains($0) || ["if", "when", "because"].contains($0) }) else { return nil }
        var p = t - 1; while p > 0, mark(p - 1) == nil, figure(b[p - 1]) { p -= 1 }
        var out = Array(w[..<p]); out += w[e...v]; out += w[(t + 1)..<(i - 1)]; out.append(set(i - 1, "")); out += w[(v + 1)...]
        return out
    }
    /// "I have, I have no idea", "and then, then add the sugar", "but no, but no cats", "not, not about money", "come on, on weekdays", "should have, uh, have no more"
    private func again(_ i: Int) -> [Word]? {
        let e = hums(i)
        guard e + 1 < n else { return nil }
        if b[i - 1] == "have", b[e] == "have", mark(e) == nil, !Self.he.contains(at(e + 1)), ["should", "would", "could", "must", "might", "may", "will", "to", "we'll", "i'll", "you'll", "they'll"].contains(at(i - 2)) { return Array(w[..<(i - 1)]) + w[e...] }
        guard e == i, mark(i) == nil else { return nil }
        let next = b[i + 1], gone = Array(w[..<(i - 1)]) + [set(i - 1, "")] + w[(i + 1)...]
        if b[i] == b[i - 1], mark(i - 2) == nil || b[i] == "not" {
            if b[i] == "then", at(i - 2) == "and", content(next) || Swaps.dets.contains(next) || Self.he.contains(next) { return gone }
            if b[i] == "not", mark(i - 2) == ",", Tidy.places.contains(next) || Swaps.dets.contains(next) || next.hasSuffix("ing") { return gone }
            if b[i] == "on", ["come", "work", "meet", "train", "open", "visit"].contains(at(i - 2)), Self.days.contains(next) || ["weekdays", "weekends"].contains(next) { return gone }
        }
        guard i > 1, i + 2 < n, equal((i - 2)..<i, i..<(i + 2)), mark(i - 2) == nil, mark(i + 1) == nil else { return nil }
        let p = i - 2, before = at(p - 1), third = b[i + 2], back = Array(w[..<p]) + [w[p]] + w[(i + 1)...]
        let opens = p == 0 || mark(p - 1) != nil || ["and", "so", "but", "because"].contains(before)
        guard opens else { return nil }
        let owns = Self.he.contains(b[i]) && ["have", "has", "had"].contains(b[i + 1]), there = b[i] == "there" && ["is", "was", "are", "were"].contains(b[i + 1])
        if owns || there, third == "no" || third == "nothing" || Swaps.dets.contains(third) || there && (number(third) || ["some", "still", "another", "always", "never"].contains(third)) { return back }
        if b[i] == "but", b[i + 1] == "no", content(third) { return back }
        return nil
    }

    // MARK: In a sentence of its own

    /// "Send it to accounting. Uh, not accounting, legal. Send it to legal."
    private func notThat(_ i: Int) -> [Word]? {
        let e = hums(i), s = since(i - 1)
        guard at(e) == "not", mark(e) == nil, let x = stop(e + 1), mark(x) == ",", let y = stop(x + 1), ends(y), y + 1 < n, let z = (y + 1..<n).first(where: { ends($0) }) else { return nil }
        let old = Array(b[(e + 1)...x]), new = Array(b[(x + 1)...y]), first = Array(b[s..<i])
        guard first.count > old.count + 1, first.suffix(old.count).elementsEqual(old), b[(y + 1)...z].elementsEqual(first.dropLast(old.count) + new) else { return nil }
        return Array(w[..<s]) + w[(y + 1)...]
    }
    /// "… from two to four? I mean, from two to five, I have the dentist."
    private func sameSpan(_ i: Int) -> [Word]? {
        let e = cue(i)
        guard e > i, mark(e - 1) != nil || b[e - 1] == "mean", Tidy.places.contains(at(e)), let r = stop(e) else { return nil }
        let l = r - e + 1, p = i - l
        guard l > 1, l < 6, p > since(i - 1), b[p] == b[e], open(p..<(i - 1)), !equal(p..<i, e..<(r + 1)), zip(b[p..<i], b[e...r]).allSatisfy({ $0 == $1 || figure($0) && figure($1) || Self.whens.contains($0) && Self.whens.contains($1) }) else { return nil }
        var new = Array(w[e...r]); new[0] = small(new[0])
        if ends(r) { new[l - 1] = set(r, String(w[i - 1].text.last!)); return Array(w[..<p]) + new + w[(r + 1)...] }
        guard r + 1 < n, Self.he.contains(b[r + 1]) || Self.he.contains(String(b[r + 1].prefix { $0 != "'" })) else { return nil }
        new[l - 1] = set(r, String(w[i - 1].text.last!)); var f = w[r + 1]; f.text = Polish.capitalised(f.text)
        return Array(w[..<p]) + new + [f] + w[(r + 2)...]
    }
    /// "Will you be there at noon? Uh, at one, I mean."
    private func meantAfter(_ i: Int) -> [Word]? {
        let e = hums(i)
        guard Tidy.places.contains(at(e)), let r = stop(e), mark(r) == ",", r > e, r - e < 5, at(r + 1) == "i", at(r + 2) == "mean", ends(r + 2) else { return nil }
        let p = i - (r - e + 1), when = { (s: String) in self.figure(s) || Self.whens.contains(s) }
        guard p > since(i - 1), b[p] == b[e], open(p..<(i - 1)), when(b[i - 1]) == when(b[r]), when(b[r]) || Swaps.dets.contains(b[e + 1]) && Swaps.dets.contains(b[p + 1]) else { return nil }
        return Array(w[..<p]) + [small(w[e])] + w[(e + 1)..<r] + [set(r, String(w[i - 1].text.last!))] + w[(r + 3)...]
    }
    /// "… at three? Actually, make it half past three, the class runs longer today.": two sentences, and the first of them is known.
    private func makeIt(_ i: Int) -> [Word]? {
        let e = cue(i)
        guard e > i, at(e) == "make", ["it", "that"].contains(at(e + 1)), let r = stop(e + 2), r > e + 1, r - e < 7, mark(r) == ",", r + 3 < n, let z = (r + 1..<n).first(where: { ends($0) }), b[(e + 2)...r].contains(where: { figure($0) || Self.whens.contains($0) }) else { return nil }
        let rest = Array(b[(r + 1)...z])
        guard rest.count > 2, ["the", "my", "our", "one", "that's", "this", "that", "there", "there's", "their", "his", "her"].contains(rest[0]), rest.dropFirst().prefix(4).contains(where: { ["is", "are", "was", "were", "has", "have", "isn't"].contains($0) || Tidy.helpers.contains($0) || $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") && Kinds.isDoing(String($0.dropLast())) }) || rest[0].contains("'") else { return nil }
        var a = w; a[r].text = bared(a[r].text) + "."; a[r + 1].text = Polish.capitalised(a[r + 1].text)
        return a
    }
}
