import Foundation

/// Thinking aloud: "I bought a, what do you call it, a dehumidifier", "Let me start over", "No, number two is honey", "chase the printer guy, scratch that,
/// he already replied". It comes first, before anything looks at the words around it. What it does not know stays. English only.
enum Aloud {
    typealias Word = LiveTranscript.Word
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static func bare(_ s: String) -> String { Polish.bare(s).replacingOccurrences(of: "’", with: "'") }

    /// Looking for the word.
    private static let searching: [[String]] = ["what's it called", "what is it called", "what's that called", "what was it called", "what do you call it", "what do you call that", "what do you call them", "what are they called", "what are those called", "how do you call it", "how do you call that", "how do you call them", "how to say", "how to say it", "what do you call those", "what's the word", "what is the word", "what was the word", "how do you say", "how do you say it", "how do you say that", "how do I say", "how do i say", "what was it", "what is it", "what's his name", "what's her name", "what's their name", "what was his name", "what was her name", "what was the name"].map { $0.split(separator: " ").map(String.init) }
    /// After these something has to come.
    private static let hanging = set("a an the my your his her our their some this that these those to with from in at on of for by about into if called as near behind under over")
    private static let dets = set("a an the my your his her our their some this that these those")
    private static let sounds = set("um uh er erm hmm")
    private static let greeting = set("hi hello hey dear")
    private static let cues = set("no wait sorry actually oh okay ok um uh")
    private static let subjects = set("i we he she they it you")
    private static let has = set("is are was were has have had already don't doesn't didn't did isn't aren't")
    private static let count = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"], order = ["first", "second", "third", "fourth", "fifth"]
    private static let triggers = set("called call word say it name over that is are was were going calling writing number one two three four five six first second third fourth fifth see go")

    static func run(_ words: [Word]) -> [Word] {
        guard words.count > 3, words.contains(where: { triggers.contains(bare($0.text)) }) else { return words }
        var w = words
        for _ in 0..<24 { guard let next = Text(w).once() else { break }; w = next }
        return w
    }

    struct Text {
        let w: [Word], b: [String], n: Int
        init(_ w: [Word]) { self.w = w; b = w.map { bare($0.text) }; n = w.count }
        private func at(_ i: Int) -> String { i >= 0 && i < n ? b[i] : "" }
        private func mark(_ i: Int) -> Character? { i >= 0 && i < n ? Repair.mark(w[i]) : "." }
        private func ends(_ i: Int) -> Bool { i < 0 || i >= n || ".?!…".contains(w[i].text.last ?? " ") }
        private func start(_ i: Int) -> Int { (0..<max(0, i)).last { ends($0) }.map { $0 + 1 } ?? 0 }
        private func stop(_ i: Int) -> Int { (i..<n).first { ends($0) } ?? n - 1 }
        private func has(_ p: [String], _ i: Int) -> Bool { i + p.count <= n && b[i..<(i + p.count)].elementsEqual(p) }
        private func open(_ r: Range<Int>) -> Bool { !r.contains { mark($0) != nil } }
        private func plain(_ x: Word) -> Word { var x = x; while let l = x.text.last, ",.?!;:…—–-".contains(l), x.text.count > 1 { x.text.removeLast() }; return x }
        private func big(_ x: Word) -> Word { var x = x; x.text = Polish.capitalised(x.text); return x }
        /// The words up to `a`, then those from `z` on, with a capital where a sentence begins.
        private func cut(_ a: Int, _ z: Int) -> [Word] {
            var rest = Array(w[z..<n]); if !rest.isEmpty, a == 0 || ends(a - 1) { rest[0] = big(rest[0]) }
            return Array(w[..<a]) + rest
        }

        func once() -> [Word]? {
            for i in 1..<n {
                if let x = search(i) ?? again(i) ?? being(i) ?? sameVerb(i) ?? scratched(i) { return x }
                if ends(i - 1), let x = number(i) { return x }
            }
            for i in 0..<n where at(i) == "let" { if let x = startOver(i) { return x } }
            return nil
        }

        /// "I'm at the, uh, what's it called, the pharmacy", "postpone, how do you say, the training"
        private func search(_ i: Int) -> [Word]? {
            guard ["what's", "what", "how"].contains(b[i]), let l = searching.filter({ has($0, i) }).map(\.count).max(), open(i..<(i + l - 1)), i + l < n else { return nil }
            let last = mark(i + l - 1), e0 = i + l
            guard last == "," || last == "?" || last == "-" || last == "…" else { return nil }
            var p = i - 1; while p > 0, sounds.contains(b[p]) { p -= 1 }
            guard p >= 0, hanging.contains(b[p]) || ["is", "are", "was", "were"].contains(b[p]) && last == "," || p < i - 1 && last == "," && !Polish.isFunctionWord(b[p]) && w[stop(i)].text.last != "?" && p > start(i) && subjects.contains(b[p - 1]), !ends(p) || w[p].text.hasSuffix("…") || w[p].text.hasSuffix(".."), !(b[p] == "that" && mark(p) == nil) else { return nil }
            var e = e0; while e < n - 1, sounds.contains(b[e]) || b[e] == "never" && at(e + 1) == "mind" && mark(e + 1) == "," || b[e] == "mind" && b[e - 1] == "never" { e += 1 }
            // "with his, how do you say, his ankle", "in the, what's it called, in the shed", "at the, what was it, the bakery", "a …, the thing"
            var a = p + 1
            for k in [5, 4, 3, 2, 1] where p + 1 - k >= 0 && e + k < n && b[(p + 1 - k)..<(p + 1)].elementsEqual(b[e..<(e + k)]) && open((p + 1 - k)..<p) { a = p + 1 - k; break }
            if a == p + 1, dets.contains(b[p]), dets.contains(b[e]) { a = p }
            var next = Array(w[e..<n])
            if a < p + 1, w[a].text.first?.isUppercase == true { next[0] = big(next[0]) }
            var before = Array(w[..<a]); if a == p + 1 { before[p] = plain(before[p]) }
            return before + next
        }
        /// "all of it, including the, including the delivery fee": begun again after a word that can not end anything.
        private func again(_ i: Int) -> [Word]? {
            guard mark(i - 1) == ",", ["the", "a", "an", "my", "your", "our", "his", "her", "their", "of", "to", "with", "for"].contains(b[i - 1]), let k = (2...4).last(where: { i - $0 >= 0 && i + $0 < n && b[(i - $0)..<i].elementsEqual(b[i..<(i + $0)]) && open((i - $0)..<(i - 1)) && open(i..<(i + $0)) }) else { return nil }
            var next = Array(w[i..<n]); if w[i - k].text.first?.isUppercase == true { next[0] = big(next[0]) }
            return Array(w[..<(i - k)]) + next
        }
        /// "If the door is, is locked, ring the bell", "What I want is, is a refund", "the key is is in the blue bowl"
        private func being(_ i: Int) -> [Word]? {
            guard ["is", "are", "was", "were"].contains(b[i]), b[i - 1] == b[i], mark(i) == nil, i + 1 < n, i >= 2, mark(i - 2) == nil, w[stop(i)].text.last != "?" else { return nil }
            let next = b[i + 1], before = b[i - 2]
            if mark(i - 1) == "," {
                guard !subjects.contains(next), !["that", "this", "there", "it's", "that's", "he's", "she's", "they're", "we're", "what", "who", "how", "where", "why", "when"].contains(next), !["it", "he", "she", "that", "this"].contains(before) || !b[start(i)..<i].contains(where: { ["what", "how", "who", "where", "whatever"].contains($0) }) else { return nil }
            } else {
                // "What it is is a mess": both are needed.
                guard mark(i - 1) == nil, ["in", "on", "at", "under", "behind", "next", "from", "not", "still", "already", "going"].contains(next), !b[start(i)..<i].contains(where: { ["what", "how", "who", "where", "whatever", "all", "thing"].contains($0) }) else { return nil }
            }
            return Array(w[..<(i - 1)]) + Array(w[i..<n])
        }
        /// "Yesterday I go, I went to the bank", "I'm calling, uh, I'm writing about the flat": the other time, or the other way to get in touch.
        private func sameVerb(_ i: Int) -> [Word]? {
            guard i >= 2, i + 1 < n, mark(i - 1) == "," || sounds.contains(b[i - 1]) else { return nil }
            var e = i - 1; let heard = sounds.contains(b[e]); while e > 1, sounds.contains(b[e]) { e -= 1 }
            guard mark(e) == ",", e >= 1, b[e - 1] == b[i], mark(e - 1) == nil, mark(i) == nil, e < 2 || !["what", "how", "where", "when", "if"].contains(b[e - 2]) else { return nil }
            let old = b[e], new = b[i + 1]
            let tenses: [String: String] = ["go": "went", "see": "saw", "come": "came", "take": "took", "buy": "bought", "eat": "ate", "write": "wrote", "send": "sent", "get": "got", "make": "made", "meet": "met", "find": "found", "give": "gave", "speak": "spoke", "forget": "forgot", "goes": "went", "is": "was", "are": "were"]
            let touch = ["calling", "writing", "emailing", "texting", "messaging", "ringing", "phoning"]
            guard subjects.contains(b[i]) && tenses[old] == new && mark(i + 1) == nil && i + 2 < n && !["i", "you", "he", "she", "we", "they", "but", "and"].contains(b[i + 2]) || ["i'm", "we're"].contains(b[i]) && heard && old != new && touch.contains(old) && touch.contains(new) else { return nil }
            var next = Array(w[i..<n]); if w[e - 1].text.first?.isUppercase == true { next[0] = big(next[0]) }
            return Array(w[..<(e - 1)]) + next
        }
        /// "Let me start over. Hi Julia, …", "Hi Jul… Let me start again. Hi Julia, …"
        private func startOver(_ i: Int) -> [Word]? {
            guard at(i + 1) == "me", ["start", "begin"].contains(at(i + 2)), ["over", "again"].contains(at(i + 3)), ends(i + 3), w[i + 3].text.last != "?", i + 5 < n else { return nil }
            let s = start(i); guard b[s..<i].allSatisfy({ cues.contains($0) }), Aloud.greeting.contains(b[i + 4]) || b[i + 4] == "good" && ["morning", "afternoon", "evening"].contains(b[i + 5]) else { return nil }
            guard s == 0 || Aloud.greeting.contains(b[0]) && s < 30 else { return nil }
            return cut(0, i + 4)
        }
        /// "Number one, tea. Number two, milk. No, number two is honey.", "Three, buy a mat. Sorry, three is buy a bell."
        private func number(_ i: Int) -> [Word]? {
            var k = i; while k < n, cues.contains(b[k]) { k += 1 }
            guard k > i, k + 2 < n else { return nil }
            func which(_ k: Int) -> (n: Int, kind: Int, end: Int)? {
                if at(k) == "number", let x = Aloud.count.firstIndex(of: at(k + 1)) ?? Int(at(k + 1)).map({ $0 - 1 }) { return (x, 0, k + 2) }
                if let x = Aloud.count.firstIndex(of: at(k)) { return (x, 1, k + 1) }
                if let x = Aloud.order.firstIndex(of: at(k)) { return (x, 2, k + 1) }
                return nil
            }
            guard let new = which(k), new.end < n, open(k..<new.end) else { return nil }
            var v = new.end; if b[v] == "is" { v += 1 } else if has(["should", "be"], v) { v += 2 } else { return nil }
            if at(v) == "actually" { v += 1 }
            let end = stop(v); guard v <= end, end - v < 12, w[end].text.last != "?", mark(v - 1) == nil else { return nil }
            // Where they were counted, and the one that is changed.
            var heads: [(at: Int, n: Int, end: Int)] = []
            for q in 0..<i where q == 0 || mark(q - 1) != nil { if let x = which(q), x.kind == new.kind, x.end - 1 < i, mark(x.end - 1) == "," || mark(x.end - 1) == ":" || mark(x.end - 1) == "." { heads.append((q, x.n, x.end)) } }
            guard heads.count > 1, heads.map(\.n) == Array(heads[0].n..<(heads[0].n + heads.count)), heads[0].n == 0, let h = heads.firstIndex(where: { $0.n == new.n }) else { return nil }
            let from = heads[h].end, to = h + 1 < heads.count ? heads[h + 1].at : min(i, stop(from) + 1)
            guard from < to else { return nil }
            var put = Array(w[v..<(end + 1)]); put[put.count - 1] = plain(put[put.count - 1]); put[put.count - 1].text += mark(to - 1).map(String.init) ?? ""
            var all = Array(w[..<from]) + put + Array(w[to..<i]) + Array(w[(end + 1)..<n])
            for q in all.indices.dropFirst() where q == from { if w[from].text.first?.isUppercase == true { all[q] = big(all[q]) } }
            return all
        }
        /// In a list "scratch that" takes back the one thing before it, and what is said about it goes along: "chase the printer guy, scratch that, he already replied, and …".
        /// In front of a new greeting it takes back the old one.
        private func scratched(_ i: Int) -> [Word]? {
            guard ["scratch", "strike"].contains(b[i]), at(i + 1) == "that", mark(i) == nil, mark(i + 1) != nil, i + 2 < n else { return nil }
            var c = i; while c > 0, ["no", "wait", "actually", "sorry", "um", "uh", "oh"].contains(b[c - 1]) { c -= 1 }
            guard c > 0, mark(c - 1) != nil else { return nil }
            let e = i + 2, s = start(c)
            if Aloud.greeting.contains(b[s]) || s > 0 && Aloud.greeting.contains(b[start(s - 1)]) && s == c {
                let g = s == c ? start(s - 1) : s
                if Aloud.greeting.contains(b[e]) || c - g > 1 && b[e] == b[g + 1] && mark(e) == "," { return cut(g, e) }
            }
            guard mark(c - 1) == ",", mark(i + 1) == ",", s < c - 1 else { return nil }
            let p = (s..<(c - 1)).last { [",", ":"].contains(mark($0) ?? " ") }.map { $0 + 1 } ?? s
            guard p > s, c - p <= 8 else { return nil }
            // "First, …. Second, mow the lawn, scratch that, trim the hedge.": only behind the number. "To do: a, b, scratch that, c": only the b.
            let head = p - 1, counted = Aloud.order.contains(b[head]) || Aloud.count.contains(b[head]) && (head == s || b[head - 1] == "number")
            let colon = (s..<c).contains { mark($0) == ":" }, r = (e..<n).first { mark($0) != nil } ?? n - 1
            let told = r - e >= 1 && (subjects.contains(String(b[e].prefix { $0 != "'" })) || ["the", "that", "those", "that's"].contains(b[e])) && (b[e].contains("'") || b[(e + 1)..<(r + 1)].contains(where: Aloud.has.contains)) && !b[e...r].contains(where: { ["need", "want", "should", "instead"].contains($0) })
            guard counted || colon || told && c - p <= 3 && b[e...r].contains(b[c - 1]) else { return nil }
            if told {
                if ends(r) { var a = Array(w[..<p]); a[p - 1] = plain(a[p - 1]); a[p - 1].text += String(w[r].text.last!); return a + Array(w[(r + 1)..<n]) }
                return Array(w[..<p]) + Array(w[(r + 1)..<n])
            }
            return Array(w[..<p]) + Array(w[e..<n])
        }
    }

    // MARK: Lists

    private static let thinking: [[String]] = ["oh", "oh yeah", "oh yes", "oh and", "um", "uh", "hmm", "what else", "and what else", "let me think", "let me see", "let's see", "what was it", "what was the other thing", "wait", "yeah", "and oh"].map { $0.split(separator: " ").map(String.init) }
    private static let undoing = set("forget skip scratch drop remove cancel delete")

    /// The words without what is only said between the things on a list, so that the list is seen: "ham, cheese, and, oh, mustard", "Milk. Eggs. And sugar.", "bread, next, jam, next, honey".
    /// nil when there is nothing of that kind. It is only used when a list comes out.
    static func listed(_ words: [Word]) -> [Word]? {
        guard words.count > 4 else { return nil }
        var w = words, changed = false
        func mark(_ i: Int) -> Character? { i >= 0 && i < w.count ? Repair.mark(w[i]) : "." }
        func ends(_ i: Int) -> Bool { i < 0 || i >= w.count || ".?!…".contains(w[i].text.last ?? " ") }
        func b(_ i: Int) -> String { i >= 0 && i < w.count ? bare(w[i].text) : "" }
        func put(_ i: Int, _ m: String) { while let l = w[i].text.last, ",.?!;:…".contains(l), w[i].text.count > 1 { w[i].text.removeLast() }; w[i].text += m }
        // "next item toothpaste, next item shampoo"
        let items = w.indices.filter { b($0) == "next" && b($0 + 1) == "item" && mark($0 - 1) != nil && $0 + 2 < w.count }
        if items.count > 1 { for i in items.reversed() { let up = ends(i - 1); w.removeSubrange(i..<(i + 2)); if up { w[i].text = Polish.capitalised(w[i].text) } }; changed = true }
        // "bread, next, jam, next, honey"
        let next = w.indices.filter { b($0) == "next" && mark($0) == "," && mark($0 - 1) != nil && $0 > 0 }
        if next.count > 1 { for i in next.reversed() { w.remove(at: i) }; changed = true }
        // Said between two pauses.
        var i = 1
        while i < w.count {
            guard [",", ":", "."].contains(mark(i - 1) ?? " ") || b(i - 1) == "and" && i > 2 && mark(i - 2) == ",", let t = thinking.filter({ p in i + p.count < w.count && (0..<p.count).allSatisfy { b(i + $0) == p[$0] } && mark(i + p.count - 1) == "," && !(0..<(p.count - 1)).contains { mark(i + $0) != nil } }).map(\.count).max() else { i += 1; continue }
            let up = ends(i - 1); w.removeSubrange(i..<(i + t)); changed = true
            if up { w[i].text = Polish.capitalised(w[i].text) }
            // "cheese, and, | mustard"
            if b(i - 1) == "and", mark(i - 1) == "," { put(i - 1, "") }
            if b(i - 1) == "and", b(i) == "and" { w.remove(at: i) }
        }
        // "salmon, dill, lemons, and take the salmon off again, we have some", "milk, eggs, bread, actually forget the bread."
        var s = w.count - 1; while s > 0, !ends(s - 1) { s -= 1 }
        for k in s..<w.count where k > s + 2 && mark(k - 1) == "," {
            var v = k; while ["and", "actually", "oh", "no", "wait", "sorry", "um"].contains(b(v)) { v += 1 }
            let off = b(v) == "take", z = (v..<w.count).first { mark($0) != nil } ?? w.count - 1
            guard off || undoing.contains(b(v)), v < z else { continue }
            var what = (v + 1..<(z + 1)).map(b)
            for t in [["again"], ["from", "the", "list"], ["off", "the", "list"], ["on", "the", "list"], ["off"], ["out"]] where what.count > t.count && Array(what.suffix(t.count)) == t { what.removeLast(t.count) }
            if off, what.count == z - v { continue }                   // "take the bins" takes nothing away
            if ["the", "a", "an", "some", "that"].contains(what[0]) { what.removeFirst() }
            // Behind it only why.
            guard !what.isEmpty, ends(z) && z == w.count - 1 || z + 2 < w.count && ["we", "i", "he", "she", "they", "it's", "that's", "there's", "because", "since"].contains(b(z + 1)) && !((z + 1)..<(w.count - 1)).contains(where: { mark($0) != nil }) else { continue }
            var parts: [Range<Int>] = [], a = (s..<k).first { mark($0) == ":" }.map { $0 + 1 } ?? s
            for q in a..<k where mark(q) == "," { parts.append(a..<(q + 1)); a = q + 1 }
            let hits = parts.filter { r in let x = r.map(b).drop { ["and", "the", "a", "an", "some"].contains($0) }; return Array(x) == what }
            guard hits.count == 1, parts.count > 2 else { continue }
            w.removeSubrange(k..<w.count); w.removeSubrange(hits[0]); put(w.count - 1, "."); changed = true
            break
        }
        // "Tomatoes. Onions. Two cans of beans. And rice.", "milk, eggs, flour. And sugar."
        s = w.count - 1; while s > 0, !ends(s - 1) { s -= 1 }
        if s > 2, b(s) == "and" || b(s) == "plus", w.count - s > 1, w.count - s <= 6, w.last!.text.last != "?", !(s..<(w.count - 1)).contains(where: { mark($0) != nil }), !(s..<w.count).contains(where: { let x = b($0); return subjects.contains(x) || Tidy.helpers.contains(x) || x.contains("'") || Tidy.subjects.contains(x) }) {
            var r = s - 1; while r > 0, !ends(r - 1) { r -= 1 }
            if s - r <= 6, !(r..<(s - 1)).contains(where: { mark($0) != nil }), r > 0 { w.remove(at: s); w[s].text = Polish.capitalised(w[s].text) } else { put(s - 1, ","); w[s].text = w[s].text.lowercased() }
            changed = true
        }
        return changed ? w : nil
    }
}
