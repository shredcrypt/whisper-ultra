import Foundation

/// One thing for the other where the words between have to stay: "Turn the tap off, I mean the gas", "two nil, sorry, two one", "two cups of stock, no, two and
/// a half", "I'd like the small, no, the big one", "fish and chips, no, sausage and mash". What fits none of these is left to `Repair`. English only.
enum Swaps {
    typealias Word = LiveTranscript.Word
    static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    static func bare(_ s: String) -> String { Polish.bare(s).replacingOccurrences(of: "’", with: "'") }
    static let sounds = set("um uh er erm hmm")
    static let dets = set("a an the my your his her our their this that these those")
    static let cues: [[String]] = ["no wait", "no sorry", "no actually", "or rather", "i mean", "i meant", "make that", "scratch that", "strike that", "no", "sorry", "actually", "wait"].map { $0.split(separator: " ").map(String.init) }
    static let wrong: [[String]] = ["i'm wrong", "that's wrong", "that's not right", "i got that wrong", "my mistake", "my bad", "i misspoke", "i said that wrong"].map { $0.split(separator: " ").map(String.init) }
    static let kinds: [Set<String>] = [set("small big large medium tiny huge little bigger smaller larger tall short long wide narrow short"), set("new old used older newer"), set("left right top bottom middle upper lower front back"), Kinds.colours,
        set("hot cold warm iced spicy mild sweet salty sour plain vegan veggie vegetarian"), set("cheap expensive cheaper pricier basic premium free"), set("first second third fourth fifth last next"), set("light dark heavy thin thick hard soft round square")]
    static let particles = set("on off up down in out back away over")
    static let handling = set("turn switch put take fill lock call pick write shut close bring give throw hand drop set send wipe clean tidy plug hang wake let get ring move push pull fold roll zip load print cut warm heat")
    static let score = set("nil love zero one two three four five six seven eight nine ten eleven twelve")
    static let instead = set("overnight until till tomorrow tonight today forever all")
    static let shades = set("dark light off bright pale deep")
    static let whole = set("black white cream grey gray gold silver beige")

    static func run(_ words: [Word]) -> [Word] {
        guard words.count > 3, words.contains(where: { $0.text.last.map { ",.;".contains($0) } ?? false || $0.text.dropFirst().first == "-" }) else { return words }
        var w = words
        for _ in 0..<24 { guard let next = Text(w).once() else { break }; w = next }
        return w
    }

    static let ordinals: Set<String> = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth", "thirtieth"]
    struct Text {
        let w: [Word], b: [String], n: Int
        init(_ w: [Word]) { self.w = w; b = w.map { bare($0.text) }; n = w.count }
        func at(_ i: Int) -> String { i >= 0 && i < n ? b[i] : "" }
        func mark(_ i: Int) -> Character? { i >= 0 && i < n ? Repair.mark(w[i]) : "." }
        func ends(_ i: Int) -> Bool { i < 0 || i >= n || Repair.ends(w[i]) }
        func has(_ p: [String], _ i: Int) -> Bool { i + p.count <= n && b[i..<(i + p.count)].elementsEqual(p) }
        func open(_ r: Range<Int>) -> Bool { !r.contains { mark($0) != nil } }
        func number(_ s: String) -> Bool { Polish.isNumber(s) || s.contains("-") && s.split(separator: "-").allSatisfy { Polish.isNumber(String($0)) } }
        func content(_ s: String) -> Bool { !s.isEmpty && !Polish.isFunctionWord(s) }

        func once() -> [Word]? {
            for i in 0..<n where !answers(i) { if let x = sense(i) ?? early(i) ?? turned(i) { return x } }
            for i in 1..<n where !answers(i) { if let x = figure(i) ?? place(i) ?? unfinished(i) ?? resumed(i) { return x } }
            for i in 2..<n where !answers(i) { if let x = earlyInside(i) ?? turnedInside(i) ?? none(i) ?? after(i) ?? sound(i) ?? sameAgain(i) ?? hummed(i) { return x } }
            var i = 1
            while i < n - 1 {
                defer { i += 1 }
                guard mark(i - 1) == "," || mark(i - 1) == "—", !sounds.contains(b[i - 1]) else { continue }
                var e = i, cue: [String] = []
                while e < n {
                    if sounds.contains(b[e]) { e += 1; continue }
                    guard let c = cues.filter({ has($0, e) && open(e..<(e + $0.count - 1)) }).max(by: { $0.count < $1.count }) else { break }
                    cue += c; e += c.count
                }
                guard !cue.isEmpty, e < n, !ends(e - 1), cue != ["wait"] || mark(e - 1) != nil else { continue }
                // "We take cards, sorry, no cheques.", "The thing is, sorry is not a word they use."
                if (i..<e).contains(where: { k in Stays.notice(b, k, pause: mark, name: { self.w[$0].text.first?.isUppercase == true && Polish.isNameLike(self.w[$0].text) }) }) || mark(e - 1) == nil && ["is", "was"].contains(b[e]) && ["is", "was"].contains(b[i - 1]) { continue }
                // "no matter how hard it is", "sorry about that": without a pause it can be the beginning of what comes.
                // "There's only one, no second chance.", "In 2020, no 1 travelled."
                if cue == ["no"], mark(e - 1) == nil, Self.quite(at(e), at(e + 1)) && !Swaps.ordinals.contains(b[i - 1]) { continue }
                if cue == ["no"] || cue == ["sorry"], mark(e - 1) == nil, !dets.contains(b[e]), !number(b[e]), !Tidy.places.contains(b[e]) { continue }
                let s = (0..<i).last { ends($0) }.map { $0 + 1 } ?? 0
                // "And you reply, sorry, work.", "I told him, no, thanks.": that is what was said.
                if let v = [i - 1, i - 2].first(where: { $0 > s && Stays.replying.contains(b[$0]) }), v == i - 1 || ["him", "her", "them", "me", "us"].contains(b[i - 1]), mark(v) == nil || v == i - 1, ["i", "you", "he", "she", "we", "they", "to", "just"].contains(b[v - 1]), at(e + 1) != b[v], at(e) != b[v], !Tidy.pasts.contains(at(e + 1)) { continue }
                // "at six on Fridays, no, I'm wrong, at five": that is still the cue.
                if let x = wrong.first(where: { has($0, e) }), e + x.count < n, mark(e + x.count - 1) == "," || mark(e + x.count - 1) == ".", Tidy.places.contains(b[e + x.count]) || number(b[e + x.count]) || Polish.isMonthOrDay(b[e + x.count]), b[s..<i].contains(where: { $0 == b[e + x.count] || number($0) || Polish.isMonthOrDay($0) }) {
                    var a = Array(w[..<e]); if mark(e - 1) == nil { a[e - 1].text += "," }
                    return a + w[(e + x.count)...]
                }
                let r = (e..<n).first { mark($0) != nil } ?? n - 1
                if let x = whoIs(s, i, e, r) ?? several(s, i, e, r) ?? away(i, e, r) ?? joined(s, i, e, r, cue) ?? outOf(s, i, e, r) ?? row(s, i, e) ?? lettered(s, i, e, r) ?? justThose(s, i, e, r, cue) ?? ordered(s, i, e, r, cue) { return x }
                if let x = negated(s, i, e, r) { return x }
                if cue.contains("scratch") || cue.contains("strike") { continue }
                if let x = both(s, i, e, r) ?? clock(s, i, e, r) ?? only(s, i, e, r) { return x }
                if let x = ones(s, i, e, r) ?? particle(s, i, e, r) ?? score(s, i, e, r) ?? unit(s, i, e, r) { return x }
                if let x = time(s, i, e, r) ?? pair(s, i, e, r) ?? shade(s, i, e, r) ?? other(s, i, e, r) { return x }
                if let x = again(s, i, e, r) ?? clause(s, i, e, cue) { return x }
            }
            return nil
        }
        /// The words up to `p`, then the new ones `e...r` in the place of `p..<q`, then what stood between `q` and the cue, then the rest.
        func put(_ p: Int, _ q: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word] {
            var new = Array(w[e...r]); let end = mark(r)
            if q < c { new[new.count - 1] = plain(new[new.count - 1]) }
            for k in new.indices { new[k].start = w[p].start; new[k].end = w[p].end }
            if p == 0 || ends(p - 1) { new[0].text = Polish.capitalised(new[0].text) } else { new[0] = small(new[0]) }
            var kept = Array(w[q..<c])
            if !kept.isEmpty { kept[kept.count - 1] = plain(kept[kept.count - 1]); if let end { kept[kept.count - 1].text += String(end) } }
            return Array(w[..<p]) + new + kept + w[(r + 1)...]
        }
        func bared(_ s: String) -> String { var s = s; while let l = s.last, ",.?!;:…—".contains(l), s.count > 1 { s.removeLast() }; return s }
        func plain(_ x: Word) -> Word { var x = x; while let l = x.text.last, ",.?!;:…—".contains(l), x.text.count > 1 { x.text.removeLast() }; return x }
        func small(_ x: Word) -> Word { var x = x; if let f = x.text.first, f.isUppercase, !x.text.hasPrefix("I'"), !x.text.hasPrefix("I’"), x.text.count > 1, !x.text.dropFirst().contains(where: \.isUppercase), !Polish.isNameLike(x.text), EnglishWords.containsExactLowercase(bare(x.text)), !Polish.isMonthOrDay(bare(x.text)) { x.text = f.lowercased() + x.text.dropFirst() }; return x }

        // MARK: What is counted, joined or ordered

        static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"], units = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        /// "twenty, um, two years", "a hundred, um, and fifty", "a thousand, um, two hundred": one number, said with a hesitation inside it.
        func figure(_ i: Int) -> [Word]? {
            var e = i, filled = false
            while e < n, sounds.contains(b[e]) || b[e] == "you" && at(e + 1) == "know" { filled = true; e += b[e] == "you" ? 2 : 1 }
            guard filled, e < n, mark(i - 1) == ",", !ends(e - 1), !(i > 1 && number(b[i - 2]) && !["one", "a"].contains(b[i - 2])) else { return nil }
            let old = b[i - 1], new = b[e]
            let next = at(e + 1), one = Self.tens.contains(old) && Self.units.contains(new) && !number(next) && next != "or"
                || ["seventeen", "eighteen", "nineteen"].contains(old) && Self.tens.contains(new) && (i < 2 || !["at", "by", "until"].contains(b[i - 2]))
                || old == "twenty" && Self.tens.contains(new) && i > 1 && ["in", "since", "until", "from"].contains(b[i - 2]) && (mark(e) != nil || Self.units.contains(next) && mark(e + 1) != nil)
                || ["hundred", "thousand", "million"].contains(old) && new == "and" && number(next) && !Polish.isPlan(at(e + 2))
                || ["thousand", "million"].contains(old) && number(new) && next == "hundred"
            guard one, !w[i - 1].text.contains(where: \.isNumber) else { return nil }
            var a = Array(w[..<i]); a[i - 1].text = bared(a[i - 1].text)
            return a + w[e...]
        }
        /// "The meeting is at, the usual place.": the pause was in the wrong place.
        func place(_ i: Int) -> [Word]? {
            guard mark(i) == ",", ["at", "in", "on", "to"].contains(b[i]), i > 1, i + 2 < n, ["is", "are", "was", "were", "it's"].contains(b[i - 1]) || b[i] == "to" && ["go", "went", "going"].contains(b[i - 1]) || b[i] == "at" && b[i - 1] == "meet", dets.contains(b[i + 1]), content(b[i + 2]) else { return nil }
            let r = (i + 1..<n).first { mark($0) != nil } ?? n - 1
            guard ends(r) || r == n - 1, w[r].text.last != "?", r > i + 1, r - i < 5, b[(i + 2)...r].allSatisfy({ content($0) && !$0.hasSuffix("ed") && !Tidy.helpers.contains($0) && !Tidy.pasts.contains($0) }), !(0..<i).contains(where: { $0 > i - 7 && mark($0) == "," }), !b[max((0..<i).last { ends($0) }.map { $0 + 2 } ?? 1, i - 6)..<i].contains(where: { ["that", "who", "which", "we", "one"].contains($0) }), !(r - i > 2 && b[r].hasSuffix("s") && Kinds.isDoing(String(b[r].dropLast()))) else { return nil }
            var a = w; a[i].text = bared(a[i].text)
            return a
        }
        /// "What do you, what do you think?", "Stop the aspirin, not the, the statin."
        func unfinished(_ i: Int) -> [Word]? {
            guard mark(i - 1) == "," else { return nil }
            if b[i] == "the", b[i - 1] == "the", i > 2, b[i - 2] == "not", mark(i) == nil { return Array(w[..<(i - 1)]) + [small(w[i])] + w[(i + 1)...] }
            guard Repair.subjects.contains(b[i - 1]), i > 2, ["do", "does", "did", "would", "could", "should", "can", "will"].contains(b[i - 2]), ["what", "where", "when", "how", "why", "who", "which"].contains(b[i - 3]), i == 3 || ends(i - 4), has(Array(b[(i - 3)..<i]), i), mark(i + 2) == nil, i + 3 < n else { return nil }
            var next = Array(w[i...]); next[0].text = Polish.capitalised(next[0].text)
            return Array(w[..<(i - 3)]) + next
        }
        /// "This guy in a van just, he just stops."
        func resumed(_ i: Int) -> [Word]? {
            guard mark(i - 1) == ",", i > 3, i + 2 < n, ["he", "she", "they", "it", "we", "i"].contains(b[i]), ["just", "then", "always", "really", "suddenly", "never"].contains(b[i + 1]), b[i + 1] == b[i - 1], mark(i + 1) == nil, mark(i - 2) == nil, mark(i) == nil, content(b[i - 2]) else { return nil }
            var a = Array(w[..<i]); a[i - 1].text = bared(a[i - 1].text)
            return a + w[(i + 2)...]
        }
        /// "Give them two weeks. Hmm, no, give them three.": the same with another number, and what is counted is not said again.
        func sameAgain(_ i: Int) -> [Word]? {
            guard ends(i - 1) else { return nil }
            var e = i, no = false; while e < n, sounds.contains(b[e]) || ["no", "actually", "wait", "sorry"].contains(b[e]) { if !sounds.contains(b[e]) { no = true }; e += 1 }
            guard no, e < n, mark(e - 1) == ",", let r = (e..<n).first(where: { mark($0) != nil }), ends(r), r - e >= 2, number(b[r]) else { return nil }
            let old = (0..<(i - 1)).last { ends($0) }.map { $0 + 1 } ?? 0, k = old + r - e
            guard k < i - 1, i - 1 - k <= 3, b[old..<k].elementsEqual(b[e..<r]), number(b[k]), b[k] != b[r], open(old..<(i - 1)), content(b[k + 1]), !number(b[k + 1]) else { return nil }
            var a = Array(w[..<i]); a[k].text = bared(w[r].text)
            return a + w[(r + 1)...]
        }
        /// "My sister, sorry, my stepsister, is getting married.", "Ann called, sorry, Bob called."
        func whoIs(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            func name(_ k: Int) -> Bool { w[k].text.first?.isUppercase == true && Polish.isNameLike(w[k].text) }
            guard c - s <= 3, r - e <= 3, open(s..<(c - 1)), b[s..<c] != b[e...r], dets.contains(b[s]) && dets.contains(b[e]) && c - s > 1 && r > e || name(s) && name(e) && c - s <= 2 else { return nil }
            let phrase = { (x: ArraySlice<String>) in x.dropFirst().allSatisfy { self.content($0) && !Tidy.helpers.contains($0) && !Tidy.pasts.contains($0) } }
            if mark(r) == ",", ["is", "are", "was", "were", "has", "have", "will", "can", "should", "needs", "wants"].contains(at(r + 1)), mark(r + 1) == nil, !Repair.subjects.contains(at(r + 2)), phrase(b[s..<c]), phrase(b[e...r]) {
                var x = put(s, c, c, e, r); x[s + r - e].text = bared(x[s + r - e].text); return x
            }
            guard ends(r), c - s >= 2, r - e == c - 1 - s, b[r] == b[c - 1], b[r].count > 3, b[r].hasSuffix("ed") || Tidy.pasts.contains(b[r]) else { return nil }
            return put(s, c, c, e, r)
        }
        /// "The kids can watch one episode, no, two", "I'd like two coffees, no, one"
        func several(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard r == e, number(b[e]), c - 2 > s, mark(c - 2) == nil, number(b[c - 2]) || ["a", "an"].contains(b[c - 2]), !number(b[c - 3]), content(b[c - 1]), !number(b[c - 1]), Kinds.isThing(b[c - 1]) else { return nil }
            let was = ["one", "a", "an"].contains(b[c - 2]), one = b[e] == "one", old = b[c - 1]
            guard was != one, w[c - 1].text.first?.isLowercase == true else { return nil }
            var new = old
            if was {
                guard !old.hasSuffix("s") else { return nil }
                if old.hasSuffix("y"), let l = old.dropLast().last, !"aeiou".contains(l) { new = old.dropLast() + "ies" } else { new = old + (["x", "ch", "sh"].contains(where: old.hasSuffix) ? "es" : "s") }
            } else {
                guard old.hasSuffix("s"), !old.hasSuffix("ss"), old.count > 3 else { return nil }
                new = old.hasSuffix("ies") ? old.dropLast(3) + "y" : ["xes", "ches", "shes"].contains(where: old.hasSuffix) ? String(old.dropLast(2)) : String(old.dropLast())
            }
            guard EnglishWords.contains(new) else { return nil }
            var x = put(c - 2, c - 1, c, e, e); let k = c - 1
            x[k].text = new + x[k].text.dropFirst(old.count)
            return x
        }
        /// "Invite Tom, Ann and, no, not Ann, Bea.", "chips, rice and, actually no, salad"
        func joined(_ s: Int, _ c: Int, _ e: Int, _ r: Int, _ cue: [String]) -> [Word]? {
            guard ["and", "or"].contains(b[c - 1]), mark(c - 1) == ",", c - 2 >= s, !ends(e - 1) else { return nil }
            // "Tom and, sorry, Ann are coming."
            if mark(e - 1) == ",", r > e, ["are", "were", "have", "both"].contains(b[e + 1]), [c - 2, e].allSatisfy({ w[$0].text.first?.isUppercase == true && Polish.isNameLike(w[$0].text) }) { var a = Array(w[..<c]); a[c - 1].text = bared(a[c - 1].text); return a + w[e...] }
            guard c - 2 > s else { return nil }
            guard b[e] == "not" else {
                guard cue.contains("no") || cue.contains("sorry") || cue.contains("actually"), content(b[e]) || dets.contains(b[e]), ends(r), r - e < 4, mark(e - 1) == ",", mark(c - 2) == nil else { return nil }
                var a = Array(w[..<c]); a[c - 1].text = bared(a[c - 1].text)
                return a + [small(w[e])] + w[(e + 1)...]
            }
            guard mark(r) == ",", (1...3).contains(r - e), c - 1 - (r - e) > s, b[(e + 1)...r].elementsEqual(b[(c - 1 - (r - e))..<(c - 1)]) else { return nil }
            let x = c - 1 - (r - e), z = (r + 1..<n).first { mark($0) != nil } ?? n - 1
            // "Mira, Paul, Deniz, and, wait, not Deniz, Deniz is in Oslo, so Ella instead."
            if b[r + 1] == b[x] {
                // "Bring pens, paper, tape, and, wait, not tape, tape is banned."
                if mark(x - 1) == ",", ends(z), ["is", "are", "was", "were", "can't", "isn't", "won't", "has", "have"].contains(at(r + 1 + r - e)), let p = (s..<(x - 1)).last(where: { mark($0) != nil }), mark(p) == ",", x - 1 - p <= 3 {
                    var a = Array(w[...p]), j = w[c - 1]; a[p].text = bared(a[p].text); j.text = b[c - 1]; a.append(j)
                    return a + w[(p + 1)..<x] + w[(r + 1)...]
                }
                guard mark(z) == ",", mark(x - 1) == ",", at(z + 1) == "so", let t = (z + 2..<n).first(where: { mark($0) != nil }), ends(t), b[t] == "instead", t - z > 2, t - z <= 5, !b[(z + 2)..<t].contains(where: { ["i", "we", "you", "he", "she", "they", "it"].contains($0) }) else { return nil }
                var a = Array(w[..<x]), j = w[c - 1], l = w[t - 1]; j.text = b[c - 1]; l.text = bared(l.text) + String(w[t].text.last ?? ".")
                a.append(j)
                return a + w[(z + 2)..<(t - 1)] + [l] + w[(t + 1)...]
            }
            guard z - r <= 4, !["he", "she", "it", "they", "we", "i"].contains(b[r + 1]) else { return nil }
            var a = Array(w[..<x])
            if mark(x - 1) == "," { a[x - 1].text = bared(a[x - 1].text); var j = w[c - 1]; j.text = b[c - 1]; a.append(j) }
            return a + [small(w[r + 1])] + w[(r + 2)...]
        }
        /// "two out of ten, no, three out of ten"
        func outOf(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            func rate(_ k: Int) -> Bool { k >= s && figureLike(k) && at(k + 1) == "out" && at(k + 2) == "of" && figureLike(k + 3) }
            guard c - 4 >= s, rate(c - 4), rate(e), r >= e + 3, r - e < 6 else { return nil }
            return put(c - 4, c, c, e, r)
        }
        static func quite(_ a: String, _ z: String) -> Bool { ["second", "third"].contains(a) && ["chance", "chances", "thoughts", "try", "time", "opinion"].contains(z) }
        func figureLike(_ k: Int) -> Bool { k < n && (number(b[k]) || w[k].text.first?.isNumber == true) }
        /// "4, 8, 15, sorry, 4, 8, 16", "5, 10 Main Street, sorry, 5, 12 Main Street": the row again, from its first number.
        func row(_ s: Int, _ c: Int, _ e: Int) -> [Word]? {
            guard figureLike(e), mark(e) == ",", let p = (max(s, c - 9)..<(c - 1)).first(where: { b[$0] == b[e] && mark($0) == "," && figureLike($0) }) else { return nil }
            let z = (e..<n).first { ends($0) } ?? n - 1
            guard z - e == c - 1 - p, zip(p..<c, e...z).filter({ b[$0] != b[$1] }).count <= 2, zip(p..<c, e...z).allSatisfy({ figureLike($0) == figureLike($1) }), !b[p..<c].elementsEqual(b[e...z]) else { return nil }
            return Array(w[..<p]) + w[e...]
        }
        /// "Let's go with plan A, actually no, plan B."
        func lettered(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            func sign(_ k: Int) -> Bool { b[k].count == 1 && b[k] != "i" && (w[k].text.first?.isUppercase == true || w[k].text.first?.isNumber == true) }
            guard r - e == 1, c - 2 >= s, b[c - 2] == b[e], content(b[e]), !number(b[e]), mark(c - 2) == nil, sign(c - 1), sign(r), b[c - 1] != b[r] else { return nil }
            var x = put(c - 1, c, c, r, r)
            if mark(r) == ",", ["at", "on", "in", "near", "from", "by"].contains(at(r + 1)) { x[c - 1].text = bared(x[c - 1].text) }
            return x
        }
        /// "Sugar, flour, eggs, scratch that, no eggs, just sugar and flour."
        func justThose(_ s: Int, _ c: Int, _ e: Int, _ r: Int, _ cue: [String]) -> [Word]? {
            var j = e
            if b[e] == "no" || cue.last == "no", mark(r) == ",", r - e < 3, r + 1 < n, b[r].isEmpty == false, b[s..<c].contains(b[r]) { j = r + 1 }
            guard ["just", "only"].contains(at(j)), let z = (j..<n).first(where: { ends($0) }), z > j, z - j < 8, let first = (j + 1...z).first(where: { content(b[$0]) }), b[first] == b[s], b[(j + 1)...z].allSatisfy({ !content($0) || b[s..<c].contains($0) }) else { return nil }
            var next = Array(w[j...]); next[0].text = Polish.capitalised(next[0].text)
            return Array(w[..<s]) + next
        }
        /// "Buy the tickets, no, wait for the sale.", "Ring the bell, no, knock, because …", "Two flat whites and one, no, two black coffees."
        func ordered(_ s: Int, _ c: Int, _ e: Int, _ r: Int, _ cue: [String]) -> [Word]? {
            if c - 2 > s, b[c - 2] == "and", number(b[c - 1]), number(b[e]), r > e, content(b[r]), !number(b[r]), figureLike(s), !b[(s + 1)..<(c - 1)].contains(where: number) { return put(c - 1, c, c, e, r) }
            let waits = cue.last == "wait" && ["for", "until", "till"].contains(b[e]) && mark(e - 1) == nil, f = waits ? e - 1 : e
            guard cue.first == "no", c - s == 3, dets.contains(b[s + 1]), content(b[s + 2]), open(s..<(c - 1)), Kinds.isDoing(b[s]) || b[s] == "ring", waits || r == e && ["knock", "call", "wait", "text", "email", "shout", "phone"].contains(b[e]), b[f] != b[s] else { return nil }
            var next = Array(w[f...]); next[0].text = Polish.capitalised(next[0].text)
            return Array(w[..<s]) + next
        }

        // MARK: Without a cue in front

        /// "There was no, uh, no answer", "No, uh, no smoking either."
        func none(_ i: Int) -> [Word]? {
            guard b[i] == "no", mark(i) == nil, i + 1 < n else { return nil }
            var q = i; while q > 0, sounds.contains(b[q - 1]) { q -= 1 }
            guard q > 0, b[q - 1] == "no", mark(q - 1) == "," else { return nil }
            let p = q - 1, z = (i..<n).first { mark($0) != nil } ?? n - 1
            guard p > 0 && mark(p - 1) == nil && ["there's", "is", "was", "has", "have", "had", "got", "with", "there're", "are", "were", "absolutely", "reports", "reported", "shows", "showed", "makes", "made", "need", "needs", "want", "see", "found"].contains(b[p - 1]) || q < i && ends(p - 1) && b[z] == "either" else { return nil }
            var a = Array(w[..<q]); a[p].text = bared(a[p].text)
            return a + w[(i + 1)...]
        }
        enum Sort { case number, day }
        func sort(_ r: Range<Int>) -> Sort? {
            if r.allSatisfy({ number(b[$0]) || w[$0].text.contains(where: \.isNumber) && !w[$0].text.contains(where: \.isLetter) }) { return .number }
            let day = r.filter { Polish.isMonthOrDay(b[$0]) || ["today", "tomorrow", "tonight"].contains(b[$0]) }.count
            return day == 1 && r.allSatisfy { Polish.isMonthOrDay(b[$0]) || ["today", "tomorrow", "tonight", "this", "next", "last", "morning", "evening", "night", "afternoon"].contains(b[$0]) } ? .day : nil
        }
        /// Is the one said in the place of the other? "nine" and "ten", "two tickets" and "three tickets", "in the morning" and "in the evening".
        func like(_ a: Range<Int>, _ y: Range<Int>, names: Bool) -> Bool {
            if b[a] == b[y] { return false }
            if let s = sort(a), s == sort(y) { return true }
            let one = zip(a, y).filter { b[$0] != b[$1] }
            if a.count == y.count, a.count > 1, one.count == 1, let (k, l) = one.first {
                if number(b[k]) || w[k].text.first?.isNumber == true { return number(b[l]) || w[l].text.first?.isNumber == true }
                return content(b[k]) && content(b[l]) && (Tidy.places.contains(b[a.lowerBound]) || dets.contains(b[a.lowerBound]))
            }
            func name(_ k: Int) -> Bool { w[k].text.first?.isUppercase == true && Polish.isNameLike(w[k].text) }
            return names && a.count == 1 && y.count == 1 && name(a.lowerBound) && name(y.lowerBound) && a.lowerBound > 0 && !ends(a.lowerBound - 1)
        }
        /// "It opens at nine, ten, sorry.", "on Monday, uh, Tuesday, sorry, about the budget", "He's forty. Forty-one, sorry."
        func after(_ i: Int) -> [Word]? {
            guard b[i] == "sorry" || has(["i", "mean"], i) && mark(i) == nil, mark(i - 1) == "," else { return nil }
            let z = b[i] == "sorry" ? i : i + 1
            guard z == n - 1 || mark(z) == "," || ends(z), w[z].text.last != "?" else { return nil }
            var y = i - 1; while y > 0, mark(y - 1) == nil, !sounds.contains(b[y - 1]), i - y < 5 { y -= 1 }
            var q = y; while q > 0, sounds.contains(b[q - 1]) { q -= 1 }
            guard q > 0, i - y < 5, mark(q - 1) == "," || ends(q - 1) && w[q - 1].text.last == "." else { return nil }
            // "a hat, a coat, sorry, a jacket": that is the one that comes.
            let far = min(n, z + 1 + i - y)
            if mark(z) == ",", like(y..<i, (z + 1)..<far, names: true) || b[y] == at(z + 1) { return nil }
            // "in March. April, sorry. We could launch in April …"
            if ends(q - 1), ends(z), let s = (0..<(q - 1)).last(where: { ends($0) }).map({ $0 + 1 }) ?? Optional(0), q - s > 3, has(Array(b[s..<(s + 3)]), z + 1) { return nil }
            let own = ends(q - 1), named = !own && (q < y || mark(z) == "," && !["and", "or", "but"].contains(at(z + 1)))
            for p in stride(from: q - 1, through: max(0, q - 5), by: -1) {
                if p < q - 1, mark(p) != nil { return nil }
                guard like(p..<q, y..<i, names: named), !own || sort(y..<i) != nil || Tidy.places.contains(b[y]) else { continue }
                // "eight, nine, ten, sorry", "not in the kitchen, in the garage, sorry"
                if p > 0, mark(p - 1) == "," || b[p - 1] == "not" || b[p - 1].hasSuffix("n't") { return nil }
                var out = put(p, q, q, y, i - 1); let l = p + i - y - 1
                out[l].text = bared(out[l].text)
                if ends(z) || z == n - 1 { if let m = w[z].text.last, ".!?…".contains(m) { out[l].text += String(m) } } else if ["and", "but", "so", "i", "we", "you", "he", "she", "they", "it", "because"].contains(at(z + 1)) { out[l].text += "," }
                out.removeSubrange((l + 1)...(l + z - i + 1))
                return out
            }
            return nil
        }
        /// "I'll send it tonight, uh, tomorrow morning.": one day for the other, with nothing but a hesitation between.
        func sound(_ i: Int) -> [Word]? {
            guard sounds.contains(b[i]), !sounds.contains(b[i - 1]), mark(i - 1) == ",", i + 1 < n else { return nil }
            var e = i + 1; while e < n, sounds.contains(b[e]) { e += 1 }
            guard e < n, !ends(e - 1) else { return nil }
            let r = (e..<n).first { mark($0) != nil } ?? n - 1
            guard sort(e..<(r + 1)) == .day, !(at(r + 1) == "sorry" && mark(r + 1) != nil), ends(r) || r == n - 1 || !["and", "or"].contains(at(r + 1)) && sort((r + 1)..<min(n, r + 2)) == nil else { return nil }
            var a = i - 1; while a > 0, i - a < 3, mark(a - 1) == nil, sort((a - 1)..<i) == .day { a -= 1 }
            guard sort(a..<i) == .day, b[a..<i] != b[e...r], a > 0, mark(a - 1) == nil, !["not", "from", "between", "until"].contains(b[a - 1]) else { return nil }
            // "tomorrow, uh, tomorrow evening" is said more closely
            return put(a, i, i, e, r)
        }
        /// "Book it for Tuesday. Hmm, no, Thursday.", "Let's meet at ten. Hmm, no, let's do eleven.": the same said plainly, if that puts something right.
        func hummed(_ i: Int) -> [Word]? {
            guard ends(i - 1) else { return nil }
            var k = i; while k < n, sounds.contains(b[k]) || b[k] == "oh" { k += 1 }
            var c = k; while c < n, ["no", "actually", "wait"].contains(b[c]) { c += 1 }
            var e = c, make = false
            for x in [["let's", "do"], ["let's", "go", "with"], ["let's", "say"], ["let's", "use"], ["let's", "make", "it"], ["make", "it"], ["better", "make", "it"], ["better"], ["rather"]] where !make && has(x, c) { e = c + x.count; make = true }
            // "Use blue for the button. No, green."
            if e < n, ends(e), w[i - 1].text.last != "?", c > k || make, c == k || mark(c - 1) == "," || b[c - 1] == "actually", Kinds.colours.contains(b[e]), let s = (0..<(i - 1)).last(where: { ends($0) }).map({ $0 + 1 }) ?? Optional(0), case let was = (s..<i).filter({ Kinds.colours.contains(b[$0]) }), was.count == 1, b[was[0]] != b[e], !b[s..<i].contains(where: { $0 == "not" || $0.hasSuffix("n't") || shades.contains($0) }) {
                var a = Array(w[..<i]); let x = a[was[0]].text
                a[was[0]].text = (x.first?.isUppercase == true ? Polish.capitalised(b[e]) : b[e]) + x.dropFirst(b[was[0]].count)
                return a + w[(e + 1)...]
            }
            guard k > i || make && has(["make", "it"], c) == false, c > k || make, e < n, k == i || mark(k - 1) == ",", c == k || mark(c - 1) == "," || b[c - 1] == "actually" else { return nil }
            let r = (e..<n).first { ends($0) } ?? n - 1
            guard r - e < 6, w[r].text.last != "?" else { return nil }
            let old = (0..<(i - 1)).last { ends($0) }.map { $0 + 1 } ?? 0
            // What is named has to be of the same kind as something said before.
            if make { guard r - e < 2, figureLike(e) || sort(e..<(r + 1)) != nil || Kinds.colours.contains(b[e]) && b[old..<i].contains(where: Kinds.colours.contains) else { return nil } }
            var next = Array(w[..<i]); let from = next.count
            if c > k { next += w[k..<c]; next[next.count - 1].text = bared(next[next.count - 1].text) + "," } else { var x = w[i]; x.text = "No,"; next.append(x) }
            next[from].text = Polish.capitalised(next[from].text)
            if make { for t in ["make", "it"] { var x = w[c]; x.text = t; next.append(x) } }
            next += w[e...]
            let part = Array(next[old..<(next.count - (n - 1 - r))]), out = Repair.run(part)
            guard out.count < part.count - 1, !out.contains(where: { ["no", "make"].contains(bare($0.text)) }), out.filter({ ends($0) }).count == 1 else { return nil }
            return Array(w[..<old]) + out + w[(r + 1)...]
        }
        func ends(_ x: Word) -> Bool { Repair.ends(x) }
        /// "Chloe, Dieter, no, not Dieter, he's away, and the twins", "Omar, Tess, wait, Tess can't make it, and Ralph"
        func away(_ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            let x = (0..<(c - 1)).last { mark($0) != nil }.map { $0 + 1 } ?? 0, k = c - x
            guard x > 0, (1...3).contains(k), mark(x - 1) == "," || mark(x - 1) == ":", x > 2 else { return nil }
            let not = b[e] == "not" ? 1 : 0
            guard e + not + k <= n, b[(e + not)..<(e + not + k)].elementsEqual(b[x..<c]) else { return nil }
            var z = r
            if not == 1 {
                guard z == e + k else { return nil }
                if !ends(z), z + 1 < n, ["he", "she", "they", "it", "we", "i", "he's", "she's", "they're", "it's", "we've", "i've", "that's"].contains(b[z + 1]) { z = (z + 1..<n).first { mark($0) != nil } ?? n - 1 }
            } else {
                let v = at(e + k); guard ["can't", "couldn't", "won't", "isn't", "aren't", "cancelled", "canceled", "said"].contains(v), z - e <= 7 else { return nil }
            }
            guard ends(z) ? mark(x - 1) == "," : ["and", "or"].contains(at(z + 1)) || (z + 1..<n).contains(where: { mark($0) == "," || ends($0) }) else { return nil }
            var a = Array(w[..<x]); if ends(z) { a[x - 1].text = bared(a[x - 1].text) + "." }
            return a + w[(z + 1)...]
        }

        /// "I'd like the small, no, the big one"
        func ones(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard c - 2 >= s, dets.contains(b[c - 2]), mark(c - 2) == nil, r - e == 2, dets.contains(b[e]), ["one", "ones"].contains(b[r]), b[e + 1] != b[c - 1], kinds.contains(where: { $0.contains(b[c - 1]) && $0.contains(b[e + 1]) }) || kinds[4].contains(b[c - 1]) && content(b[e + 1]) else { return nil }
            return put(c - 2, c, c, e, r)
        }
        /// "Turn the tap off, I mean the gas", "Add the basil at the end, I mean the parsley"
        func particle(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard dets.contains(b[e]), (1...3).contains(r - e), b[(e + 1)...r].allSatisfy({ content($0) && !number($0) }) else { return nil }
            var q = c - 1
            if ["end", "start", "beginning", "top", "bottom", "back", "front", "side"].contains(b[q]), q - 2 > s, b[q - 1] == "the", ["at", "in", "on"].contains(b[q - 2]) {
                guard !["middle", "end", "start", "beginning", "top", "bottom", "back", "front", "side", "left", "right", "centre", "center", "corner"].contains(b[r]) else { return nil }
                q -= 2
            } else { guard particles.contains(b[q]), q > s else { return nil } }
            guard let d = (max(s + 1, q - 4)..<q).last(where: { dets.contains(b[$0]) }), q - d >= 2, open(d..<(c - 1)), b[(d + 1)..<q].allSatisfy({ content($0) && !Polish.isMonthOrDay($0) }), Polish.kind(b[r]) == nil, !Held.units.contains(b[r]), Lists.isChore(b[d - 1]) || handling.contains(b[d - 1]), b[(d + 1)..<q] != b[(e + 1)...r] else { return nil }
            return put(d, q, c, e, r)
        }
        /// "Liverpool won two nil, sorry, two one", "They're four love up, no, four one"
        func score(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            func pair(_ k: Int) -> Bool { k >= s && Swaps.score.contains(at(k)) && mark(k) == nil && (Swaps.score.contains(at(k + 1)) || ["all", "each"].contains(at(k + 1))) }
            let up = ["up", "down", "ahead"].contains(b[c - 1]), p = up ? c - 3 : c - 2
            guard pair(p), pair(e), r - e == 1 || up && r - e == 2 && b[r] == b[c - 1], p - 1 < s || !Swaps.score.contains(b[p - 1]) else { return nil }
            return put(p, r - e == 2 ? c : p + 2, c, e, r)
        }
        /// "two cups of stock, no, two and a half", "40 miles, no, nearer 50": what is counted stays.
        func unit(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            var k = e; let near = ["nearer", "about", "almost", "nearly", "roughly"].contains(b[e]) || ["closer", "more"].contains(b[e]) && ["to", "like"].contains(at(e + 1))
            if near { k += ["closer", "more"].contains(b[e]) ? 2 : 1 }
            var v = k; while v <= r, number(b[v]) { v += 1 }
            guard v > k else { return nil }
            var half = false
            // "eighty kilos, I mean, eighty five now", "sixty thousand, I mean, sixty five now", "five hundred and sixty dollars, sorry, five hundred and sixteen"
            if !near, c - 2 > s, open((c - 2)..<(c - 1)) {
                let tail = b[v..<(r + 1)].joined(separator: " "), goes = ["", "now", "at least", "at most", "or so", "in total", "already"].contains(tail), scale = ["thousand", "million", "billion"]
                if goes, scale.contains(b[c - 1]), number(b[c - 2]), !b[k..<v].contains(where: { scale.contains($0) || $0 == "hundred" }), b[c - 2] == b[k] || b[k].hasPrefix(b[c - 2] + "-") {
                    var x = w[c - 1]; x.text = bared(x.text)
                    var a = Array(w[..<(c - 2)]) + w[k..<v].map(plain) + [x]; a[a.count - 1].text = v > r ? bared(a[a.count - 1].text) + (mark(r).map { _ in String(w[r].text.last!) } ?? "") : a[a.count - 1].text
                    return a + w[v...]
                }
                let money = ["dollars", "euros", "pounds", "cents", "percent", "kilos", "grams", "miles", "kilometers", "kilometres", "meters", "metres", "feet", "degrees", "bucks", "yen", "francs"].contains(b[c - 1])
                let people = !tail.isEmpty && b[c - 1].hasSuffix("s") && content(b[c - 1]) && Kinds.isThing(b[c - 1]) && !Held.units.contains(b[c - 1]) || !tail.isEmpty && b[c - 1] == "people"
                if goes, money || people, number(b[c - 2]) {
                    var p = c - 2; while p > s, number(b[p - 1]) || b[p - 1] == "and" && p > s + 1 && number(b[p - 2]) && ["hundred", "thousand", "million"].contains(b[p - 2]), mark(p - 1) == nil { p -= 1 }
                    if p > s {
                        var x = w[c - 1]; x.text = bared(x.text); if v > r, mark(r) != nil { x.text += String(w[r].text.last!) }
                        return Array(w[..<p]) + w[k..<v].map(plain) + [x] + w[v...]
                    }
                }
            }
            if at(v) == "and", at(v + 1) == "a", ["half", "quarter"].contains(at(v + 2)) { half = true; v += 3 }
            guard v == r + 1, half || near, let u = (s + 1..<c).last(where: { number(b[$0 - 1]) && (Held.units.contains(b[$0]) || near && content(b[$0]) && !number(b[$0])) }), c - u <= 5, !b[(u + 1)..<c].contains(where: number), open((u - 1)..<(c - 1)) else { return nil }
            var p = u - 1; while p > s, number(b[p - 1]), mark(p - 1) == nil { p -= 1 }
            if near, p > s, ["about", "around", "roughly", "nearly", "almost"].contains(b[p - 1]) { p -= 1 }
            return put(p, u, c, e, r)
        }
        /// "Chill it for two hours, I mean overnight", "We'll be there in a week, no, tomorrow"
        func time(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard instead.contains(b[e]) || Polish.isMonthOrDay(b[e]), b[e] != "all" || ["day", "night", "week", "weekend", "morning", "afternoon", "evening", "month", "summer", "winter", "year"].contains(at(e + 1)),
                  ["until", "till"].contains(b[e]) || r - e <= 1, r - e <= 4, ["minutes", "minute", "hour", "hours", "night", "nights", "day", "days", "year", "years", "week", "weeks", "month", "months"].contains(b[c - 1]),
                  let p = (max(s, c - 5)..<(c - 1)).last(where: { ["for", "in"].contains(b[$0]) }), p > s, c - p >= 3, open(p..<(c - 1)), b[(p + 1)..<(c - 1)].allSatisfy({ number($0) || ["a", "an", "few", "couple", "of", "half", "about", "another"].contains($0) }) else { return nil }
            return put(p, c, c, e, r)
        }
        /// "We close at six on Fridays, no, at five": the day stays.
        func clock(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard ["at", "by", "from"].contains(b[e]), (1...3).contains(r - e), b[(e + 1)...r].allSatisfy({ number($0) || ["am", "pm", "a.m", "p.m", "noon", "midnight", "midday"].contains($0) }), let p = (s + 1..<max(s + 1, c - 2)).last(where: { b[$0] == b[e] && number(b[$0 + 1]) }) else { return nil }
            var q = p + 1; while q < c, number(b[q]) || ["am", "pm", "a.m", "p.m"].contains(b[q]) { q += 1 }
            guard q < c, open(p..<(c - 1)) else { return nil }
            let rest = b[q..<c]
            let f = rest.first!, l = rest.last!
            // "at ten at night, no, at midnight"
            if ["midnight", "noon", "midday"].contains(b[r]) || ["at night", "in the morning", "in the evening", "in the afternoon"].contains(b[(p + 1)..<c].drop(while: number).joined(separator: " ")) && r - e > 1 { return put(p, c, c, e, r) }
            var fits = false
            if rest.count == 1 { fits = day(f) || ["today", "tomorrow", "tonight", "daily"].contains(f) }
            if rest.count == 2 { fits = f == "on" && day(l) || ["every", "next", "this", "tomorrow"].contains(f) && (day(l) || ["morning", "day", "night", "evening", "afternoon"].contains(l)) }
            guard fits else { return nil }
            return put(p, q, c, e, r)
        }
        func day(_ s: String) -> Bool { Polish.isMonthOrDay(s) || s.hasSuffix("days") && Polish.isMonthOrDay(String(s.dropLast())) || ["weekdays", "weekends"].contains(s) }
        /// "I'll have fish and chips, no, sausage and mash"
        func pair(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard c - 3 >= s, ["and", "or"].contains(b[c - 2]), open((c - 3)..<(c - 1)), c - 3 == s || mark(c - 4) == nil, r - e == 2, b[e + 1] == b[c - 2], [c - 3, c - 1, e, r].allSatisfy({ content(b[$0]) && !(["not", "wait", "never"].contains(b[$0])) }) else { return nil }
            let doing = [c - 3, c - 1, e, r].map { w[$0].text.first?.isLowercase == true && Kinds.isDoing(b[$0]) && !Kinds.isThing(b[$0]) }
            guard Set(doing).count == 1, c - 3 == s || !(w[c - 4].text.first?.isUppercase == true && c - 4 > s && w[c - 3].text.first?.isUppercase == true), number(b[c - 3]) == number(b[e]), number(b[c - 1]) == number(b[r]) else { return nil }
            return put(c - 3, c, c, e, r)
        }
        /// "dark blue, no, black", "off white, no, cream": there is no dark black.
        func shade(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard e == r, c - 2 >= s, shades.contains(b[c - 2]), mark(c - 2) == nil, Kinds.colours.contains(b[c - 1]) || b[c - 1] == "cream", whole.contains(b[e]) || b[c - 2] == "off" && Kinds.colours.contains(b[e]) else { return nil }
            return put(c - 2, c, c, e, r)
        }
        /// "Item three is carried over, no, item four is", "Tom is coming, no, Anna is"
        func other(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard ["is", "are", "was", "were", "has", "will", "can", "does", "did"].contains(b[r]), ends(r), w[r].text.last != "?", (1...3).contains(r - e), let a = (s + 1..<c - 1).first(where: { b[$0] == b[r] }), a - s <= 4, open(s..<(c - 1)), r - e <= a - s + 1,
                  !b[s..<c].contains(where: { $0 == "not" || $0.hasSuffix("n't") || ["if", "when", "what", "who", "how", "why", "where", "that", "because", "think"].contains($0) }), !["it", "he", "she", "they", "we", "i", "you", "that", "this", "there", "not"].contains(b[e]), b[s..<a] != b[e..<r],
                  b[s] == b[e] || dets.contains(b[s]) && dets.contains(b[e]) || w[e].text.first?.isUppercase == true && !dets.contains(b[e]) && content(b[s]) else { return nil }
            var kept = Array(w[a..<c]); kept[kept.count - 1] = plain(kept[kept.count - 1]); kept[kept.count - 1].text += String(w[r].text.last!)
            var new = Array(w[e..<r]); new[0].text = Polish.capitalised(new[0].text)
            for k in new.indices { new[k].start = w[s].start; new[k].end = w[s].end }
            return Array(w[..<s]) + new + kept + w[(r + 1)...]
        }
        /// "Don't email them, scratch that, email them but not today": the "don't" is what is taken back.
        func negated(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard ["don't", "never"].contains(b[s]), c - s >= 2, c - s <= 7, b[s + 1] == b[e], open(s..<(c - 1)), Kinds.isDoing(b[e]) else { return nil }
            var next = Array(w[e..<n]); next[0].text = Polish.capitalised(next[0].text)
            return Array(w[..<s]) + next
        }
        /// "She plays guitar and sings, no, plays piano and sings", "dark green, no, light green": the first and the last word, or the last and its kind, are the same.
        func both(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard b[r] == b[c - 1] else { return nil }
            if r - e == 1, c - 2 >= s, mark(c - 2) == nil, b[e] != b[c - 2], content(b[r]), shades.contains(b[e]) && shades.contains(b[c - 2]) { return put(c - 2, c, c, e, r) }
            guard r - e >= 3, content(b[e]), let p = (max(s, c - 8)..<(c - 3)).last(where: { b[$0] == b[e] }), abs((c - p) - (r - e + 1)) <= 1, open(p..<(c - 1)), !b[p..<c].elementsEqual(b[e...r]) else { return nil }
            return put(p, c, c, e, r)
        }
        /// "We sell books and toys, no, just books"
        func only(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            // "Send both, no, sorry, only the blue one."
            if b[c - 1] == "both", ["just", "only"].contains(b[e]), r - e < 5, c - 1 > s, mark(c - 2) == nil { return put(c - 1, c, c, e, r) }
            guard ["just", "only"].contains(b[e]), r - e == 1, c - 3 > s, b[c - 2] == "and", open((c - 4)..<(c - 1)), b[r] == b[c - 3] || b[r] == b[c - 1] else { return nil }
            return put(c - 3, c, c, e, r)
        }
        /// "Number two, call Per, no, call Pia": the same doing with someone or something else, and only behind the last pause.
        func again(_ s: Int, _ c: Int, _ e: Int, _ r: Int) -> [Word]? {
            guard let p = (s..<(c - 1)).last(where: { mark($0) != nil }).map({ $0 + 1 }), p > s, c - p <= 5, c - p >= 2, b[p] == b[e], r > e, r - e <= 5, Kinds.isDoing(b[e]) && !Tidy.helpers.contains(b[e]) || b[e] == "not", b[(p + 1)..<c] != b[(e + 1)...r] else { return nil }
            return put(p, c, c, e, r)
        }
        /// "I like Fridays, or rather I like leaving on Fridays": said again as a whole.
        func clause(_ s: Int, _ c: Int, _ e: Int, _ cue: [String]) -> [Word]? {
            guard cue.suffix(2) == ["or", "rather"], !b[e..<n].prefix(12).contains("both"), c - s >= 3, c - s <= 8, open(s..<(c - 1)), has(Array(b[s..<(s + 2)]), e) else { return nil }
            var next = Array(w[e..<n]); next[0].text = Polish.capitalised(next[0].text)
            return Array(w[..<s]) + next
        }
    }
}
