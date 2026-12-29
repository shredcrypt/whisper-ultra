import Foundation

/// A whole thought said anew: "The show's on channel 4, wait, no, it's on Netflix.", "Use Postgres, actually no, stick with SQLite.",
/// "I think it was Leo, no, it was Max." `Repair` puts one thing in the place of another; here the sentence itself starts over.
extension Repair {
    private struct Turn { var i: Int, e: Int, strength: Int, words: [String] }          // the cue from `i` to `e`: 1 weak, 2 plain, 3 firm
    private static let turns: [([String], Int)] = [("i meant to say", 3), ("i mean to say", 3), ("on second thought", 3), ("on second thoughts", 3), ("i mean", 2), ("or rather", 3), ("i meant", 3), ("scratch that", 3), ("scrap that", 3), ("i'm lying", 3), ("i lied", 3), ("my bad", 2), ("my mistake", 3), ("hang on", 2), ("hold on", 2), ("or was it", 2),
        ("no", 3), ("nah", 3), ("nope", 3), ("wait", 2), ("sorry", 2), ("actually", 2), ("oops", 2), ("well", 1), ("or", 0), ("oh", 0), ("um", 0), ("uh", 0), ("uhm", 0), ("umm", 0), ("ah", 0), ("er", 0), ("erm", 0), ("hmm", 0)].map { ($0.0.split(separator: " ").map(String.init), $0.1) }
    private static let where_: Set<String> = ["on", "in", "at", "under", "behind", "next", "by", "inside", "outside", "near", "above", "below", "between", "over", "beside", "upstairs", "downstairs"]
    private static let short: Set<String> = ["on", "in", "at", "to", "for", "from", "with", "by", "about", "of"]
    private static let being: Set<String> = ["is", "are", "was", "were"]
    private static let adds: Set<String> = ["too", "also", "again", "first", "then", "either", "anyway", "both", "well"]

    static func restated(_ words: [Word]) -> [Word] {
        var w = words, n = 0
        while n < 6, let next = Anew(w).done() { w = next; n += 1 }
        return w
    }

    private struct Anew {
        let words: [Word], b: [String]
        init(_ words: [Word]) { self.words = words; b = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") } }
        /// The pause behind a word. "3 a.m. when nobody's online" goes on.
        func pause(_ k: Int) -> Character? {
            guard k >= 0, k < words.count else { return "." }
            if ["a.m.", "p.m."].contains(words[k].text.lowercased()), k + 1 < words.count, words[k + 1].text.first?.isLowercase == true { return nil }
            return Repair.mark(words[k])
        }
        func stops(_ k: Int) -> Bool { pause(k).map { ".?!…".contains($0) } ?? false }
        func at(_ k: Int) -> String { k >= 0 && k < b.count ? b[k] : "" }

        func turn(_ i: Int) -> Turn? {
            var e = i, s = 0, said: [String] = []
            while e < b.count, let t = Repair.turns.filter({ e + $0.0.count <= b.count && b[e..<(e + $0.0.count)].elementsEqual($0.0) }).max(by: { $0.0.count < $1.0.count }) {
                let to = e + t.0.count
                if t.0 == ["or"], !["wait", "actually", "no", "rather", "sorry"].contains(at(to)) { break }
                if t.0 == ["no"], pause(to - 1) == nil, ["one", "more", "longer", "problem", "way", "need", "idea", "matter", "worries", "doubt", "reason", "point"].contains(at(to)) { break }
                if t.0 == ["well"], !said.isEmpty || pause(to - 1) == nil { break }
                if t.0 == ["wait"], pause(to - 1) == nil, ["for", "until", "till", "a", "in", "and", "to"].contains(at(to)) { break }
                if t.0 == ["sorry"], pause(to - 1) == nil, ["for", "about", "to", "that", "if", "but"].contains(at(to)) { break }
                if t.0 == ["i", "mean"], ["it", "that", "well"].contains(at(to)), pause(to - 1) == nil, pause(to) != nil || at(to) != "it" { break }
                s = max(s, t.1); if t.1 > 0 || t.0 == ["or"] { said += t.0 }
                e = to
            }
            guard e > i, s > 0, e < b.count, pause(e - 1) != "?", pause(e - 1) != ":" else { return nil }
            if said.contains("or"), s < 3 { s = 3 }                                  // "or wait", "or actually"
            // Without a pause in front only what cannot be anything else.
            let paused = pause(i - 1) != nil, more = said.count > 1
            guard paused || more && s > 1 || said == ["sorry"] && at(e) == "between" && Polish.isPlan(at(i - 1)) || said == ["no"] && ["it's", "i'll", "they're", "it"].contains(at(e)) else { return nil }
            if ["said", "says", "say", "like", "goes", "yeah", "yes", "so", "and", "but", "i'm", "am", "is", "was", "answer"].contains(at(i - 1)), !(stops(i - 1) && said.suffix(2).elementsEqual(["to", "say"])) { return nil }
            return Turn(i: i, e: e, strength: s, words: said)
        }

        func done() -> [Word]? {
            guard b.count >= 5 else { return nil }
            if let w = strike() ?? forget() ?? size() ?? notThis() { return w }
            if let w = otherKind() ?? instead() ?? itself() ?? onceMore() { return w }
            if let w = otherWay() ?? noMore() { return w }
            var i = 2
            while i < b.count - 1 {
                guard let t = turn(i) else { i += 1; continue }
                if let w = made(t) { return w }
                i = t.e
            }
            return nil
        }
        private func joined(_ head: ArraySlice<Word>, _ new: [Word], _ tail: ArraySlice<Word>) -> [Word] {
            var new = new
            guard !new.isEmpty else { return Array(head) + tail }
            if head.isEmpty || head.last.map({ Repair.ends($0) }) == true { new[0].text = Polish.capitalised(new[0].text) }
            else if let f = new[0].text.first, f.isUppercase, let k = words.firstIndex(where: { $0.start == new[0].start }), k > 0, Repair.ends(words[k - 1]), !new[0].text.dropFirst().contains(where: \.isUppercase), EnglishWords.containsExactLowercase(Polish.bare(new[0].text)), !Polish.isMonthOrDay(Polish.bare(new[0].text)), new[0].text != "I", !new[0].text.hasPrefix("I'"), !new[0].text.hasPrefix("I’") { new[0].text = new[0].text.lowercased() }
            return Array(head) + new + tail
        }
        private func open(_ w: Word) -> Word { var w = w; while let l = w.text.last, ",.?!;:…—–-".contains(l) { w.text.removeLast() }; return w }
        private func closed(_ w: Word, like other: Word) -> Word { var x = open(w); x.text += String(other.text.reversed().prefix { ",.?!;:…".contains($0) }.reversed()); return x }

        /// "Order it for the plumber, not the plumber, the electrician", "text Mia, not Mia, text Maya"
        private func notThis() -> [Word]? {
            for n in b.indices.dropFirst(2) where at(n) == "not" && pause(n - 1) == "," && pause(n) == nil && !["wait", "sorry", "no", "actually", "uh", "um", "oh"].contains(at(n - 1)) {
                guard let c = (n + 1..<max(n + 1, min(b.count - 1, n + 5))).first(where: { pause($0) != nil }), pause(c) == "," else { continue }
                let x = Array(b[(n + 1)...c]), s = (0..<n).last(where: { $0 < n - 1 && stops($0) }).map { $0 + 1 } ?? 0
                func same(_ p: Int) -> Bool { x.indices.allSatisfy { at(p + $0) == x[$0] || $0 == x.count - 1 && $0 > 1 && ["one", "ones"].contains(x[$0]) && !Polish.isFunctionWord(at(p + $0)) } }
                guard n - x.count >= s, let p = (s...(n - x.count)).last(where: same) else { continue }
                // "She lives in Paris, Texas, not Paris, France.": the place and where it lies.
                if p + x.count < n, pause(p + x.count - 1) == ",", Polish.isNameLike(words[p + x.count].text), Polish.isNameLike(words[c + 1].text) { continue }
                let y = c + 1, small = Repair.small.contains(x[0]), name = x.count == 1 && Polish.isNameLike(words[c].text)
                // "text Maya": the verb came along.
                if p > s, at(y) == at(p - 1), y + 1 < b.count, p + x.count == n, small ? Repair.small.contains(at(y + 1)) : name && Polish.isNameLike(words[y + 1].text) { return joined(words[..<(p - 1)], Array(words[y...]), []) }
                guard small ? Repair.small.contains(at(y)) : name && Polish.isNameLike(words[y].text), let d = (y..<b.count).first(where: { pause($0) != nil }) else { continue }
                if p == s, p + x.count == n { return joined(words[..<p], Array(words[y...]), []) }                 // "The blue line, not the blue one, the green line goes …"
                guard d - y < 4, small || d == y, !b[y...d].contains(where: Repair.being.contains) else { continue }
                var new = Array(words[y...d]); let k = new.count - 1
                if p + x.count == n {
                    // The two pauses around it belonged to the correction.
                    if pause(d) == ",", ["about", "for", "on", "at", "in", "to", "by", "with", "from", "before", "after", "tomorrow", "today", "tonight"].contains(at(d + 1)) { new[k] = open(new[k]) }
                    return joined(words[..<p], new, words[(d + 1)...])
                }
                guard stops(d) || d == b.count - 1 else { continue }
                new[k] = open(new[k])
                return joined(words[..<p], new, words[(p + x.count)..<(n - 1)] + [closed(words[n - 1], like: words[d])] + words[(d + 1)...])
            }
            return nil
        }
        /// "grab oat milk no almond milk on your way back"
        private func otherKind() -> [Word]? {
            guard let i = (3..<max(3, b.count - 2)).first(where: { at($0) == "no" && at($0 + 2) == at($0 - 1) && at($0 + 1) != at($0 - 2) }), !Polish.isFunctionWord(at(i - 1)), !Polish.isFunctionWord(at(i - 2)), !Polish.isFunctionWord(at(i + 1)), !Polish.isPlan(at(i - 1)), pause(i + 1) == nil, pause(i) == nil, pause(i - 1) == nil || pause(i - 1) == ",",
                  !b[max(0, i - 6)..<i].contains(where: { ["is", "are", "was", "were", "have", "has", "had", "with", "there's", "there", "got", "no", "not", "but", "and"].contains($0) }), ["get", "grab", "buy", "order", "bring", "add", "pick", "use", "take", "want", "need", "send", "pack", "the", "a", "some", "up"].contains(at(i - 3)) else { return nil }
            return Array(words[..<(i - 2)]) + words[(i + 1)...]
        }
        /// "Can you pick up bread, actually never mind the bread, just get eggs.": the errand is another one.
        private func forget() -> [Word]? {
            for k in b.indices.dropFirst(3) where (at(k) == "forget" || at(k) == "never" && at(k + 1) == "mind" || at(k) == "skip") && Repair.small.contains(at(k + (at(k) == "never" ? 2 : 1))) {
                let d = k + (at(k) == "never" ? 2 : 1)
                guard let c = (d + 1..<max(d + 1, min(b.count - 2, d + 4))).first(where: { pause($0) != nil }), !stops(c) || pause(c) == ".", at(c + 1) == "just", Kinds.isDoing(at(c + 2)) || ["get", "bring", "do", "have"].contains(at(c + 2)), c + 3 < b.count, pause(c + 2) == nil else { continue }
                var i = k; while i > 0, ["actually", "no", "wait", "sorry", "oh", "um", "uh", "or", "well"].contains(at(i - 1)) { i -= 1 }
                let s = (0..<max(0, i - 1)).last { stops($0) }.map { $0 + 1 } ?? 0
                guard i > s + 1, pause(i - 1) != nil, let x = (s..<i).last(where: { at($0) == at(c) }), i - x <= 4, let v = (max(s, x - 4)..<x).last(where: { (Lists.doing.contains(at($0)) || ["get", "pick", "bring", "grab"].contains(at($0))) && ($0 == s || ["you", "please", "to", "and", "then", "i'll", "let's", "just"].contains(at($0 - 1)) || pause($0 - 1) != nil) }), !(v..<(i - 1)).contains(where: { pause($0) != nil }) else { continue }
                var rest = Array(words[(c + 1)...])
                if pause(i - 1) != "?", ["can", "could", "would", "will"].contains(where: b[s..<v].contains), let q = rest.firstIndex(where: { Repair.ends($0) }), rest[q].text.last == "." { rest[q].text = String(rest[q].text.dropLast()) + "?" }
                return joined(words[..<v], rest, [])
            }
            return nil
        }
        private static let sizes: Set<String> = ["small", "medium", "large", "smaller", "larger", "smallest", "biggest", "mini", "regular"]
        /// "I want the large size, no, medium, the large one swamps me."
        private func size() -> [Word]? {
            for i in b.indices.dropFirst(3) where at(i - 1) == "size" && Self.sizes.contains(at(i - 2)) {
                guard let t = turn(i), t.strength > 1, Self.sizes.contains(at(t.e)), at(t.e) != at(i - 2), pause(t.e) != nil else { continue }
                var w = words[t.e]; w.text = open(w).text
                return Array(words[..<(i - 2)]) + [w, closed(words[i - 1], like: words[t.e])] + words[(t.e + 1)...]
            }
            return nil
        }
        /// "We should cancel. Actually, scratch that, let's postpone.": `obeyCue` takes it from there.
        private func strike() -> [Word]? {
            guard let k = (3..<max(3, b.count - 2)).first(where: { ["scratch", "scrap"].contains(at($0)) && at($0 + 1) == "that" && pause($0 + 1) != nil && pause($0 - 1) != nil }) else { return nil }
            var i = k; while i > 0, ["actually", "no", "wait", "sorry", "oh", "um", "uh", "well", "okay"].contains(at(i - 1)) { i -= 1 }
            guard i < k, stops(i - 1), i > 0 else { return nil }
            var cue = words[k]; cue.text = Polish.capitalised(cue.text)
            return Array(words[..<i]) + [cue] + words[(k + 1)...]
        }
        /// "The onboarding flow is, uh, it's way too long."
        private func itself() -> [Word]? {
            guard let i = (2..<max(2, b.count - 3)).first(where: { at($0) == "is" && ["uh", "um", "uhm", "umm", "er", "erm"].contains(at($0 + 1)) && at($0 + 2) == "it's" }), !Polish.isFunctionWord(at(i - 1)), pause(i - 1) == nil, pause(i + 2) == nil,
                  !["thing", "problem", "point", "truth", "issue", "reason", "question", "answer", "fact", "deal", "catch", "idea", "trouble", "difference", "news", "bottom", "line", "feeling", "guess", "bet", "opinion", "worry", "concern", "good", "bad", "best", "worst", "funny", "it"].contains(at(i - 1)) else { return nil }
            var is_ = words[i]; is_ = open(is_)
            return Array(words[..<i]) + [is_] + words[(i + 3)...]
        }
        /// "Make the header blue, make it dark green instead."
        private func instead() -> [Word]? {
            for j in b.indices.dropFirst(4) where at(j + 1) == "it" && j + 3 < b.count {
                guard let q = (max(0, j - 9)..<(j - 3)).last(where: { at($0) == at(j) }), Repair.small.contains(at(q + 1)), Kinds.isDoing(at(j)) else { continue }
                var o = j; while o > q, Repair.turns.contains(where: { $0.0 == [at(o - 1)] }) { o -= 1 }
                guard o - q >= 4, o - q <= 6, Kinds.colours.contains(at(o - 1)) || ["bigger", "smaller", "larger", "wider", "bold", "italic", "darker", "lighter", "shorter", "longer", "left", "right"].contains(at(o - 1)),
                      let c = (j + 2..<max(j + 2, min(b.count, j + 7))).first(where: { at($0) == "instead" }), c > j + 2, !(q..<(o - 1)).contains(where: { pause($0) != nil }), !b[(j + 2)..<c].contains(where: Polish.isFunctionWord) else { continue }
                var new = Array(words[(j + 2)..<c]); new[new.count - 1] = closed(new[new.count - 1], like: words[c])
                return Array(words[..<(o - 1)]) + new + words[(c + 1)...]
            }
            return nil
        }

        private func made(_ t: Turn) -> [Word]? {
            let i = t.i, e = t.e
            let s = (0..<max(0, i - 1)).last { stops($0) }.map { $0 + 1 } ?? 0
            let c = (e..<b.count).first { pause($0) != nil } ?? b.count - 1, stop = (e..<b.count).first { stops($0) } ?? b.count - 1
            guard i - s >= 2, i - s <= 26, pause(i - 1) != "?" || ["can", "could", "would", "will"].contains(at(s)) else { return nil }
            let new = Array(b[e...c])
            if let w = otherDay(t, s, stop) ?? sameWay(t) { return w }
            if at(e) == "don't", let w = sameVerb(t, s, c, stop) { return w }
            if new.contains("not") || new.contains(where: { $0.hasSuffix("n't") }), !b[s..<i].contains(where: { $0.hasSuffix("n't") || $0 == "not" }) { return nil }
            if new.contains("other"), new.contains("way") { return nil }
            // Everything from `p` to the cue gives way to the new words from `q` on; `keep`: words of the old sentence that still follow.
            func put(_ p: Int, _ q: Int, to: Int? = nil, keep: Range<Int>? = nil) -> [Word] {
                let to = to ?? c
                var fresh = Array(words[q...to]), rest = keep.map { Array(words[$0]) } ?? []
                if !rest.isEmpty { let l = words[to]; fresh[fresh.count - 1] = open(l); rest[rest.count - 1] = closed(rest[rest.count - 1], like: l) }
                if pause(i - 1) == "?", stops(to) { if rest.isEmpty { fresh[fresh.count - 1] = closed(fresh[fresh.count - 1], like: words[i - 1]) } else { rest[rest.count - 1] = closed(rest[rest.count - 1], like: words[i - 1]) } }
                return joined(words[..<p], fresh + rest, words[(to + 1)...])
            }
            return like(t, s, c, stop, put) ?? sameVerb(t, s, c, stop) ?? makeThat(t, s, c, put) ?? itsPlace(t, s, c, put) ?? laterOn(t, s, c, stop) ?? again(t, s, c, stop, put) ?? place(t, s, c, stop, put) ?? howMuch(t, s, c, stop, put) ?? otherPlan(t, s, c, stop)
        }
        /// "Friday I'm seeing the vet. I mean Saturday I'm seeing the vet.": the day was wrong, the rest is said once more.
        private func otherDay(_ t: Turn, _ s: Int, _ stop: Int) -> [Word]? {
            let i = t.i, e = t.e
            guard t.strength > 1 else { return nil }
            if Self.days.contains(at(s)), Self.days.contains(at(e)), at(s) != at(e), pause(e) == nil || pause(e) == ",", i - s >= 3, stop - e >= i - s - 1, b[(s + 1)..<i].elementsEqual(b[(e + 1)..<(e + i - s)]) { return joined(words[..<s], Array(words[e...stop]), words[(stop + 1)...]) }
            // "Tell them the answer is yes. Sorry, I meant to say the answer is not yet."
            if t.words.suffix(2).elementsEqual(["to", "say"]), stop - e >= 3, let p = (s..<max(s, i - 3)).last(where: { b[$0..<($0 + 3)].elementsEqual(b[e..<(e + 3)]) }) { return joined(words[..<p], Array(words[e...stop]), words[(stop + 1)...]) }
            return nil
        }
        /// "I'm calling about, sorry, writing about the dishwasher"
        private func sameWay(_ t: Turn) -> [Word]? {
            let i = t.i, e = t.e
            guard t.strength > 1, i > 2, e + 2 < b.count, pause(i - 1) == ",", pause(e) == nil, pause(e + 1) == nil, pause(i - 2) == nil, at(i - 1) == at(e + 1), Repair.short.contains(at(e + 1)), at(i - 2) != at(e), at(i - 2).hasSuffix("ing") && at(e).hasSuffix("ing") || at(i - 2).hasSuffix("ed") && at(e).hasSuffix("ed"), at(e).count > 4 else { return nil }
            return joined(words[..<(i - 2)], Array(words[e...]), [])
        }
        /// "and another one, uh, another one out by the ring road"
        private func onceMore() -> [Word]? {
            for i in b.indices.dropFirst(2) where ["uh", "um", "er", "erm", "uhm", "umm"].contains(at(i)) && pause(i - 1) == "," {
                var e = i; while ["uh", "um", "er", "erm", "uhm", "umm"].contains(at(e)) { e += 1 }
                guard let n = (2...5).last(where: { i - $0 >= 0 && e + $0 < b.count && b[(i - $0)..<i].elementsEqual(b[e..<(e + $0)]) }), !(i - n..<(i - 1)).contains(where: { pause($0) != nil }), !(e..<(e + n)).contains(where: { pause($0) != nil }), !b[e..<(e + n - 1)].contains(where: Polish.isNumber), !Polish.isNumber(at(e + n)), !Polish.isNumber(at(e + n - 1)) || at(e + n - 1) == "one" else { continue }
                return joined(words[..<(i - n)], Array(words[e...]), [])
            }
            return nil
        }
        /// "Please print, uh, email the boarding passes"
        private func otherWay() -> [Word]? {
            let ways: Set<String> = ["email", "text", "call", "message", "phone", "print", "send", "forward", "fax", "post", "mail", "dm", "ping", "ring"]
            for i in b.indices.dropFirst() where ["uh", "um", "er", "erm"].contains(at(i)) && pause(i - 1) == "," && ways.contains(at(i - 1)) && ways.contains(at(i + 1)) && at(i - 1) != at(i + 1) && pause(i + 1) == nil {
                guard i + 3 < b.count, i == 1 || stops(i - 2) || ["please", "to", "you", "just", "i'll", "let's"].contains(at(i - 2)), Repair.small.contains(at(i + 2)) || Polish.isNameLike(words[i + 2].text) else { continue }
                return joined(words[..<(i - 1)], Array(words[(i + 1)...]), [])
            }
            return nil
        }
        /// "One, lock the windows, two, set the alarm, three, sorry, no, that's it.": there is no third.
        private func noMore() -> [Word]? {
            var i = b.count - 1
            guard i > 6, ["it", "all"].contains(b[i]), b[i - 1] == "that's" else { return nil }
            i -= 1; let that = i
            while i > 0, ["sorry", "no", "wait", "actually", "oh", "uh", "um", "nope"].contains(b[i - 1]) { i -= 1 }
            let counts = ["two", "three", "four", "five", "six", "seven", "eight"]
            guard i < that, let k = counts.firstIndex(of: at(i - 1)), pause(i - 2) != nil, k == 0 ? b[..<(i - 2)].contains("one") : b[..<(i - 2)].contains(counts[k - 1]) else { return nil }
            var out = Array(words[..<(i - 1)]); out[out.count - 1] = closed(out[out.count - 1], like: words[b.count - 1])
            return out
        }
        private static let parts: Set<String> = ["start", "end", "beginning", "middle", "top", "bottom", "front", "back", "spring", "summer", "autumn", "fall", "winter", "morning", "afternoon", "evening"]
        private static let days: Set<String> = Set("mondays tuesdays wednesdays thursdays fridays saturdays sundays monday tuesday wednesday thursday friday saturday sunday january february march april may june july august september october november december".split(separator: " ").map(String.init))
        /// "the rent by the first, I mean the fifth", "at the start of the week, or rather the end", "Mondays and Wednesdays, sorry, Mondays and Thursdays"
        private func like(_ t: Turn, _ s: Int, _ c: Int, _ stop: Int, _ put: Put) -> [Word]? {
            let i = t.i, e = t.e
            guard t.strength > 1, i - s > 3 else { return nil }
            if at(e) == "the" {
                let new = at(e + 1)
                func ordinal(_ k: Int) -> Int? { k < b.count && Repair.isOrdinal(b[k...k]) ? k + 1 : k + 1 < b.count && at(k).hasSuffix("ty") && Polish.isNumber(at(k)) && Repair.isOrdinal(b[(k + 1)...(k + 1)]) ? k + 2 : nil }
                if let to = ordinal(e + 1), to == c + 1 || at(to) == "of", let o = [i - 2, i - 3].first(where: { $0 > s && at($0) == "the" && ordinal($0 + 1) == i }), !b[o..<i].elementsEqual(b[e..<to]), !["first", "second", "last"].contains(at(i - 1)) || ["by", "on", "before", "after", "until", "from", "to", "of"].contains(at(o - 1)) {
                    var w = put(o, e, to - 1, nil)
                    if at(to) == "of" { w[o + to - 1 - e] = open(w[o + to - 1 - e]) }
                    return w
                }
                if c == e + 1, Self.parts.contains(new), let p = (max(s, i - 6)..<(i - 2)).last(where: { at($0) == "the" && Self.parts.contains(at($0 + 1)) && at($0 + 2) == "of" }), at(p + 1) != new { return put(p, e, nil, (p + 2)..<i) }
            }
            if c == e + 2, at(e + 1) == "and", at(i - 2) == "and" {
                let four = [at(i - 3), at(i - 1), at(e), at(c)]
                if four.allSatisfy(Self.days.contains) || Set(four).count == 3 && [i - 3, i - 1, e, c].allSatisfy({ Polish.isNameLike(words[$0].text) }) { return put(i - 3, e, nil, nil) }
            }
            // "Add milk to the list, actually oat milk."
            if stops(c), (1...2).contains(c - e), !Polish.isFunctionWord(at(e)), !Polish.isPlan(at(e)), Kinds.isThing(at(c)), b[s..<i].filter({ $0 == at(c) }).count == 1, let k = (s + 1..<(i - 1)).first(where: { at($0) == at(c) }), Polish.isFunctionWord(at(k - 1)) || Lists.doing.contains(at(k - 1)), !(k..<(i - 1)).contains(where: { pause($0) != nil }), Polish.isFunctionWord(at(k + 1)) { return put(k, e, nil, (k + 1)..<i) }
            return nil
        }
        /// "Ping Omar about the leak, or rather ping Priya.": the rest stays. "Reply to all, no, just reply to Jonas."
        private func sameVerb(_ t: Turn, _ s: Int, _ c: Int, _ stop: Int) -> [Word]? {
            let i = t.i, e = t.e
            guard t.strength > 1 else { return nil }
            // "Delete the old branch, wait, don't delete it yet"
            if at(e) == "don't", e + 2 <= c, at(e + 1) == at(s), ["it", "them", "him", "her"].contains(at(e + 2)), i - s >= 2, i - s <= 6, Kinds.isDoing(at(s)), !(s..<(i - 1)).contains(where: { pause($0) != nil }), Repair.small.contains(at(s + 1)) || Polish.isNameLike(words[s + 1].text), !b[(s + 2)..<i].contains(where: Polish.isFunctionWord), !b[s..<i].contains(where: Polish.isPlan) {
                var thing = Array(words[(s + 1)..<i]); thing[thing.count - 1] = closed(thing[thing.count - 1], like: words[e + 2])
                return joined(words[..<s], Array(words[e...(e + 1)]) + thing, words[(e + 3)...])
            }
            let q = at(e) == "just" ? e + 1 : e
            guard q < c, let p = (s..<(i - 2)).first(where: { at($0) == at(q) }), p == s || ["you", "please", "to", "should", "must", "will", "i'll", "could", "can", "let's", "just"].contains(at(p - 1)), Kinds.isDoing(at(q)) || ["have", "let", "get", "ask", "tell", "ping", "invite"].contains(at(q)), !b[q...c].contains(where: { Repair.adds.contains($0) }), !(p..<(i - 1)).contains(where: { pause($0) != nil }) else { return nil }
            if q > e {
                guard ["to", "with", "for"].contains(at(p + 1)), at(q + 1) == at(p + 1), i - p <= 4 else { return nil }
                return joined(words[..<p], Array(words[e...]), [])
            }
            func whom(_ k: Int, _ end: Int) -> Int? {
                guard k < end else { return nil }
                if Polish.isNameLike(words[k].text) { return k + 1 }
                guard Repair.small.contains(at(k)), k + 1 < end, !Polish.isFunctionWord(at(k + 1)), !Polish.isPlan(at(k + 1)) else { return nil }
                return k + 2
            }
            guard let old = whom(p + 1, i), old < i, whom(q + 1, c + 1) == c + 1, Polish.isNameLike(words[p + 1].text) == Polish.isNameLike(words[q + 1].text), !b[(p + 1)..<old].elementsEqual(b[(q + 1)...c]),
                  ["to", "about", "for", "with", "on", "at", "in", "by", "from", "if", "that", "the", "a", "an", "my", "our", "your", "tomorrow", "tonight", "today", "before", "after"].contains(at(old)) || ["have", "let"].contains(at(q)) && Kinds.isDoing(at(old)) || Polish.isPlan(at(old)) else { return nil }
            var new = Array(words[(q + 1)...c]), rest = Array(words[old..<i])
            // "Ask Dad if he's driving us, or no, ask Mum": that was about him.
            if Polish.isNameLike(words[p + 1].text), rest.contains(where: { ["he", "she", "he's", "she's", "he'll", "she'll", "his", "her", "him"].contains(Polish.bare($0.text).replacingOccurrences(of: "’", with: "'")) }) { return nil }
            new[new.count - 1] = open(new[new.count - 1])
            rest[rest.count - 1] = closed(rest[rest.count - 1], like: pause(i - 1) == "?" && stops(c) ? words[i - 1] : words[c])
            return joined(words[..<(p + 1)], new + rest, words[(c + 1)...])
        }
        /// "Offer them a ten percent discount, no, make that a free night."
        private func makeThat(_ t: Turn, _ s: Int, _ c: Int, _ put: Put) -> [Word]? {
            let i = t.i, e = t.e
            // "milk, eggs, no, make that oat milk, eggs and coffee": one thing on a list.
            if t.strength > 1, at(e) == "make", at(e + 1) == "that", c == e + 3, !Polish.isFunctionWord(at(e + 2)), !Polish.isPlan(at(e + 2)), !stops(c) || c == b.count - 1, let k = (max(0, i - 5)..<i).last(where: { at($0) == at(c) && pause($0) != nil && pause($0 - 1) != nil }), (k..<i).allSatisfy({ pause($0) == "," || $0 + 1 < i }) {
                let between = Array(b[(k + 1)..<i])
                if !between.isEmpty, c + between.count < b.count, Array(b[(c + 1)...(c + between.count)]) == between { return joined(words[..<k], Array(words[(e + 2)...]), []) }
                var new = Array(words[(e + 2)...c]); new[1] = closed(new[1], like: words[k])
                var rest = Array(words[(k + 1)..<i]); if let l = rest.last { rest[rest.count - 1] = closed(l, like: words[c]) } else { new[1] = closed(new[1], like: words[c]) }
                return joined(words[..<k], new + rest, words[(c + 1)...])
            }
            guard t.strength > 1, at(e) == "make", at(e + 1) == "that", e + 2 <= c, at(e + 2) == "all" || Repair.small.contains(at(e + 2)) && e + 3 <= c, plans(e + 2, c + 1).first?.from != e + 2, let old = plans(s, i).last, old.from > s + 1, i - old.to <= 2, !(old.from..<(i - 1)).contains(where: { pause($0) != nil }), !b[old.to..<i].contains(where: { Polish.isFunctionWord($0) && $0 != "off" }) else { return nil }
            let from = Repair.small.contains(at(old.from - 1)) ? old.from - 1 : old.from
            guard from > s, !["on", "at", "by", "in", "for", "from", "until"].contains(at(from - 1)) else { return nil }
            return put(from, e + 2, nil, at(old.to) == "off" && old.to + 1 == i ? old.to..<i : nil)
        }
        private typealias Put = (Int, Int, Int?, Range<Int>?) -> [Word]

        /// Numbers, or days and times: where they stand between two words.
        private func plans(_ from: Int, _ to: Int) -> [Repair.Run] { Repair.runs(b, from, to) }

        private func onDay(_ p: Int, _ to: Int) -> Bool { p < to && plans(p + 1, to + 1).first.map { $0.isDay && $0.from == p + 1 && $0.to == to + 1 } == true }
        /// "on the fridge", "upstairs", "on Netflix"; but not "in trouble", "in great condition", "on Monday"
        private func somewhere(_ p: Int, _ to: Int) -> Bool {
            if p == to { return at(p).hasSuffix("stairs") || at(p).hasSuffix("side") }
            guard p < to, !plans(p, to + 1).contains(where: { $0.isDay }), let k = (p + 1...to).first(where: { !Repair.where_.contains(at($0)) && !["to", "of"].contains(at($0)) }) else { return false }
            return Repair.small.contains(at(k)) || Polish.isNameLike(words[k].text) || Polish.isNumber(at(k)) || Polish.isNumber(at(to)) || ["front", "back", "top"].contains(at(k))
        }
        /// "The wifi password is on the fridge, no, it's on the router.", "The party starts at seven, wait, it's eight."
        private func itsPlace(_ t: Turn, _ s: Int, _ c: Int, _ put: Put) -> [Word]? {
            let i = t.i, e = t.e
            guard t.strength > 1 else { return nil }
            var q = e
            if ["it's", "they're", "he's", "she's", "that's"].contains(at(e)) { q = e + 1 } else if ["it", "they", "he", "she"].contains(at(e)), Repair.being.contains(at(e + 1)) { q = e + 2 } else { return nil }
            guard q <= c, !b[q...c].contains(where: { Repair.adds.contains($0) || ["because", "but", "if", "really", "so", "just"].contains($0) }) else { return nil }
            // "The server has 16 gigs of RAM, wait, it's 32."
            if let new = plans(q, c + 1).first, new.from == q, new.to == c + 1 || new.to == c && at(c) == "o'clock" {
                let was = plans(s, i).filter { $0.isDay == new.isDay }
                guard was.count == 1, was[0].from > s + 1, i - was[0].to <= 4, !(was[0].from..<(i - 1)).contains(where: { pause($0) != nil }), !b[was[0].from..<was[0].to].elementsEqual(b[new.from..<new.to]), !["the", "a", "an"].contains(at(was[0].from - 1)), !["first", "one"].contains(at(was[0].from)) else { return nil }
                return put(was[0].from, q, nil, was[0].to < i ? was[0].to..<i : nil)
            }
            guard let v = (s + 1..<i).last(where: { Repair.being.contains(at($0)) || at($0).hasSuffix("'s") && !["it's", "let's", "that's", "what's"].contains(at($0)) && $0 + 1 < i && Repair.where_.contains(at($0 + 1)) || ["it's", "they're"].contains(at($0)) }) ?? (["it's", "they're"].contains(at(s)) ? s : nil), v + 1 < i, i - v <= 9, !(v..<(i - 1)).contains(where: { pause($0) != nil }) else { return nil }
            let old = at(v + 1), first = at(q)
            if Repair.where_.contains(old), Repair.where_.contains(first), c > q || first.hasSuffix("stairs") || first.hasSuffix("side"), !b[(v + 1)..<i].elementsEqual(b[q...c]), somewhere(q, c) && somewhere(v + 1, i - 1) || old == first && onDay(q, c) && onDay(v + 1, i - 1) { return put(v + 1, q, nil, nil) }
            return nil
        }

        /// "Assign it to Noah, ah no, Noah's swamped, assign it to Zoe.": the reason first, then the same thing anew.
        private func laterOn(_ t: Turn, _ s: Int, _ c: Int, _ stop: Int) -> [Word]? {
            guard t.strength == 3, c < stop, pause(c) == ",", stop - c >= 4, t.i - s >= 4, t.i - s <= 10, b[(c + 1)...].prefix(3).elementsEqual(b[s...].prefix(3)), !Polish.isFunctionWord(at(s)) else { return nil }
            return joined(words[..<s], Array(words[t.e...]), [])
        }

        private static let thinking: Set<String> = ["think", "thought", "guess", "believe", "and", "but", "so", "say", "that", "because"]
        /// "I think it was Leo who said it, no, it was Max.", "Jack is first, no, Emma is first.", "Say I'm late, no, say I've parked."
        private func again(_ t: Turn, _ s: Int, _ c: Int, _ stop: Int, _ put: Put) -> [Word]? {
            let i = t.i, e = t.e, new = Array(b[e...c]), n = new.count
            guard t.strength > 1, n >= 2 else { return nil }
            func alike(_ p: Int, _ from: Int) -> Int { var k = 0; while p + k < i, from + k <= c, at(p + k) == at(from + k) { k += 1 }; return k }
            // "Let's leave at 7 so we get there by 9, no, let's leave at 6."
            if n >= 4, stops(c), alike(s, e) >= 3 {
                let k = alike(s, e), from = s + k
                if e + k <= c, let old = plans(from, i).first, old.from == from, let now = plans(e + k, c + 1).first, now.from == e + k, now.to == c + 1, old.to < i, ["so", "because", "since", "before", "after", "if", "when", "with", "and"].contains(at(old.to)), pause(old.to - 1) == nil { return put(from, e + k, nil, old.to..<i) }
            }
            // "The package was supposed to arrive on Monday, I mean it was supposed to arrive on Friday"
            if ["it", "they", "he", "she", "we", "that"].contains(new[0]), n >= 4, let p = (s + 1..<max(s + 1, min(i - 2, s + 8))).first(where: { alike($0, e + 1) >= 2 && !Repair.short.contains(at($0)) }), !b[s..<p].contains(where: { [",", "if", "when"].contains($0) }), case let k = alike(p, e + 1), p + k < i, e + 1 + k <= c, Polish.isPlan(at(p + k)) && Polish.isPlan(at(e + 1 + k)) || Kinds.isDoing(at(p + k)) && Kinds.isDoing(at(e + 1 + k)) && t.strength == 3 || Polish.isNameLike(words[p + k].text) && Polish.isNameLike(words[e + 1 + k].text), i - p <= n + 4 { return put(p, e + 1, nil, nil) }
            // "I think it was Leo who said it, no it was Max."
            if new.starts(with: ["it", "was"]) || new.starts(with: ["it", "is"]) || new[0] == "it's", n <= 6, let p = (s..<(i - 2)).last(where: { at($0) == new[0] && alike($0, e) >= (new[0] == "it's" ? 1 : 2) && ($0 == s || Self.thinking.contains(at($0 - 1))) }), case let k = p + alike(p, e), k < i, e + alike(p, e) <= c, Polish.isNameLike(words[k].text), Polish.isNameLike(words[e + alike(p, e)].text), !new.contains("because") { return put(p, e, nil, nil) }
            // "Jack is presenting first, no, Emma is presenting first."
            if t.strength == 3 || t.words.contains("sorry") || t.words.contains("mean"), pause(i - 1) != "?" {
                var k = 0; while k < n - 1, i - 1 - k > s, at(i - 1 - k) == new[n - 1 - k] { k += 1 }
                if k >= 3, n - k <= 3, i - k - s <= 3, stops(c), Polish.isNameLike(words[e].text), Polish.isNameLike(words[s].text), Tidy.helpers.contains(new[n - k]) || new[n - k].hasSuffix("s") { return put(s, e, nil, nil) }
            }
            // "Say I'm running late, no, say I've just parked."
            if new[0] == "say" || new[0] == "write" || new[0] == "ask", at(s) == new[0], n >= 3, t.strength == 3, !new.contains(where: Repair.adds.contains), !["it", "that", "nothing", "yes", "no"].contains(new[1]) { return put(s, e, nil, nil) }
            return nil
        }

        /// "deployed to production. Well, to staging, not production yet.", "Dinner's at ours, actually let's do it at Jake's.", "to user count, no, call it active users"
        private func place(_ t: Turn, _ s: Int, _ c: Int, _ stop: Int, _ put: Put) -> [Word]? {
            let i = t.i, e = t.e
            // The trailing "rather" or "actually" was part of the cue.
            var close = c; if close > e + 1, ["rather", "actually", "instead"].contains(at(close)) { close -= 1 }
            func put2(_ p: Int, _ q: Int) -> [Word] {
                guard close < c else { return put(p, q, nil, nil) }
                var w = words; w[close] = closed(w[close], like: w[c]); if pause(c) == ",", Repair.short.contains(at(c + 1)) { w[close] = open(w[close]) }
                return joined(w[..<p], Array(w[q...close]), w[(c + 1)...])
            }
            if t.strength == 1 || t.words == ["i", "mean"] && close < c, Repair.short.contains(at(e)), close - e >= 1, close - e <= 5, let p = (max(s + 1, i - 6)..<i).last(where: { Repair.short.contains(at($0)) }), at(p) == at(e), !(p..<(i - 1)).contains(where: { pause($0) != nil }), !b[p..<i].elementsEqual(b[e...close]), !b[e...close].contains(where: { Tidy.subjects.contains($0) || Tidy.helpers.contains($0) || ["least", "example", "once", "me", "now", "first", "be", "sure", "fact", "course", "way", "sense", "respect", "hand", "most", "some", "honest", "say", "instance", "starters"].contains($0) && !($0 == "some" && at(i - 1) == "this") }) { return put2(p, e) }
            if at(e) == "let's", ["do", "make", "have"].contains(at(e + 1)), at(e + 2) == "it", Repair.short.contains(at(e + 3)), c > e + 3, t.strength > 1, let p = (s + 1..<i).last(where: { Repair.short.contains(at($0)) }), at(p) == at(e + 3), i - p <= 6, !["i", "we", "they"].contains(at(s)) { return put(p, e + 3, nil, nil) }
            if ["call", "name", "make"].contains(at(e)), at(e + 1) == "it", c > e + 1, c - e <= 5, t.strength > 1, ["rename", "call", "name", "title", "change", "label"].contains(where: b[s..<i].contains), let p = (s + 2..<i).last(where: { ["to", "as"].contains(at($0)) }), i - p <= 5, !Polish.isFunctionWord(at(e + 2)) || ["the", "a"].contains(at(e + 2)), at(e) != "make" || Kinds.colours.contains(at(c)) && Kinds.colours.contains(at(i - 1)) { return put(p + 1, e + 2, nil, nil) }
            // "The backup is at midnight. No, make it 3 a.m. when nobody's online."
            if at(e) == "make", ["it", "that"].contains(at(e + 1)), let now = plans(e + 2, c + 1).first, now.from == e + 2, now.to <= c, ["when", "because", "since", "so", "if", "before", "after", "while"].contains(at(now.to)), t.strength > 1, let was = plans(s, i).last, was.to == i, was.from > s, was.isDay == now.isDay || b[(was.from)..<i].contains(where: { ["midnight", "noon", "midday"].contains($0) }) { return put(was.from, e + 2, nil, nil) }
            // "at five, sorry, between five and six"
            if at(e) == "between", t.strength > 1, c - e >= 3, let now = plans(e + 1, c + 1).first, now.from == e + 1, at(now.to) == "and", let was = plans(s, i).last, was.to == i, !was.isDay, was.from > s { return put(["at", "around", "about"].contains(at(was.from - 1)) ? was.from - 1 : was.from, e, nil, nil) }
            // "the cafe on the corner, I mean the one by the station"
            if at(e) == "the", at(e + 1) == "one", e + 3 <= c, t.strength > 1, Repair.short.contains(at(e + 2)) || ["near", "next", "behind", "opposite"].contains(at(e + 2)), let p = (s + 2..<i).last(where: { Repair.short.contains(at($0)) || ["near", "next", "behind", "opposite"].contains(at($0)) }), p > s + 1, i - p <= 5, i - p >= 2, !Polish.isFunctionWord(at(p - 1)), !b[p..<i].contains(where: { Tidy.helpers.contains($0) }), !b[e...stop].contains(where: Repair.being.contains), (max(s, p - 4)..<(p - 1)).contains(where: { ["the", "a", "that", "this"].contains(at($0)) }) { return put(p, e + 2, nil, nil) }
            // "grab coffee, well, tea, and then head back"
            if t.words == ["well"], c == e, pause(i - 1) == ",", pause(c) == "," || stops(c), Kinds.isThing(at(e)), Kinds.isThing(at(i - 1)), !Polish.isFunctionWord(at(e)), !Polish.isPlan(at(e)), !Polish.isPlan(at(i - 1)), at(e) != at(i - 1), Repair.small.contains(at(i - 2)) || Lists.doing.contains(at(i - 2)) { return put(i - 1, e, nil, nil) }
            // "Let's do sushi tonight, wait, no, tacos."
            if t.strength == 3, c == e, stops(c), ["tonight", "today", "tomorrow"].contains(at(i - 1)), i - 3 > s - 1, !Polish.isFunctionWord(at(i - 2)), !Polish.isPlan(at(e)), !Polish.isFunctionWord(at(e)), !["nevermind", "impossible", "sorry", "thanks", "nothing", "nobody", "everything", "never"].contains(at(e)), Kinds.isThing(at(e)), Kinds.isThing(at(i - 2)), ["do", "get", "have", "order", "make", "eat", "cook", "want", "for", "buy", "grab"].contains(at(i - 3)) { return put(i - 2, e, nil, (i - 1)..<i) }
            return nil
        }

        /// "for a week, well, nearly two weeks now", "about 30 euros, no, more like 40 on the taxi", "for twelve people. Sorry, fourteen, two more just joined."
        private func p0(_ i: Int) -> Int { max(0, i - 3) }
        private func howMuch(_ t: Turn, _ s: Int, _ c: Int, _ stop: Int, _ put: Put) -> [Word]? {
            let i = t.i, e = t.e, near: Set<String> = ["nearly", "almost", "about", "around", "only", "maybe", "closer", "to", "more", "like", "over", "under", "roughly", "probably", "just"]
            var q = e; while q < c, near.contains(at(q)) { q += 1 }
            // "twice a day, well, once a day if I'm honest"
            func often(_ k: Int) -> Int? {
                if ["once", "twice"].contains(at(k)) { return ["a", "every", "per"].contains(at(k + 1)) ? k + 3 : nil }
                return Polish.isNumber(at(k)) && at(k + 1) == "times" && ["a", "every", "per"].contains(at(k + 2)) ? k + 4 : nil
            }
            if let to = often(q), to <= c + 1, t.strength > 1 || to == c + 1 || ["if", "now", "these", "because", "but"].contains(at(to)) || b[p0(i)..<i].elementsEqual(b[q..<to]), let p = (s + 1..<i).last(where: { often($0) == i }), !b[p..<i].elementsEqual(b[q..<to]) { return put(p, e, nil, nil) }
            guard let now = plans(q, c + 1).first(where: { $0.from == q }), !now.isDay else { return nil }
            // "a week", "one week" → "two weeks"
            if now.to <= c, Held.units.contains(at(now.to)), Repair.stem(at(i - 1)) == Repair.stem(at(now.to)), i - 2 > s, ["a", "an", "one"].contains(at(i - 2)), t.strength > 1 || q > e || c > now.to { return put(i - 2, e, nil, nil) }
            // "revert the last commit, I mean the last two commits" is below.
            guard t.strength > 1 else { return nil }
            let was = plans(s, i).filter { !$0.isDay }
            guard was.count == 1, let o = was.first, o.from > s, !b[o.from..<o.to].elementsEqual(b[now.from..<now.to]), !Repair.isOrdinal(b[o.from..<o.to]), !Repair.isOrdinal(b[now.from..<now.to]), !(o.from..<(i - 1)).contains(where: { pause($0) != nil }), !b[s..<i].contains(where: { Repair.being.contains($0) && false }) else { return nil }
            let noun = b[o.to..<i]
            guard !noun.isEmpty, noun.count <= 3, !Polish.isFunctionWord(noun.first!), !Held.digits.contains(at(o.from)) || o.to - o.from < 3 else { return nil }
            // "Sorry, fourteen, two more just joined."
            if now.to == c + 1, pause(c) == ",", stops(i - 1), e == q { return put(o.from, q, nil, o.to..<i) }
            // "12 people coming, no, 14 with the Johnsons"
            guard now.to <= c, ["with", "on", "for", "in", "including"].contains(at(now.to)), !b[s..<i].contains(at(now.to)), !(now.to..<stop).contains(where: { at($0) == "and" && Polish.isNumber(at($0 + 1)) }), c - now.to <= 5, c > now.to else { return nil }
            var kept = Array(words[o.to..<i]); kept[kept.count - 1] = open(kept[kept.count - 1])
            return Array(words[..<o.from]) + words[now.from..<now.to] + kept + words[now.to...]
        }

        private static let let_: Set<String> = ["let's", "we"], own: Set<String> = ["i'll", "i'm"]
        /// "Use Postgres for this, actually no, stick with SQLite for now.", "Close the ticket, or wait, leave it open."
        private func otherPlan(_ t: Turn, _ s: Int, _ c: Int, _ stop: Int) -> [Word]? {
            let i = t.i, e = t.e
            // The last count: "revert the last commit, I mean the last two commits"
            if t.strength > 1, Repair.small.contains(at(e)), c - e >= 2, c - e <= 4, b[(e + 1)...c].contains(where: Polish.isNumber), Repair.stem(at(c)) == Repair.stem(at(i - 1)), at(c) != at(i - 1), let p = (max(s + 1, i - 4)..<(i - 1)).last(where: { at($0) == at(e) }), !(p..<(i - 1)).contains(where: { pause($0) != nil }), !b[p..<i].contains(where: Polish.isNumber) {
                var new = Array(words[e...c]); if pause(i - 1) == "?" { new[new.count - 1] = closed(new[new.count - 1], like: words[i - 1]) }
                return joined(words[..<p], new, words[(c + 1)...])
            }
            var q = e, just = false
            if at(q) == "just" || at(q) == "maybe" { q += 1; just = true }
            let firm = t.strength == 3 || just && t.words.contains("actually")
            guard firm, q < c, i - s <= 14 else { return nil }
            guard !b[e...stop].contains(where: Repair.adds.contains), !b[s..<i].contains(where: { ["if", "when", "because", "and"].contains($0) }), !(s..<(i - 1)).contains(where: { pause($0) != nil }) else { return nil }
            func does(_ k: Int) -> Bool { !Polish.isPlan(at(k)) && !["thanks", "thank", "wait", "look", "see", "let", "guess", "mind", "say", "sorry", "help"].contains(at(k)) && (Lists.doing.contains(at(k)) || ["stick", "leave", "keep", "go", "meet", "reach", "bring", "head", "stay", "drive", "walk", "cycle"].contains(at(k))) }
            var p = s, kind = 0
            if at(p) == "please" { p += 1 }
            if ["can", "could", "would", "will"].contains(at(p)), at(p + 1) == "you" { p += 2; if at(p) == "please" { p += 1 } }
            if at(p) == "let's" { kind = 1; p += 1 } else if at(p) == "we", ["could", "should", "can", "might"].contains(at(p + 1)) { kind = 1; p += 2 }
            else if at(p) == "i'll" { kind = 2; p += 1 } else if at(p) == "i'm", at(p + 1) == "going", at(p + 2) == "to" { kind = 2; p += 3 }
            guard does(p), i - p >= 1 else { return nil }
            var to = 0, v = q
            if at(v) == "let's" { to = 1; v += 1 } else if at(v) == "we", ["could", "should", "can"].contains(at(v + 1)) { to = 1; v += 2 } else if at(v) == "i'll" { to = 2; v += 1 }
            if at(v) == "just" { v += 1 }
            guard does(v), at(p) != at(v) || to > 0 && !b[v..<max(v, c + 1)].contains(where: { ["it", "them"].contains($0) }), !(at(v) == "make" && ["it", "that"].contains(at(v + 1))), to == 0 || to == kind, v < c || to > 0 else { return nil }
            // "Email Anna, no, call her": the same person.
            let whom = (v + 1...max(v + 1, c)).first { $0 <= c && ["her", "him"].contains(at($0)) }
            if whom != nil, !(p + 1 < i && Polish.isNameLike(words[p + 1].text)) { return nil }
            // "Leave it open": the ticket.
            var fresh = Array(words[(to == 0 ? e : s)...])
            var from = p
            if to == 0 { fresh = Array(words[e...]) } else { fresh = Array(words[(just && at(q) != "just" ? q : e)...]); from = s }
            if let k = (v..<(c + 1)).first(where: { ["it", "them"].contains(at($0)) }), !b[p..<i].contains(where: { ["it", "them"].contains($0) }) {
                guard Repair.small.contains(at(p + 1)), at(k) == "it" || !Polish.isPlan(at(p + 2)) else { return nil }
                var o = p + 2; while o < i, o - p < 5, !Polish.isFunctionWord(at(o)), !Polish.isPlan(at(o)) { o += 1 }
                guard o > p + 2, (at(k) == "them") == Polish.isPlural(at(o - 1)) else { return nil }
                let at = k - (words.count - fresh.count); guard at > 0, at < fresh.count else { return nil }
                var thing = Array(words[(p + 1)..<o]); thing[thing.count - 1] = closed(thing[thing.count - 1], like: fresh[at])
                fresh.replaceSubrange(at...at, with: thing)
            }
            if let k = whom { let at = k - (words.count - fresh.count); if at > 0, at < fresh.count { fresh[at] = closed(words[p + 1], like: fresh[at]) } }
            return joined(words[..<from], fresh, [])
        }
    }
}
