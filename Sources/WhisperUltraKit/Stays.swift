import Foundation

/// Words said twice or put after one another on purpose, by what stands around them: "how it looks, it looks great",
/// "it's not not true", "click on it it opens", "Wait means wait", "the the is a typo". They are marked before anything is cleaned up,
/// and no part of the clean-up may take a marked word out. English only.
enum Stays {
    typealias Word = LiveTranscript.Word
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    private static let wondering = set("how what where why who when which than way whatever however wherever")
    private static let whenever = set("when whenever if once after before until while unless")
    private static let hanging = set("the a an my our your their his and but or because if to of for with at in on from by i we they he she you i'm we're they're he's she's it's that's is are was were")
    private static let subjects = set("i you he she we they it")
    private static let cues = set("no nope wait sorry actually oops oh scratch hold hang mean meant rather um uh er")
    private static let sounds = set("um uh ah er erm hmm")
    private static let kinds = set("option plan part team group type version phase choice variant tier step room table level block building platform")

    /// The words with those that stay marked, and "no no smoking" said once.
    static func marked(_ words: [Word]) -> [Word] {
        guard words.count > 2 else { return words }
        var w = words
        func bare() -> [String] { w.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") } }
        var b = bare(), i = 1
        while i + 2 < w.count {
            defer { i += 1 }
            // "book a table inside, no no smoking section please": one of them was a slip, and it corrects nothing.
            guard b[i] == "no", b[i + 1] == "no", Repair.mark(w[i - 1]) != nil, Repair.mark(w[i]) != ".", Repair.mark(w[i + 1]) == nil, !["reply", "say", "answer", "says", "said"].contains(b[i - 1]) else { continue }
            let next = b[i + 2], end = (i + 2..<w.count).first { Repair.mark(w[$0]) != nil } ?? w.count - 1
            guard refused.contains(next) || b[(i + 2)...end].joined(separator: " ").hasSuffix("at all") || end + 1 < b.count && ["just", "only"].contains(b[end + 1]) && end - i <= 4 && !Polish.isFunctionWord(next) && !Polish.isPlan(next) else {
                // "Use Python, no no pandas, plain standard library": it can be either, so all of it stays to be seen.
                if !Polish.isFunctionWord(next), !Polish.isPlan(next), !cues.contains(next), w[i + 2].text.first?.isLowercase == true, !Kinds.isDoing(next) || w[i - 1].text.first?.isUppercase == true && Repair.mark(w[i + 2]) != nil, !["make", "keep", "leave", "let's", "scratch", "that's", "it's", "i"].contains(next), !next.contains("'") { for k in (i - 1)...(i + 2) { w[k].kept = true } }
                continue
            }
            w.remove(at: i); w[i].kept = true; w[i + 1].kept = true; b = bare()
        }
        let pauses = w.map { Repair.mark($0) }, ends = w.map { Repair.ends($0) }
        let last = firm(w, b, pauses: pauses, ends: ends) + sense(w, b, pauses: pauses, ends: ends)
        for r in ranges(w, b, pauses: pauses, ends: ends) + meant(w, b, pauses: pauses, ends: ends) + clauses(w, b, pauses: pauses, ends: ends) + reasons(w, b, pauses: pauses, ends: ends) + more(w, b, pauses: pauses, ends: ends) + twins(w, b, pauses: pauses, ends: ends) + last {
            for k in r {
                // "…, um, sorry, the medium ones too": the sound between its pauses goes all the same.
                if r.count > 4, sounds.contains(b[k]), k > 0, pauses[k] == ",", pauses[k - 1] == ",", !["like", "as", "say", "are"].contains(b[r.lowerBound]) { continue }
                // "Turn left at the lights, um, then left again.", "and I mean um, real beginners"
                if ["um", "uh"].contains(b[k]), k > 0, pauses[k] == ",", pauses[k - 1] == "," || b[k - 1] == "mean", k + 1 < w.count, !sounds.contains(b[k - 1]), !sounds.contains(b[k + 1]), b[k - 1].count > 1 { continue }
                w[k].kept = true
            }
        }
        return w
    }
    private static let refused = set("smoking pets pet dairy nuts nut gluten sugar meat onion onions alcohol jokes meetings calls dogs cats kids children big small major minor more extra other further changes exceptions explanation strings refunds returns questions excuses shoes phones photos pictures flash parking entry rush worries spam ads")

    /// `step`, unless it takes out a word that stays: then the sentences with that word are left as they are, and the rest is cleaned up.
    static func guarded(_ words: [Word], _ step: ([Word]) -> [Word]) -> [Word] {
        let out = step(words)
        guard words.contains(where: \.kept) else { return out }
        func lost(_ from: ArraySlice<Word>, _ to: [Word]) -> Bool {
            var k = 0
            for w in from where w.kept {
                while k < to.count, to[k].start < w.start { k += 1 }
                guard let at = to[k...].prefix(while: { $0.start == w.start }).firstIndex(where: { Polish.bare($0.text) == Polish.bare(w.text) }) else { return true }
                k = at
            }
            return false
        }
        guard lost(words[...], out) else { return out }
        var parts: [(Range<Int>, Bool)] = [], s = 0
        for k in words.indices where k == words.count - 1 || Repair.ends(words[k]) {
            let stays = words[s...k].contains(where: \.kept)
            if let l = parts.last, l.1 == stays { parts[parts.count - 1].0 = l.0.lowerBound..<(k + 1) } else { parts.append((s..<(k + 1), stays)) }
            s = k + 1
        }
        return parts.flatMap { r, stays in
            guard stays else { return step(Array(words[r])) }
            var all: [Word] = [], s = r.lowerBound
            for k in r where k == r.upperBound - 1 || Repair.ends(words[k]) { let part = words[s...k], new = step(Array(part)); all += lost(part, new) ? Array(part) : new; s = k + 1 }
            return all
        }
    }

    static func ranges(_ words: [Word], _ b: [String], pauses: [Character?], ends: [Bool]) -> [ClosedRange<Int>] {
        let n = b.count
        guard n >= 3 else { return [] }
        var out: [ClosedRange<Int>] = []
        func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
        func pause(_ k: Int) -> Character? { k >= 0 && k < n ? pauses[k] : "." }
        func over(_ k: Int) -> Bool { k < 0 || k >= n || ends[k] }
        func start(_ k: Int) -> Int { var s = k; while s > 0, k - s < 60, !ends[s - 1] { s -= 1 }; return s }
        func content(_ w: String) -> Bool { !w.isEmpty && !Polish.isFunctionWord(w) && !Polish.isPlan(w) }
        func isNot(_ w: String) -> Bool { w == "not" || w.hasSuffix("n't") }
        let odd = b.contains { ["typo", "typos", "doubled", "duplicate", "duplicated", "repeated"].contains($0) }

        for i in 0..<n where !b[i].isEmpty {
            let next = at(i + 1), twice = next == b[i] && pause(i) == nil
            if twice {
                // "It's not not true": the two of them say something else than one.
                if b[i] == "not", at(i - 1).contains("'") { out.append(i...(i + 1)) }
                // "It isn't broken broken", "It's not urgent urgent"
                if content(b[i]), pause(i + 1) != nil, isNot(at(i - 1)) || isNot(at(i - 2)) && pause(i - 2) == nil { out.append(i...(i + 1)) }
                // "When you click on it it opens"
                if b[i] == "it", pause(i + 1) == nil, i > 1, pause(i - 1) == nil, !hanging.contains(at(i - 1)) || ["on", "to", "at", "in", "with", "over", "by"].contains(at(i - 1)), b[start(i)..<i].contains(where: whenever.contains), at(i + 2).hasSuffix("s") || Tidy.helpers.contains(at(i + 2)) || Tidy.pasts.contains(at(i + 2)) { out.append(i...(i + 1)) }
                if b[i] == "now", over(i - 1), pause(i + 1) == "," { out.append(i...(i + 1)) }
                // "The the is a typo", "keeps typing and and instead of and"
                if Polish.isFunctionWord(b[i]), odd && ["is", "in", "on", "at", "was", "shows", "appears"].contains(at(i + 2)) || at(i + 2) == "instead" && at(i + 3) == "of" { out.append(i...(i + 1)) }
            }
            // "Don't change how the login works, the login works fine", "warmer than last year, last year we had snow"
            if pause(i) == ",", i > 1, i + 2 < n, !hanging.contains(b[i]) || ["is", "are", "was", "were"].contains(b[i]) {
                for k in 1...6 where i - k > 0 && i + k < n - 1 && b[(i - k + 1)...i].elementsEqual(b[(i + 1)...(i + k)]) {
                    let p = i - k + 1, wh = pause(p - 1) == nil && wondering.contains(at(p - 1)) || pause(p - 1) == nil && pause(p - 2) == nil && wondering.contains(at(p - 2)) && !Polish.isFunctionWord(at(p - 1)) && !subjects.contains(at(p - 1))
                    guard wh, k > 1 || content(b[i]), !(p..<i).contains(where: { pause($0) != nil }), pause(i + k) == nil, !wondering.contains(b[p]) else { continue }
                    out.append((p - 1)...(i + k)); break
                }
            }
            // "When I, the oldest, was ten we moved."
            if ["i", "we", "you", "they", "he", "she"].contains(b[i]), pause(i) == ",", ["the", "a", "an", "your", "my", "his", "her"].contains(next), let c = (i + 2..<max(i + 2, min(n - 1, i + 6))).first(where: { pause($0) != nil }), pause(c) == ",", content(b[c]), Tidy.pasts.contains(at(c + 1)) || Tidy.helpers.contains(at(c + 1)) || at(c + 1).hasSuffix("ed") { out.append(i...(c + 1)) }
            // "Wait means wait."
            if cues.contains(b[i]) || b[i] == "stop", next == "means", pause(i) == nil, over(i - 1) { out.append(i...(i + 2)) }
            // "however, however odd it looks"
            if wondering.contains(b[i]), next == b[i], pause(i) == ",", pause(i + 1) == nil, b[i].hasSuffix("ever") { out.append(i...(i + 1)) }
            // "It got cold, cold like in January"
            if content(b[i]), next == b[i], pause(i) == ",", at(i + 2) == "like", ["in", "at", "on", "a", "the", "when", "my"].contains(at(i + 3)) { out.append(i...(i + 2)) }
            // "Reply no, no explanation, just no."
            if b[i] == "no", next == "no", pause(i) == ",", ["reply", "say", "answer", "says", "said"].contains(at(i - 1)), pause(i + 1) == nil { out.append((i - 1)...(i + 2)) }
            // "Love you, love you, see you tomorrow."
            if b[i] == "love", next == "you", pause(i + 1) == ",", at(i + 2) == "love", at(i + 3) == "you", over(i - 1) { out.append(i...(i + 3)) }
            // "So Thursday I'm going. Or Wednesday. No, Thursday, Wednesday's the plumber."
            if b[i] == "or", over(i - 1), i > 0, over(i + 1), Polish.isPlan(next), at(i + 2) == "no" { out.append(start(i - 1)...(i + 3)) }
            // "Write one file. Actually two, one with the names and one without."
            if b[i] == "actually", Polish.isNumber(next), pause(i + 1) == ",", at(i + 2) == "one", ["with", "for", "in", "on"].contains(at(i + 3)) { out.append(max(0, start(i - 1))...(i + 2)) }
            // "thank you, and also sorry, and also that I'm not coming"
            if b[i] == "and", next == "also", let c = (i + 2..<max(i + 2, min(n - 2, i + 6))).first(where: { pause($0) != nil }), pause(c) == ",", at(c + 1) == "and", at(c + 2) == "also", !hanging.contains(b[c]), at(c + 3) != at(i + 2) { out.append(i...c) }
            // "therefore I am, is painted on the wall"
            if b[i] == "am", at(i - 1) == "i", at(i - 2) == "therefore" { out.append((i - 2)...i) }
            // "a) the room is too small, b) the projector is broken"
            let raw = words[i].text
            if raw.count <= 4, let f = raw.firstIndex(of: ")"), raw[..<f].drop(while: { $0 == "(" }).count == 1 { out.append(i...i) }
            // "option A we refund in full, option B we send a replacement"
            if kinds.contains(b[i]), next.count == 1 || Polish.isNumber(next), i + 2 < n, let k = (i + 2..<max(i + 2, min(n - 1, i + 30))).first(where: { b[$0] == b[i] && b[$0 + 1] != next && (b[$0 + 1].count == 1 || Polish.isNumber(b[$0 + 1])) }), !b[(i + 2)..<k].contains(where: cues.contains) {
                out.append(i...(i + 1)); out.append(k...(k + 1))
                if subjects.contains(at(k + 2)) { out.append(k...(k + 2)) }
            }
            // "I asked can I email it, no. I asked can I upload it, no.", "Is it in the car, no."
            if b[i] == "no", i > 3, pause(i - 1) == ",", pause(i) == ".", i + 2 < n {
                let s = start(i)
                if Tidy.helpers.contains(b[s]) && subjects.contains(at(s + 1)) || ["asked", "tried", "called", "checked", "searched", "looked"].contains(at(s + 1)) && at(i + 2) == at(s + 1) { out.append(s...(i + 1)) }
            }
            if sounds.contains(b[i]) {
                let w = at(i - 1), sames = next == b[i]
                // "He kept saying um, um, um through the whole interview", "went um and then ah"
                if pause(i - 1) == nil, ["saying", "wrote", "written", "writes", "typed", "went", "goes"].contains(w), sames || w == "went" && next == "and" || w == "saying" && ["stop", "stopped", "keep", "keeps", "kept", "avoid", "without"].contains(at(i - 2)) {
                    var e = i; while at(e + 1) == b[i] { e += 1 }
                    out.append((i - 1)...e)
                    if next == "and", at(i + 2) == "then", sounds.contains(at(i + 3)) { out.append((i + 1)...(i + 3)) }
                }
                if pause(i) == nil, ["dot", "underscore", "slash"].contains(next) || next == "is" && ["a", "the"].contains(at(i + 2)) && ["second", "close", "filler", "word"].contains(at(i + 3)) { out.append(i...i) }
            }
            // What a "no" or a "wait" does not take back.
            if i > 1, cues.contains(b[i]), pause(i - 1) != nil || at(i - 1) == "or" && pause(i - 2) != nil, !cues.contains(at(i - 1)) {
                var e = i; while e < n, cues.contains(b[e]) || ["on", "that", "i", "or"].contains(b[e]) && cues.contains(at(e - 1)) { e += 1 }
                guard e < n - 1, b[i..<e].contains(where: { !sounds.contains($0) && $0 != "oh" }) else { continue }
                let s = start(i - 1), old = b[s..<i]
                // "It's not working, oh wait, now it's working"
                if b[e] == "now", subjects.contains(String(at(e + 1).prefix { $0 != "'" })), old.contains(where: isNot) { out.append(s...(e + 1)) }
                // "We'll take the morning ferry, hang on, the morning one's cancelled"
                if b[e] == "the", let k = (e + 1..<max(e + 1, min(n, e + 4))).first(where: { b[$0] == "one's" || b[$0] == "ones" && ["are", "were"].contains(at($0 + 1)) }), pause(k) == nil { out.append((i - 1)...(k + 1)) }
                // "the one with the monkeys, no, not the monkeys, she hates them, the one on the cliff"
                if b[e] == "not", let c = (e + 1..<max(e + 1, min(n - 1, e + 5))).first(where: { pause($0) != nil }), subjects.contains(String(at(c + 1).prefix { $0 != "'" })), b[(e + 1)...c].contains(where: { !Polish.isFunctionWord($0) && old.contains($0) }) { out.append(max(s, i - 4)...c) }
                // "the total per customer, sorry, orders that were cancelled don't count"
                if content(b[e]), ["that", "who", "which"].contains(at(e + 1)), Tidy.helpers.contains(at(e + 2)), (e + 3..<max(e + 3, min(n, e + 7))).contains(where: { Tidy.helpers.contains(b[$0]) || isNot(b[$0]) }) { out.append((i - 1)...e) }
                // "Let me sleep on it, no, I've slept on it"
                if at(s) == "let", at(s + 1) == "me", ["i've", "i"].contains(b[e]) { out.append(s...e) }
                // "Paint the fence blue, or actually no, leave it brown"
                let v = b[e] == "let's" ? e + 1 : e
                if ["leave", "keep"].contains(at(v)), ["it", "them", "that"].contains(at(v + 1)), !old.contains(at(v)), (Mended.colours.contains(at(i - 1)) || Mended.colours.contains(at(i - 2))) && Mended.colours.contains(at(v + 2)) || Polish.isPlan(at(i - 1)) && Polish.isPlan(at(v + 2)) { out.append(s...(v + 1)) }
            }
        }
        return out.map { max(0, $0.lowerBound)...min(n - 1, $0.upperBound) }
    }
}
