import Foundation

/// Corrections with a shape of their own, looked at before the general ones: "at half past nine, no, at eleven", "555 0142, sorry, 0124",
/// "under sixty characters, no, under fifty", "on Wednesday, no, Wednesday I'm out, Thursday", "the 14th, uh, the 15th". English only.
struct Mended {
    typealias Word = LiveTranscript.Word
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let sounds = set("um uh uhm umm er erm hmm")
    private static let clock = set("half quarter past to o'clock am pm a.m p.m noon midnight minutes after")
    private static let limits = set("under over least most than about around above below to within")
    private static let tens = ["ten", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    private static let count = ["one", "two", "three", "four", "five", "six", "seven", "eight"]
    private static let often = set("once twice")
    private static let joining = set("and or to")
    private static let label = set("button title heading headline label sign banner subject caption tooltip placeholder link header footer")
    private static let kept = set("folder file branch project document doc column variable page tab section channel group playlist album note repo table function class field sheet")
    private static let being = set("is was isn't wasn't has can't won't left says said")
    private static let calls = ["what's it called", "what's the word", "what do you call it", "how do you say it", "how do you say", "what's her name", "what's his name", "what's the name", "what was it"].map { $0.split(separator: " ").map(String.init) }
    private static let cues: [[String]] = ["no", "nope", "wait", "sorry", "actually", "oh", "or", "well", "i mean", "i meant", "i'm sorry", "hang on", "hold on", "scratch that", "let me look", "let me check", "let me see", "let me think", "you know what", "um", "uh", "uhm", "umm", "er", "erm", "hmm"].map { $0.split(separator: " ").map(String.init) }

    static func run(_ words: [Word]) -> [Word] {
        var w = words, n = 0
        while n < 8, let next = Mended(w).done() { w = next; n += 1 }
        return w
    }

    private let words: [Word], b: [String], n: Int
    private init(_ words: [Word]) { self.words = words; b = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }; n = b.count }
    private func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
    private func pause(_ k: Int) -> Character? { k >= 0 && k < n ? Repair.mark(words[k]) : "." }
    private func stops(_ k: Int) -> Bool { k < 0 || k >= n || Repair.ends(words[k]) }
    private func from(_ i: Int) -> Int { (0..<max(0, i)).last { stops($0) }.map { $0 + 1 } ?? 0 }
    private func open(_ r: Range<Int>) -> Bool { !r.contains { pause($0) != nil } }
    private func bareOf(_ w: Word) -> Word { var w = w; while let l = w.text.last, ",.?!;:…—–".contains(l) { w.text.removeLast() }; return w }
    private func closed(_ w: Word, like o: Word) -> Word { var x = bareOf(w); x.text += String(o.text.reversed().prefix { ",.?!;:…".contains($0) }.reversed()); return x }
    /// `head`, then the new words, then the rest, with capitals only where a sentence begins.
    private func joined(_ to: Int, _ new: [Word], _ rest: Int) -> [Word] {
        var new = new + (rest < n ? Array(words[rest...]) : [])
        guard !new.isEmpty else { return Array(words[..<to]) }
        if to == 0 || stops(to - 1) { new[0].text = Polish.capitalised(new[0].text) }
        return Array(words[..<to]) + new
    }
    /// The cue at `i`: where it ends, and whether it only hesitates.
    private func turn(_ i: Int) -> (e: Int, soft: Bool)? {
        guard i > 0, i < n, pause(i - 1) != nil else { return nil }
        var e = i, soft = true, weak = true
        while let c = Self.cues.filter({ e + $0.count <= n && b[e..<(e + $0.count)].elementsEqual($0) }).max(by: { $0.count < $1.count }) {
            if c[0] == "no", pause(e) == nil, ["one", "more", "need", "problem", "way", "idea"].contains(at(e + 1)) { break }
            // "She said Monday. No parts on Monday.": that says there were none.
            if c[0] == "no", e == i, c.count == 1, stops(i - 1), pause(e) == nil, !at(e + 1).isEmpty, !Polish.isFunctionWord(at(e + 1)), !Polish.isPlan(at(e + 1)), !Self.cues.contains(where: { $0[0] == at(e + 1) }), !Tidy.places.contains(at(e + 1)) { break }
            if !Self.sounds.contains(c[0]) { soft = false; if !["oh", "or", "well", "let"].contains(c[0]) { weak = false } }
            e += c.count
        }
        return e > i && e < n && (soft || !weak) ? (e, soft) : nil
    }

    private func done() -> [Word]? {
        guard n >= 4 else { return nil }
        for i in 1..<n {
            if let w = twice(i) ?? notThat(i) ?? meantLast(i) ?? named(i) ?? soundsLike(i) { return w }
            if let w = anotherStart(i) ?? orNumber(i) ?? chain(i) ?? notAtAll(i) ?? thatIs(i) ?? illness(i) { return w }
            if let w = bit(i) ?? notNeeded(i) ?? theOneWho(i) { return w }
            if pause(i - 1) != nil, let w = called(i) ?? sentence(i) ?? often(i) ?? counted(i) { return w }
            // "fifty for the tickets sorry I mean sixty before the weekend"
            if pause(i - 1) == nil, i + 3 < n, at(i) == "sorry", at(i + 1) == "i", at(i + 2) == "mean", let w = farNumber(i, i + 3) { return w }
            if let w = placed(i) ?? wellNumber(i) ?? trailing(i) ?? taken(i) ?? inOneBreath(i) ?? whatIs(i) { return w }
            guard let t = turn(i) else { continue }
            if let w = sameNumbered(i, t.e) { return w }
            if t.soft, let w = instead(i, t.e) ?? someoneElse(i, t.e) { return w }
            if let w = time(i, t.e) ?? sameFrame(i, t.e, t.soft) ?? again(i, t.e, t.soft) ?? dayAfter(i, t.e, t.soft) { return w }
            if let w = valued(i, t.e, t.soft) { return w }
            guard !t.soft else { continue }
            if let w = doesInstead(i, t.e) ?? notBecause(i, t.e) { return w }
            if let w = between(i, t.e) ?? saidTwice(i, t.e) ?? notThatDay(i, t.e) ?? dont(i, t.e) ?? afterStop(i, t.e) { return w }
            if let w = notThe(i, t.e) ?? onlyThat(i, t.e) ?? farNumber(i, t.e) ?? does(i, t.e) ?? isFine(i, t.e) ?? letsSay(i, t.e) ?? overStop(i, t.e) { return w }
            if let w = notX(i, t.e) ?? titled(i, t.e) ?? told(i, t.e) ?? amount(i, t.e) ?? whoDoes(i, t.e) ?? fewer(i, t.e) { return w }
            if let w = digits(i, t.e) ?? measured(i, t.e) ?? because(i, t.e) ?? label(i, t.e) ?? unit(i, t.e) ?? besides(i, t.e) { return w }
        }
        return nil
    }

    private static let asking = set("can could would will do did does are is")
    private static let measures = set("milliseconds millisecond percent pixels words characters people euros degrees kilometres lines rows guests seats requests users")
    private static let starting = set("i we you they he she")
    private static let asked = set("ask tell send give bring get make call put show")
    static let colours = set("red blue green black white grey gray brown yellow orange purple pink beige navy silver gold")
    private static let shades = set("dark light pale bright deep")

    /// "do you do you have", "can someone, can someone order two", "let's, let's just order": begun twice.
    private func anotherStart(_ i: Int) -> [Word]? {
        guard pause(i - 1) == nil || pause(i - 1) == "," else { return nil }
        if at(i) == "let's", at(i - 1) == "let's", pause(i) == nil, pause(i - 1) == "," || !at(i + 1).isEmpty { return joined(i - 1, Array(words[i...]), n) }
        if pause(i - 1) == ",", at(i - 1).hasSuffix("'s"), at(i + 1).hasSuffix("'s"), at(i - 2) == at(i), Tidy.places.contains(at(i)) || at(i) == "from", pause(i) == nil, pause(i + 1) == nil, Polish.isMonthOrDay(String(at(i - 1).dropLast(2))), i + 2 < n { return joined(i - 2, Array(words[i...]), n) }
        if pause(i - 1) == ",", let w = otherSubject(i) ?? sameSubject(i) { return w }
        // "went down from five to, from six to four percent", "the slides from Monday's, from Tuesday's workshop"
        if pause(i - 1) == ",", at(i) == "from", at(i - 1) == "to", at(i - 3) == "from", Polish.isNumber(at(i - 2)), Polish.isNumber(at(i + 1)), at(i + 2) == "to" { return joined(i - 3, Array(words[i...]), n) }
        // "When I, when we get there", "If you, if they ask", "I'd, I think it's fine"
        if pause(i - 1) == ",", i >= 2, stops(i - 3), pause(i - 2) == nil, ["when", "if", "because", "once", "before", "after", "while", "until"].contains(at(i)), at(i - 2) == at(i), Self.starting.contains(at(i - 1)), Self.starting.contains(at(i + 1)), pause(i) == nil, pause(i + 1) == nil, i + 3 < n { return joined(i - 2, Array(words[i...]), n) }
        if pause(i - 1) == ",", stops(i - 2), ["i'd", "i'll", "we'd", "we'll", "you'd", "they'd", "he'd", "she'd"].contains(at(i - 1)), at(i - 1).hasPrefix(at(i) + "'"), pause(i) == nil, pause(i + 1) == nil, i + 2 < n { return joined(i - 1, Array(words[i...]), n) }
        // "for last year, starting, starting in February"
        if pause(i - 1) == ",", pause(i - 2) == ",", at(i) == at(i - 1), at(i).hasSuffix("ing"), at(i).count > 5, pause(i) == nil, ["in", "on", "at", "with", "from", "to", "by"].contains(at(i + 1)) { return joined(i - 1, Array(words[i...]), n) }
        guard Self.asking.contains(at(i)), i + 3 < n else { return nil }
        for k in 2...3 where i - k >= from(i - 1) && i + k < n && b[(i - k)..<i].elementsEqual(b[i..<(i + k)]) && open((i - k)..<(i - 1)) && open(i..<(i + k)) && (Tidy.subjects.contains(at(i + 1)) || ["someone", "anyone", "somebody", "anybody"].contains(at(i + 1))) && (i - k == from(i - 1) || pause(i - k - 1) != nil || pause(i - 1) == nil) { return joined(i - k, Array(words[i...]), n) }
        // "Can you ask, can you tell your brother that his jacket is here?"
        if pause(i - 1) == ",", i >= 3, at(i - 3) == at(i), at(i - 2) == at(i + 1), ["you", "we", "someone"].contains(at(i + 1)), Self.asked.contains(at(i - 1)), Self.asked.contains(at(i + 2)), at(i - 1) != at(i + 2), open((i - 3)..<(i - 1)), open(i..<max(i, min(n, i + 5))), i + 5 < n, stops(i - 4) || pause(i - 4) != nil { return joined(i - 3, Array(words[i...]), n) }
        return nil
    }
    /// "The second paragraph should start with, the third paragraph should start with the quote", "My sister's flight, my brother's flight was cancelled"
    private func otherSubject(_ i: Int) -> [Word]? {
        let s = from(i - 1), k = i - s
        guard k >= 3, k <= 8, i + k < n, open(s..<(i - 1)), open(i..<(i + k)), Repair.small.contains(at(s)), at(s) == at(i) else { return nil }
        let other = (0..<k).filter { at(s + $0) != at(i + $0) }
        guard other.count == 1, other[0] > 0, other[0] < k - 1 else { return nil }
        if k >= 5, ["with", "to", "the", "a", "at", "in", "on", "for", "of", "by", "from", "is", "be"].contains(at(i - 1)) { return joined(s, Array(words[i...]), n) }
        if k == 3, at(s + 1).hasSuffix("'s"), at(i + 1).hasSuffix("'s"), ["is", "was", "has"].contains(at(i + 3)) { return joined(s, Array(words[i...]), n) }
        return nil
    }
    /// "at seven, or you know what, six"
    private func orNumber(_ i: Int) -> [Word]? {
        // "You're owed a refund of, well, a refund of a hundred euros"
        if at(i) == "well", i >= 2, pause(i - 1) == ",", pause(i) == ",", ["of", "for", "to", "with", "the", "a", "an", "from", "on", "in", "at"].contains(at(i - 1)), let k = (2..<5).last(where: { i - $0 >= 0 && i + 1 + $0 < n && b[(i - $0)..<i].elementsEqual(b[(i + 1)..<(i + 1 + $0)]) && open((i - $0)..<(i - 1)) && open((i + 1)..<(i + 1 + $0)) }) { return joined(i - k, Array(words[(i + 1)...]), n) }
        // "sum it up in five, let's say three bullet points"
        if at(i) == "let's", at(i + 1) == "say", i >= 2, pause(i - 1) == ",", Polish.isNumber(at(i - 1)), ["in", "with", "by", "for", "about", "at", "to", "invite", "order", "get", "bring", "make"].contains(at(i - 2)), pause(i - 2) == nil, Polish.isNumber(at(i + 2)), at(i - 1) != at(i + 2), pause(i + 1) == nil, pause(i + 2) == nil, i + 3 < n, !Polish.isNumber(at(i + 3)), !Polish.isPlan(at(i + 3)), !Polish.isFunctionWord(at(i + 3)) { return joined(i - 1, Array(words[(i + 2)...]), n) }
        // "My suggestion is a limit, 300, let's say 400 lines"
        if at(i) == "let's", at(i + 1) == "say", i >= 2, pause(i - 1) == ",", Polish.isNumber(at(i - 1)), !Polish.isNumber(at(i - 2)), Polish.isNumber(at(i + 2)), at(i - 1) != at(i + 2), pause(i + 1) == nil, pause(i + 2) == nil, at(i + 3).hasSuffix("s") { return joined(i - 1, Array(words[(i + 2)...]), n) }
        guard at(i) == "or", b[i...].prefix(4).elementsEqual(["or", "you", "know", "what"]), i + 4 < n, pause(i - 1) == ",", pause(i + 3) == ",", Polish.isPlan(at(i - 1)), Polish.isPlan(at(i + 4)), Polish.isNumber(at(i - 1)) == Polish.isNumber(at(i + 4)), pause(i + 4) != nil || i + 5 == n, !Polish.isPlan(at(i - 2)) else { return nil }
        return joined(i - 1, Array(words[(i + 4)...]), n)
    }
    /// "ate two, three, no, four of the biscuits": counted up to the right number.
    private func chain(_ i: Int) -> [Word]? {
        // "files that are older than thirty no sixty days"
        if at(i) == "no", i >= 2, i + 2 < n, open((i - 2)..<(i + 2)), let x = Self.tens.firstIndex(of: at(i - 1)) ?? Self.count.firstIndex(of: at(i - 1)), let y = Self.tens.firstIndex(of: at(i + 1)) ?? Self.count.firstIndex(of: at(i + 1)), x != y || Self.tens.contains(at(i - 1)) != Self.tens.contains(at(i + 1)), Held.units.contains(at(i + 2)), at(i + 2).hasSuffix("s"), ["than", "for", "in", "about", "every", "around", "to", "of", "with", "after", "within"].contains(at(i - 2)) { return joined(i - 1, Array(words[(i + 1)...]), n) }
        guard ["no", "wait", "sorry"].contains(at(i)), pause(i - 1) == ",", i >= 3 else { return nil }
        var e = i + 1; while e < i + 3, ["no", "wait", "sorry", "actually"].contains(at(e)) { e += 1 }
        guard let last = Self.count.firstIndex(of: at(e)), pause(e) == nil, e + 1 < n, !Polish.isPlan(at(e + 1)), !Polish.isNumber(at(e + 1)) else { return nil }
        var s = i, k = last
        while s > 1, pause(s - 1) == ",", k > 0, at(s - 1) == Self.count[k - 1] { s -= 1; k -= 1 }
        guard i - s >= 2, pause(s - 1) == nil, !Polish.isNumber(at(s - 1)), !["count", "counting", "say", "said", "numbers", "step", "steps", "page", "pages"].contains(at(s - 1)) else { return nil }
        return joined(s, Array(words[e...]), n)
    }
    /// "He's got the flu, or no, food poisoning": "the" goes with the flu.
    private func illness(_ i: Int) -> [Word]? {
        guard pause(i - 1) == ",", i >= 3, at(i - 2) == "the", ["flu", "measles", "mumps", "hiccups", "shingles"].contains(at(i - 1)), ["got", "had", "has", "have", "caught", "with", "getting"].contains(at(i - 3)) else { return nil }
        var e = i, sure = false; while e < min(n, i + 4), ["or", "no", "wait", "sorry", "actually", "well"].contains(at(e)) { sure = sure || ["no", "wait", "sorry"].contains(at(e)); e += 1 }
        guard sure, e < n, pause(e - 1) != nil, !Polish.isFunctionWord(at(e)), pause(e) != nil || e + 1 < n && pause(e + 1) != nil || e == n - 1, !["he", "she", "they", "it", "i", "we"].contains(at(e)) else { return nil }
        return joined(i - 2, Array(words[e...]), n)
    }
    /// "Order me a, no wait, don't order me anything.": the start that was broken off goes.
    private func notAtAll(_ i: Int) -> [Word]? {
        guard ["no", "wait", "actually", "sorry", "oh"].contains(at(i)), pause(i - 1) == ",", ["a", "an", "the", "some", "my", "your", "another", "of", "for", "to", "with"].contains(at(i - 1)) else { return nil }
        let f = from(i - 1); guard i - f >= 2, i - f <= 6, Lists.isChore(at(f)) || Self.asked.contains(at(f)), open(f..<(i - 1)) else { return nil }
        var e = i; while e < min(n, i + 4), ["no", "wait", "actually", "sorry", "oh"].contains(at(e)) { e += 1 }
        guard e < n, ["don't", "do"].contains(at(e)), e + 1 < n, at(at(e) == "do" ? e + 2 : e + 1) == at(f), at(e) != "do" || at(e + 1) == "not" else { return nil }
        // "Delete the, no don't delete, archive the old project."
        if let c = (e..<n).first(where: { pause($0) != nil }), pause(c) == ",", c + 1 < n, Lists.isChore(at(c + 1)) || Self.asked.contains(at(c + 1)) { return nil }
        return joined(f, Array(words[e...]), n)
    }
    /// "he'd fix the window, I mean the door last week"
    private func thatIs(_ i: Int) -> [Word]? {
        guard at(i) == "i", ["mean", "meant"].contains(at(i + 1)), pause(i - 1) == ",", i >= 3, pause(i) == nil else { return nil }
        let e = pause(i + 1) == nil || pause(i + 1) == "," ? i + 2 : n
        let dets: Set<String> = ["the", "a", "an", "my", "your", "his", "her", "our", "their"]
        guard e + 1 < n, dets.contains(at(e)), dets.contains(at(i - 2)), pause(i - 2) == nil, pause(e) == nil, at(e + 1) != at(i - 1), !Polish.isFunctionWord(at(i - 1)), !Polish.isFunctionWord(at(e + 1)), !Polish.isPlan(at(i - 1)), !["one", "ones", "way", "thing", "point", "whole", "only", "first", "last", "next"].contains(at(e + 1)) else { return nil }
        guard Kinds.isDoing(at(i - 3)) || Tidy.places.contains(at(i - 3)) || Lists.isChore(at(i - 3)) else { return nil }
        let after = at(e + 2), z = e + 2
        guard pause(e + 1) == nil, z < n, ["last", "next", "this", "yesterday", "today", "tomorrow", "tonight", "and", "before", "after", "by", "on", "at", "in", "for", "because", "when"].contains(after) || Polish.isMonthOrDay(after) else { return nil }
        // "the door is what I mean", "I mean the door was open": something is said about it.
        guard !["is", "was", "are", "were", "has", "had", "will"].contains(after) else { return nil }
        return joined(i - 2, Array(words[e...]), n)
    }
    /// Only a sound in between, but it can not have been both: "Mr. Lindqvist, uh, Mrs. Lindqvist", "the second floor, er, third floor", "black, uh, dark green".
    private func instead(_ i: Int, _ e: Int) -> [Word]? {
        guard pause(i - 1) == ",", i >= 2, pause(e) == nil || Self.colours.contains(at(e)) else { return nil }
        let after = e + 2 < n ? at(e + 2) : ""
        if ["mr", "mrs", "ms", "dr", "miss"].contains(at(i - 2)), ["mr", "mrs", "ms", "dr", "miss"].contains(at(e)), at(i - 1) == at(e + 1), at(i - 2) != at(e), at(i - 3) != "and" { return joined(i - 2, Array(words[e...]), n) }
        func ordinal(_ k: Int) -> Bool { k >= 0 && k < n && Repair.isOrdinal(b[k...k]) }
        if ordinal(i - 2), ordinal(e), at(i - 2) != at(e), at(i - 1) == at(e + 1), !Polish.isFunctionWord(at(i - 1)), !Self.joining.contains(after), !Self.joining.contains(at(i - 3)), !(pause(e + 1) == "," && ordinal(e + 2)) { return joined(i - 2, Array(words[e...]), n) }
        // "on slide five, uh, slide six", "dash 118, uh, dash 181"
        if at(i - 2) == at(e), !Polish.isFunctionWord(at(e)), !Polish.isPlan(at(e)), Polish.isNumber(at(i - 1)), Polish.isNumber(at(e + 1)), at(i - 1) != at(e + 1), pause(i - 2) == nil, !Self.joining.contains(after), !Self.joining.contains(at(i - 3)), !(pause(e + 1) == "," && (at(e + 2) == at(e) || Polish.isNumber(at(e + 2)))), pause(i - 3) == nil || i == 2 { return joined(i - 2, Array(words[e...]), n) }
        // "the painting of the boat, er, the boats"
        if at(i - 2) == at(e), Repair.small.contains(at(e)), at(i - 1) != at(e + 1), at(i - 1) + "s" == at(e + 1) || at(i - 1) == at(e + 1) + "s", !Polish.isFunctionWord(at(i - 1)), !Self.joining.contains(after) { return joined(i - 2, Array(words[e...]), n) }
        let c = Self.shades.contains(at(e)) ? e + 1 : e
        if Self.colours.contains(at(i - 1)), Self.colours.contains(at(c)), at(i - 1) != at(c), !Self.colours.contains(at(i - 2)), !Self.joining.contains(at(i - 2)), !Self.joining.contains(at(c + 1)) || pause(c) != nil, !(c + 1..<max(c + 1, min(n, c + 4))).contains(where: { Self.colours.contains(at($0)) }), c > e || Repair.small.contains(at(i - 2)) || at(i - 2) == "in" { return joined(i - 1, Array(words[e...]), n) }
        // "Let's use Postgres, uh, let's use SQLite for the tests"
        let s = from(i - 1)
        if let p = (s..<max(s, i - 2)).last(where: { at($0) == at(e) && ($0 == s || pause($0 - 1) != nil) }), ["let's", "please", "can", "could", "i'd", "we'd"].contains(at(e)), i - p >= 3, i - p <= 6, open(p..<(i - 1)), e + (i - p) <= n, b[p..<(i - 1)].elementsEqual(b[e..<(e + i - p - 1)]), at(i - 1) != at(e + i - p - 1), !Polish.isPlan(at(i - 1)), !Self.joining.contains(at(e + i - p)) { return joined(p, Array(words[e...]), n) }
        return nil
    }
    /// "the red paint, sorry not red, the green, and", "two eggs, sorry not two, three, and then", "call him, sorry not call, message him"
    private func notX(_ i: Int, _ e: Int) -> [Word]? {
        guard at(e) == "not", pause(e) == nil, let c = (e + 1..<max(e + 1, min(n - 1, e + 3))).first(where: { pause($0) != nil }), pause(c) == ",", pause(i - 1) == "," else { return nil }
        let x = Array(b[(e + 1)...c]), s = from(i - 1)
        guard let p = (s..<max(s, i - x.count + 1)).last(where: { b[$0..<($0 + x.count)].elementsEqual(x) }), i - p <= 5, open(p..<(i - 1)) else { return nil }
        let y = c + 1, d = (y..<n).first { pause($0) != nil } ?? n - 1
        guard d - y <= 3, !Tidy.subjects.contains(at(y)), !at(y).contains("'"), !["but", "and", "or", "because", "so", "just", "only"].contains(at(y)) else { return nil }
        let rest = d + 1, tail = stops(d) ? words[d] : closed(words[d], like: words[i - 1])
        if d == y { return joined(p, [p + x.count == i ? words[y] : bareOf(words[y])] + words[(p + x.count)..<i], rest) }
        if ["the", "a", "an"].contains(at(y)) {
            if let det = (max(s, p - 2)..<p).last(where: { Repair.small.contains(at($0)) }) { return joined(det, Array(words[y..<d]) + [tail], rest) }
            // "mosquito spray, sorry not spray, the coils"
            if p + x.count == i, p > s, !Polish.isFunctionWord(at(p - 1)), pause(p - 1) == nil, d == y + 1 { return joined(p, [tail], rest) }
            return joined(p, Array(words[y..<d]) + [tail], rest)
        }
        return at(d) == at(i - 1) && p + x.count < i ? joined(p, Array(words[y...]), n) : nil
    }
    /// "change the heading to Get started, no, Start free, and make it bigger": all of the title.
    private func titled(_ i: Int, _ e: Int) -> [Word]? {
        let s = from(i - 1)
        guard let q = (s..<max(s, i - 1)).last(where: { at($0) == "to" }), q >= 2, ["change", "rename", "set", "update", "switch"].contains(where: { b[s..<q].contains($0) }), Self.label.contains(at(q - 1)) || ["subject line", "title tag"].contains(at(q - 2) + " " + at(q - 1)), i - q <= 7, i - q >= 3, open((q + 1)..<(i - 1)) else { return nil }
        let c = (e..<n).first { pause($0) != nil } ?? n - 1
        guard c - e >= 1, c - e <= 6, !["make", "change", "keep", "leave", "don't", "do", "it", "it's", "i", "we", "the", "that", "wait", "that's", "to", "not", "just"].contains(at(e)), at(e) != at(i - 1), !Polish.isPlan(at(i - 1)) || !Polish.isPlan(at(c)) else { return nil }
        return joined(q + 1, Array(words[e...]), n)
    }
    /// "tell Marek we're free on Sunday, no, say we're busy", "write that he's sick, no, that he has an appointment"
    private func told(_ i: Int, _ e: Int) -> [Word]? {
        let s = from(i - 1)
        if ["say", "tell"].contains(at(e)), at(e) == "say" || ["him", "her", "them"].contains(at(e + 1)), pause(e) == nil, let q = (s..<max(s, i - 3)).last(where: { ["tell", "text", "message"].contains(at($0)) && ($0 == s || ["please", "to", "and", "you", "just"].contains(at($0 - 1)) || pause($0 - 1) != nil) }) {
            var y = at(e) == "say" ? e + 1 : e + 2; if at(y) == "that" { y += 1 }
            var x = q + 1; if Repair.small.contains(at(x)) { x += 1 }
            guard y < n, Tidy.subjects.contains(at(y)) || Self.subject(at(y)) != nil, Tidy.subjects.contains(at(x + 1)) || Self.subject(at(x + 1)) != nil || at(x + 1) == "that", x + 1 < i, open((q)..<(i - 1)) else { return nil }
            return joined(at(x + 1) == "that" ? x + 2 : x + 1, Array(words[y...]), n)
        }
        if at(e) == "that", pause(e) == nil, let who = Self.subject(at(e + 1)), let p = (s + 1..<max(s + 1, i - 2)).last(where: { at($0) == "that" && Self.subject(at($0 + 1)) == who }), open(p..<(i - 1)) { return joined(p, Array(words[e...]), n) }
        return nil
    }
    private static func subject(_ w: String) -> String? { let h = String(w.prefix { $0 != "'" }); return ["i", "we", "you", "he", "she", "they", "it"].contains(h) ? h : nil }
    /// "from 200 to 800, sorry, 80 milliseconds"
    private func amount(_ i: Int, _ e: Int) -> [Word]? {
        // "in April, no, May instead, because"
        if Polish.isMonthOrDay(at(i - 1)), Polish.isMonthOrDay(at(e)), at(i - 1) != at(e), pause(e) == nil, at(e + 1) == "instead", !Self.joining.contains(at(i - 2)) { return joined(i - 1, [closed(words[e], like: words[e + 1])], e + 2) }
        // "In the 60th minute they scored, sorry, we scored, and"
        if at(i - 1) == at(e + 1), Tidy.subjects.contains(at(i - 2)), Tidy.subjects.contains(at(e)), at(i - 2) != at(e), pause(e) == nil, pause(e + 1) != nil, pause(i - 2) == nil { return joined(i - 2, Array(words[e...]), n) }
        // "Turn left at the church, no, right at the church"
        if let k = (3...6).first(where: { k in i - k >= from(i - 1) && e + k <= n && b[(i - k + 1)..<i].elementsEqual(b[(e + 1)..<(e + k)]) && at(i - k) != at(e) }), open((i - k)..<(i - 1)), open(e..<(e + k - 1)), Tidy.places.contains(at(e + 1)), !Polish.isFunctionWord(at(e)), !Polish.isFunctionWord(at(i - k)) { return joined(i - k, Array(words[e...]), n) }
        // "it's for two hundred and, hang on let me look, two hundred and forty nine"
        if ["and", "the", "a", "to", "of", "for", "point"].contains(at(i - 1)), let k = (2...5).last(where: { i - $0 >= from(i - 1) && e + $0 < n && b[(i - $0)..<i].elementsEqual(b[e..<(e + $0)]) }), open(e..<(e + k)) { return joined(i - k, Array(words[e...]), n) }
        if Polish.isNumber(at(i - 1)) || Repair.large.contains(at(i - 1)) {
            var q = i - 1; while q > 0, Polish.isNumber(at(q - 1)) || at(q - 1) == "point", pause(q - 1) == nil { q -= 1 }
            // "I want to say three hundred thousand, sorry, nearer four hundred thousand"
            let near = ["nearer", "closer"].contains(at(e)) ? (at(e + 1) == "to" ? e + 2 : e + 1) : at(e) == "more" && at(e + 1) == "like" ? e + 2 : e
            if near > e, Polish.isNumber(at(near)), q > 0 { return joined(q, Array(words[e...]), n) }
            // "it's one point two million. No, one point four": still millions
            if ["million", "billion", "thousand", "percent"].contains(at(i - 1)), b[q..<i].contains("point"), Polish.isNumber(at(e)) {
                var z = e; while z + 1 < n, pause(z) == nil, Polish.isNumber(at(z + 1)) || at(z + 1) == "point" { z += 1 }
                if b[e...z].contains("point"), !Repair.large.contains(at(z)), !["million", "billion", "thousand", "percent"].contains(at(z + 1)) { return joined(q, Array(words[e..<z]) + [bareOf(words[z]), closed(words[i - 1], like: words[z])], z + 1) }
            }
        }
        guard pause(i - 1) == ",", i >= 2, at(i - 2) != "not", !at(i - 2).hasSuffix("n't"), !Polish.isNumber(at(i - 2)), pause(i - 2) == nil, Polish.isNumber(at(i - 1)), Polish.isNumber(at(e)), at(e) != at(i - 1), pause(e) == nil, b[i..<e].contains(where: { ["no", "sorry", "actually", "mean", "meant"].contains($0) }), Held.units.contains(at(e + 1)) || Self.measures.contains(at(e + 1)), !["in", "on", "for", "and", "or"].contains(at(e + 2)) || pause(e + 1) != nil else { return nil }
        return joined(i - 1, Array(words[e...]), n)
    }
    /// "I can bring the salad and Tom, no, Tim is bringing the grill"
    private func whoDoes(_ i: Int, _ e: Int) -> [Word]? {
        guard i >= 4, at(i - 2) == "and", pause(i - 1) == ",", at(i - 1) != at(e), Polish.isNameLike(words[i - 1].text), Polish.isNameLike(words[e].text), words[i - 1].text.first?.isUppercase == true, words[e].text.first?.isUppercase == true, !Polish.isNameLike(words[i - 3].text) || words[i - 3].text.first?.isUppercase != true, ["is", "can", "will", "has", "was"].contains(at(e + 1)), at(e + 1) != "is" && at(e + 1) != "was" || at(e + 2).hasSuffix("ing"), !Polish.isMonthOrDay(at(e)) else { return nil }
        return joined(i - 1, Array(words[e...]), n)
    }

    private static let moving = set("coming come leaving leave arriving arrive meeting meet starting start landing opening closing free busy available home there here him her them you us")
    /// "There were there were no errors", "that's a a no", "coming on on Sunday", "it's late so so before you go"
    private func twice(_ i: Int) -> [Word]? {
        let next = at(i + 1)
        if i >= 2, i + 2 < n, at(i) == "there", at(i - 2) == "there", at(i - 1) == next, Tidy.helpers.contains(next), open((i - 2)..<(i + 1)) { return joined(i - 2, Array(words[i...]), n) }
        guard at(i) == at(i - 1) else { return nil }
        if at(i) == "is", pause(i - 1) == ",", pause(i) == nil, i >= 2, next == "just", !b[from(i - 1)..<i].contains(where: { ["what", "thing", "question", "point", "problem"].contains($0) }) { return joined(i - 1, Array(words[i...]), n) }
        guard pause(i - 1) == nil, pause(i) == nil else { return nil }
        // "the file is still still there", "she told me that that the file is complete", "only there there two days"
        if ["still", "already", "also"].contains(at(i)), i > 1 { return joined(i - 1, Array(words[i...]), n) }
        if at(i) == "that", i > 1, ["the", "this", "these", "a", "an", "my", "your", "our"].contains(next) || ["one", "ones", "thing", "things"].contains(at(i - 2)) && next.hasSuffix("s") && next != "is" { return joined(i - 1, Array(words[i...]), n) }
        if at(i) == "there", i > 1, Polish.isNumber(next) || Polish.isMonthOrDay(next) { return joined(i - 1, Array(words[i...]), n) }
        if i > 1, Polish.isNumber(next), Kinds.isDoing(at(i)), at(i) != "like", !Polish.isNumber(at(i)), ["i", "we", "you", "to", "they"].contains(at(i - 2)) { return joined(i - 1, Array(words[i...]), n) }
        let slip = at(i) == "a" && next == "no" || at(i) == "on" && Self.moving.contains(at(i - 2)) && Polish.isMonthOrDay(next)
            || at(i) == "so" && i > 1 && ["the", "before", "after", "if", "when", "we", "i", "you", "they", "he", "she", "it", "there", "please", "let's"].contains(next)
        return slip ? joined(i - 1, Array(words[i...]), n) : nil
    }
    /// "it took me two, it took me three days"
    private func counted(_ i: Int) -> [Word]? {
        guard pause(i - 1) == ",", Polish.isNumber(at(i - 1)) else { return nil }
        // "at eight, at eight because she works late"
        if i >= 3, Tidy.places.contains(at(i)), at(i - 2) == at(i), at(i + 1) == at(i - 1), pause(i) == nil, pause(i + 1) == nil, at(i + 2) == "because" { return joined(i - 2, Array(words[i...]), n) }
        for k in 4...6 where i - k >= from(i - 1) && i + k < n && Polish.isNumber(at(i + k - 1)) && at(i + k - 1) != at(i - 1) && b[(i - k)..<(i - 1)].elementsEqual(b[i..<(i + k - 1)]) && open(i..<(i + k)) && Held.units.contains(at(i + k)) { return joined(i - k, Array(words[i...]), n) }
        return nil
    }
    /// "maybe tomorrow, or no, the day after, tomorrow is packed"
    private func dayAfter(_ i: Int, _ e: Int, _ soft: Bool) -> [Word]? {
        guard !soft, at(e) == "the", ["day", "week", "month", "year", "weekend"].contains(at(e + 1)), at(e + 2) == "after", pause(e + 2) != nil, open(e..<(e + 2)), at(i - 1) == "tomorrow" && at(e + 1) == "day" || at(i - 2) == "next" && at(i - 1) == at(e + 1) else { return nil }
        return joined(at(i - 1) == "tomorrow" ? i - 1 : i - 2, Array(words[e...]), n)
    }
    /// "leaves at half past nine, no, at eleven", "at ten past, uh, at twenty past three"
    private func time(_ i: Int, _ e: Int) -> [Word]? {
        func isTime(_ k: Int) -> Bool { Polish.isNumber(at(k)) || Self.clock.contains(at(k)) || ["am", "pm"].contains(at(k)) }
        // "to half ten, no wait, quarter to eleven"
        if i >= 2, at(i - 2) == "half", Polish.isNumber(at(i - 1)), pause(i - 2) == nil, ["past", "to"].contains(at(e + 1)) && isTime(e) && isTime(e + 2) || at(e) == "half" && Polish.isNumber(at(e + 1)) { return joined(i - 2, Array(words[e...]), n) }
        guard at(e) == "at", isTime(e + 1), let p = (max(from(i - 1), i - 5)..<i).last(where: { ["at", "past", "to"].contains(at($0)) && !isTime($0 - 1) || at($0) == "at" }), i - p >= 3, (p + 1..<i).allSatisfy(isTime) else {
            // "half past nine, no, at eleven" without an "at" in front
            guard at(e) == "at", isTime(e + 1), i >= 3, Polish.isNumber(at(i - 1)), ["past", "to"].contains(at(i - 2)), ["half", "quarter"].contains(at(i - 3)) else { return nil }
            return joined(i - 3, Array(words[e...]), n)
        }
        return joined(p, Array(words[e...]), n)
    }
    private func isOne(_ k: Int) -> Bool { k >= 0 && k < n && (Polish.isMonthOrDay(at(k)) || Repair.isOrdinal(b[k...k]) && !["second", "first"].contains(at(k))) }
    /// Whether what comes after the word at `k` makes it one of several.
    private func goesOn(_ k: Int) -> Bool {
        if Self.joining.contains(at(k + 1)) && pause(k) != "." { return !(at(k + 1) == "and" && !isOne(k + 2) && !isOne(k + 3) && !Polish.isNumber(at(k + 2))) }
        return pause(k) == "," && (isOne(k + 1) || isOne(k + 2) || ["and", "or"].contains(at(k + 1)) && (isOne(k + 2) || isOne(k + 3)) || Polish.isNumber(at(k + 1)))
    }
    /// "the 14th, uh, the 15th of January", "on Monday, er, on Sunday night", "two days, uh, three days"
    private func sameFrame(_ i: Int, _ e: Int, _ soft: Bool) -> [Word]? {
        guard soft, pause(i - 1) == ",", i >= 2 else { return nil }
        if at(i - 2) == at(e), pause(i - 2) == nil, pause(e) == nil, ["the", "on", "in", "by", "until", "from", "for", "this", "next", "every"].contains(at(e)), isOne(i - 1), isOne(e + 1), at(i - 1) != at(e + 1), Polish.isMonthOrDay(at(i - 1)) == Polish.isMonthOrDay(at(e + 1)), !Self.joining.contains(at(i - 3)), !isOne(i - 3), !goesOn(e + 1) || pause(e + 1) == "," && at(e + 2) == at(e) && at(e + 3) == at(i - 1) { return joined(i - 2, Array(words[e...]), n) }
        if i >= 2, Held.units.contains(at(i - 1)), Polish.isNumber(at(i - 2)), Polish.isNumber(at(e)), Repair.stem(at(i - 1)) == Repair.stem(at(e + 1)), at(i - 2) != at(e), !Polish.isNumber(at(i - 3)), pause(e) == nil, !Self.joining.contains(at(i - 3)), !Self.joining.contains(at(e + 2)) || at(e + 2) == "to" && !Polish.isNumber(at(e + 3)), !goesOn(e + 1) || at(e + 2) == "to" { return joined(i - 2, Array(words[e...]), n) }
        return nil
    }
    /// "It was Peter who, no hang on, it was Paul who left the door open", "I just wanted to say, um, I wanted to say thank you"
    private func again(_ i: Int, _ e: Int, _ soft: Bool) -> [Word]? {
        let s = from(i - 1)
        // "for a year you get, uh, you get two months", "no difference, so, um, so who's right"
        if soft, at(i - 1) != "know", let k = (1...7).last(where: { i - $0 >= s && e + $0 < n && b[(i - $0)..<i].elementsEqual(b[e..<(e + $0)]) }), open(e..<(e + k)), k > 1 || ["so", "and", "but", "because", "or", "if", "when", "that"].contains(at(e)) { return joined(i - k, Array(words[e...]), n) }
        for p in s..<max(s, i - 1) where p == s || pause(p - 1) == "," || ["and", "but", "so", "that"].contains(at(p - 1)) {
            let x = b[p..<i], k = x.count
            guard open(p..<(i - 1)), ["it", "i", "we", "he", "she", "they", "there", "you", "it's"].contains(at(p)) else { continue }
            if !soft, k >= 4, e + k < n, open(e..<(e + k)) {
                let other = (0..<k).filter { at(p + $0) != at(e + $0) }
                if other.count == 1, other[0] > 0, other[0] < k - 1, Polish.isFunctionWord(at(i - 1)), !Polish.isFunctionWord(at(p + other[0])), !Polish.isFunctionWord(at(e + other[0])) { return joined(p, Array(words[e...]), n) }
            }
            let less = x.filter { !["just", "really", "also"].contains($0) }
            if soft, less.count < k, less.count >= 3, e + less.count < n, open(e..<(e + less.count)), b[e..<(e + less.count)].elementsEqual(less) { return joined(i - 1, [bareOf(words[i - 1])] + words[(e + less.count)...], n) }
        }
        return nil
    }
    /// "We went to that, what's it called, we went to that Lebanese place"
    private func called(_ i: Int) -> [Word]? {
        guard let c = Self.calls.first(where: { i + $0.count < n && b[i..<(i + $0.count)].elementsEqual($0) }), pause(i + c.count - 1) != nil else { return nil }
        let e = i + c.count
        guard let k = (2...7).last(where: { i - $0 >= from(i - 1) && e + $0 < n && b[(i - $0)..<i].elementsEqual(b[e..<(e + $0)]) }), open(e..<(e + k)) else { return nil }
        return joined(i - k, Array(words[e...]), n)
    }
    /// "the header, 555 0142, sorry, 0124": the last group was wrong. "444 219, no, 291, 0176 444 291": all of it again.
    private func digits(_ i: Int, _ e: Int) -> [Word]? {
        func group(_ k: Int) -> Bool { !at(k).isEmpty && at(k).allSatisfy { $0.isNumber } }
        // "the code is still 4471, no, sorry, they changed it, it's 4417"
        if group(i - 1), at(i - 1).count >= 3, !group(i - 2), let m = (e + 1..<max(e + 1, min(n, e + 8))).first(where: { !at($0).isEmpty && at($0).first!.isNumber }), group(m), at(m).count == at(i - 1).count, at(m) != at(i - 1), ["it's", "is"].contains(at(m - 1)), b[e..<m].contains(where: { ["it", "it's", "changed", "that's"].contains($0) }), pause(m) != nil || m == n - 1 {
            return joined(at(i - 2) == "still" ? i - 2 : i - 1, Array(words[m...]), n)
        }
        guard group(i - 1), group(i - 2), pause(i - 2) == nil, group(e), at(e).count == at(i - 1).count, at(e).count >= 3 || at(e).count == 2 && group(i - 3), pause(e) != nil || e == n - 1 else { return nil }
        var p = i - 2; while p > 0, group(p - 1), pause(p - 1) == nil { p -= 1 }
        let k = i - p
        if e + k < n, (1...k).allSatisfy({ group(e + $0) }), at(e + k) == at(e) { return joined(p, Array(words[(e + 1)...]), n) }
        return joined(i - 1, Array(words[e...]), n)
    }
    /// "under sixty characters, no, under fifty": still characters. "at least two metres, no, at least three, between the tables"
    private func measured(_ i: Int, _ e: Int) -> [Word]? {
        guard i >= 4, !Polish.isPlan(at(i - 1)), !Polish.isFunctionWord(at(i - 1)), at(i - 1).hasSuffix("s") || Held.units.contains(at(i - 1)), Polish.isNumber(at(i - 2)) else { return nil }
        var q = i - 2; while q > 0, Polish.isNumber(at(q - 1)), pause(q - 1) == nil { q -= 1 }
        guard let m = (e + 1..<max(e + 1, min(n, e + 4))).first(where: { Polish.isNumber(at($0)) }), Self.limits.contains(at(m - 1)), open(e..<m) else { return nil }
        let k = m - e
        guard q - k >= from(i - 1), b[(q - k)..<q].elementsEqual(b[e..<m]) else { return nil }
        var z = m; while z + 1 < n, pause(z) == nil, Polish.isNumber(at(z + 1)) { z += 1 }
        guard pause(z) != nil || z == n - 1 || Polish.isFunctionWord(at(z + 1)) else { return nil }
        let goes = pause(z) == "," && Tidy.places.union(["between", "before", "after", "of", "per"]).contains(at(z + 1))
        return joined(q, Array(words[m..<z]) + [bareOf(words[z]), goes ? bareOf(words[i - 1]) : closed(words[i - 1], like: words[z])], z + 1)
    }
    /// "on Wednesday, no, Wednesday I'm out, Thursday", "Laura and Ben, oh no wait, Ben's in Lisbon, so Laura and Chris", "ask Mei, no, Mei left, ask Tobias"
    private func because(_ i: Int, _ e: Int) -> [Word]? {
        let x = at(i - 1), own = at(e) == x + "'s"
        guard own || at(e) == x, pause(e) == nil, let c = (e..<max(e, min(n - 1, e + 8))).first(where: { pause($0) != nil }), pause(c) == ",", c > e, !stops(i - 1) else { return nil }
        var z = c + 1; while z < n - 1, ["so", "then", "let's", "maybe", "make", "do", "say", "it"].contains(at(z)), pause(z) == nil { z += 1 }
        if Polish.isMonthOrDay(x) {
            let next = at(e + 1)
            guard own || next.contains("'") || Tidy.subjects.contains(next) || Self.being.contains(next) || Tidy.helpers.contains(next) || ["everyone", "nobody", "somebody", "my", "the", "there"].contains(next), let r = Repair.runs(b, z, n).first, r.isDay, r.from <= z + 1, at(r.from) != x, stops(r.to - 1) || pause(r.to - 1) != nil else { return nil }
            return joined(i - 1, Array(words[r.from...]), n)
        }
        guard Polish.isNameLike(words[i - 1].text), own || Self.being.contains(at(e + 1)) || Tidy.pasts.contains(at(e + 1)), let p = (from(i - 1)..<(i - 1)).last(where: { at($0) == at(z) }), i - p <= 6 else { return nil }
        return joined(p, Array(words[z...]), n)
    }
    /// "a button that says try it free, no, start for free"
    private func label(_ i: Int, _ e: Int) -> [Word]? {
        let s = from(i - 1)
        guard let q = (s..<i).last(where: { ["says", "saying", "reads", "reading"].contains(at($0)) }), i - q >= 3, i - q <= 7, open((q + 1)..<(i - 1)), b[s..<q].contains(where: Self.label.contains) else { return nil }
        let c = (e..<n).first { pause($0) != nil } ?? n - 1
        guard c - e >= 1, c - e <= 6, Kinds.isDoing(at(e)) || at(e) == at(q + 1), !b[e...c].contains(where: Polish.isPlan), !["make", "change"].contains(at(e)) else { return nil }
        return joined(q + 1, Array(words[e...]), n)
    }
    /// "two more days, no, two more weeks"
    private func unit(_ i: Int, _ e: Int) -> [Word]? {
        for k in 3...4 where i - k >= from(i - 1) && e + k <= n && Polish.isNumber(at(e)) && b[(i - k)..<(i - 1)].elementsEqual(b[e..<(e + k - 1)]) && Held.units.contains(at(i - 1)) && Held.units.contains(at(e + k - 1)) && at(i - 1) != at(e + k - 1) && (pause(e + k - 1) != nil || e + k == n) { return joined(i - k, Array(words[e...]), n) }
        return nil
    }
    /// "I'd like the salmon, no, you know what, the chicken": only when it does put something right.
    private func besides(_ i: Int, _ e: Int) -> [Word]? {
        guard let k = (i + 1..<max(i + 1, e - 2)).first(where: { b[$0..<($0 + 3)].elementsEqual(["you", "know", "what"]) }), i > from(i - 1), !stops(i - 1), ["no", "wait", "actually"].contains(at(k - 1)) else { return nil }
        var w = words; w.removeSubrange(k..<(k + 3))
        let done = Repair.run(w)
        return done.count < w.count ? done : nil
    }
    /// "goes out twice, well, three times actually", "twice, uh, three times"
    private func often(_ i: Int) -> [Word]? {
        guard Self.often.contains(at(i - 1)), let e = (i..<max(i, min(n, i + 3))).first(where: { !Self.sounds.contains(at($0)) && !["well", "no", "actually", "sorry", "wait"].contains(at($0)) }), e > i, !goesOn(i - 1) else { return nil }
        guard Self.often.contains(at(e)) || Polish.isNumber(at(e)) && at(e + 1) == "times", at(e) != at(i - 1) else { return nil }
        let z = Self.often.contains(at(e)) ? e : e + 1
        // "He called twice, well, three times if you count Sunday"
        guard !Self.joining.contains(at(z + 1)) || at(z + 1) == "and" && Tidy.subjects.contains(at(z + 2)), !["if", "with", "counting"].contains(at(z + 1)), b[i..<e].contains("well") ? at(z + 1) == "actually" : true else { return nil }
        guard at(z + 1) == "actually" else { return joined(i - 1, Array(words[e...]), n) }
        let on = pause(z + 1) == "," && ["when", "whenever", "because", "if", "before", "after"].contains(at(z + 2))
        return joined(i - 1, Array(words[e..<z]) + [on ? bareOf(words[z]) : closed(words[z], like: words[z + 1])], z + 2)
    }
    /// "I train three times a week, no, twice, let's be honest"
    private func fewer(_ i: Int, _ e: Int) -> [Word]? {
        guard Self.often.contains(at(e)), pause(e) != nil || e == n - 1, let t = (max(from(i - 1), i - 4)..<i).last(where: { at($0) == "times" }), t >= 1, Polish.isNumber(at(t - 1)), t == i - 1 || ["a", "per", "every"].contains(at(t + 1)) else { return nil }
        let left = Array(words[(t + 1)..<i])
        return joined(t - 1, (left.isEmpty ? [words[e]] : [bareOf(words[e])]) + left, e + 1)
    }
    /// "Mr. Hoffman, um, Hoffmeister": the same name, got right.
    private func soundsLike(_ i: Int) -> [Word]? {
        guard Self.sounds.contains(at(i)), pause(i - 1) == ",", i + 1 < n, at(i - 1).count > 4, at(i + 1).count > 4, at(i - 1) != at(i + 1), at(i - 1).prefix(4) == at(i + 1).prefix(4), Polish.isNameLike(words[i - 1].text), Polish.isNameLike(words[i + 1].text), !["and", "or"].contains(at(i + 2)) else { return nil }
        return joined(i - 1, Array(words[(i + 1)...]), n)
    }
    /// "at nine PM not nine PM nine AM", "to active users no active user count"
    private func notThat(_ i: Int) -> [Word]? {
        if at(i) == "not", pause(i) == nil {
            for k in 1...3 where i - k > 0 && i + 1 + k < n && b[(i - k)..<i].elementsEqual(b[(i + 1)...(i + k)]) && open((i - k)..<i) && open((i + 1)..<(i + k + 1)) {
                let y = i + k + 1
                guard Polish.isPlan(at(i - k)) && Polish.isPlan(at(y)) || k == 1 && Polish.isNameLike(words[i - 1].text) && Polish.isNameLike(words[y].text), at(y) != at(i - k) || k > 1 else { continue }
                return joined(i - k, Array(words[y...]), n)
            }
        }
        // "open until six no until seven"
        if at(i) == "no", pause(i) == nil, pause(i - 1) == nil, i >= 3, ["until", "at", "by", "before", "after", "from"].contains(at(i + 1)), at(i - 2) == at(i + 1), Polish.isNumber(at(i - 1)), Polish.isNumber(at(i + 2)), at(i - 1) != at(i + 2) { return joined(i - 2, Array(words[(i + 1)...]), n) }
        if at(i) == "no", pause(i) == nil, pause(i - 1) == nil, i >= 3, !Polish.isFunctionWord(at(i + 1)), !Polish.isPlan(at(i + 1)), at(i + 1) == at(i - 2), Repair.stem(at(i + 2)) == Repair.stem(at(i - 1)), at(i + 2) != at(i - 1) || !Polish.isFunctionWord(at(i + 3)), Tidy.places.contains(at(i - 3)) || Repair.small.contains(at(i - 3)), pause(i + 1) == nil, pause(i + 2) == nil { return joined(i - 2, Array(words[(i + 1)...]), n) }
        return nil
    }
    /// "skip the first one the header I mean and then sum"
    private func meantLast(_ j: Int) -> [Word]? {
        guard at(j) == "i", ["mean", "meant"].contains(at(j + 1)), pause(j - 1) == nil, j + 2 >= n || pause(j + 1) != nil || ["and", "but", "so"].contains(at(j + 2)), let d = (max(1, j - 3)..<max(1, j - 3, j - 1)).last(where: { Repair.small.contains(at($0)) }), !["one", "ones", "thing", "guy", "way", "person", "part", "kind", "place"].contains(at(j - 1)),
              let p = (max(1, d - 4)..<max(1, d - 4, d - 1)).last(where: { Repair.small.contains(at($0)) }), open(p..<j), b[(p + 1)..<d].allSatisfy({ !Polish.isFunctionWord($0) || ["one", "ones"].contains($0) }), b[(d + 1)..<j].allSatisfy({ !Polish.isFunctionWord($0) }), Kinds.isDoing(at(p - 1)) || Tidy.places.contains(at(p - 1)) else { return nil }
        return joined(p, Array(words[d..<(j - 1)]) + [closed(words[j - 1], like: words[j + 1])], j + 2)
    }
    /// "You need to call Sarah back. Not Sarah, Sandra.", "We could launch in March. April, sorry. We could launch in April if …"
    private func sentence(_ i: Int) -> [Word]? {
        // "One, … Two, … Three, wait, three is the file name contains the date."
        if i >= 6, stops(i - 2), pause(i - 1) == ",", Polish.isNumber(at(i - 1)), ["wait", "no", "sorry"].contains(at(i)), let y = (i + 1..<max(i + 1, min(n - 2, i + 4))).first(where: { at($0) == at(i - 1) }), at(y + 1) == "is", let k = Self.count.firstIndex(of: at(i - 1)), k > 0, (0..<(i - 1)).contains(where: { at($0) == Self.count[k - 1] && stops($0 - 1) && pause($0) == "," }) { return joined(i, Array(words[(y + 2)...]), n) }
        guard stops(i - 1), i >= 3, pause(i - 1) == "." else { return nil }
        let s = from(i - 1)
        if at(i) == "not", pause(i) == nil, pause(i + 1) == ",", i + 2 < n, stops(i + 2), at(i + 1) != at(i + 2), Polish.isNameLike(words[i + 1].text), Polish.isNameLike(words[i + 2].text), b[s..<i].filter({ $0 == at(i + 1) }).count == 1, let p = (s..<i).first(where: { at($0) == at(i + 1) }) {
            return joined(p, [closed(words[i + 2], like: words[p])] + words[(p + 1)..<i], i + 3)
        }
        if at(i + 1) == "sorry", stops(i + 1), pause(i) == ",", i + 5 < n, i - s >= 4, Polish.isPlan(at(i)) || Polish.isNameLike(words[i].text), b[s..<(s + 3)].elementsEqual(b[(i + 2)..<(i + 5)]) {
            let z = (i + 2..<n).first { stops($0) } ?? n - 1
            if b[(i + 2)...z].contains(at(i)) { return joined(s, Array(words[(i + 2)...]), n) }
        }
        return nil
    }
    /// "a folder called documents, no, call it paperwork", "Name the folder old stuff, no, archive"
    private func named(_ i: Int) -> [Word]? {
        guard let t = turn(i), !t.soft else { return nil }
        let s = from(i - 1), anew = ["call", "name"].contains(at(t.e)) && at(t.e + 1) == "it", y = anew ? t.e + 2 : t.e
        guard y < n else { return nil }
        let c = (y..<n).first { pause($0) != nil } ?? n - 1
        guard c - y <= 3, !Polish.isFunctionWord(at(y)), !b[y...c].contains(where: Polish.isPlan) else { return nil }
        if anew, let q = (s..<(i - 1)).last(where: { ["called", "named"].contains(at($0)) }) {
            var x = q + 1; while x < i, Self.sounds.contains(at(x)) { x += 1 }
            guard i - x >= 1, i - x <= 4 else { return nil }
            return joined(q, [bareOf(words[q])] + words[y...], n)
        }
        guard let q = (s..<max(s, i - 3)).last(where: { ["call", "name", "title"].contains(at($0)) }), Repair.small.contains(at(q + 1)), Self.kept.contains(at(q + 2)), i - q - 3 >= (anew ? 1 : 2), i - q - 3 <= 4, open(q..<(i - 1)), !b[(q + 3)..<i].contains(where: { Polish.isPlan($0) || Polish.isFunctionWord($0) }) else { return nil }
        return joined(q + 3, Array(words[y...]), n)
    }
}

extension Mended {
    private static let sides: Set<String> = ["left", "right", "top", "bottom", "centre", "center", "middle", "upper", "lower"]
    private static let periods: Set<String> = ["years", "year", "months", "month", "weeks", "week", "days", "day", "hours", "hour", "minutes", "percent", "kilos", "metres", "meters", "kilometres", "miles"]
    private static let parts: Set<String> = ["morning", "afternoon", "evening", "night"]
    private static let preps: Set<String> = ["to", "on", "at", "in", "for", "with", "from", "by", "after", "before", "under", "above", "below", "near"]
    /// Where the number at `k` ends: "two thousand five hundred", "five and a half".
    private func number(_ k: Int) -> Int {
        var z = k
        while z < n, Polish.isNumber(at(z)) || Repair.large.contains(at(z)) || z > k && at(z) == "and" && (at(z + 1) == "a" && ["half", "quarter"].contains(at(z + 2)) || Repair.large.contains(at(z - 1)) && Polish.isNumber(at(z + 1))) || z > k + 1 && at(z) == "a" && at(z - 1) == "and" || z > k + 2 && ["half", "quarter"].contains(at(z)) && at(z - 1) == "a" {
            z += 1; if pause(z - 1) != nil { break }
        }
        return z
    }
    /// The number that stands before `i` with other words in between, and those words.
    private func before(_ i: Int) -> (Int, Range<Int>)? {
        let f = from(i - 1)
        guard let k = (max(f, i - 7)..<max(f, i - 1)).last(where: { (Polish.isNumber(at($0)) || Repair.large.contains(at($0))) && at($0) != "half" }), open(k..<(i - 1)) else { return nil }
        var s = k; while s > f, Polish.isNumber(at(s - 1)) || Repair.large.contains(at(s - 1)), pause(s - 1) == nil { s -= 1 }
        return (s, (k + 1)..<i)
    }
    private func swapped(_ s: Int, _ e: Int, _ c: Int, _ rest: Range<Int>) -> [Word] {
        var tail = Array(words[rest]); tail[tail.count - 1] = pause(c - 1) == nil ? bareOf(tail[tail.count - 1]) : closed(tail[tail.count - 1], like: words[c - 1])
        return joined(s, Array(words[e..<(c - 1)]) + [bareOf(words[c - 1])] + tail, c)
    }
    /// "the two thousand for the deposit, sorry, I mean two thousand five hundred", "forty for my half of the petrol, no, fifty"
    private func farNumber(_ i: Int, _ e: Int) -> [Word]? {
        let c = number(e)
        guard c > e, c >= n || pause(c - 1) != nil || ["before", "after", "by", "until", "please", "if", "because", "so", "but", "then"].contains(at(c)), let (s, rest) = before(i), !rest.isEmpty, Self.preps.contains(at(rest.lowerBound)), !["to", "from", "at", "by"].contains(at(rest.lowerBound)),
              !["at", "room", "floor", "page", "step", "chapter", "number", "from"].contains(at(s - 1)), !b[rest].contains(where: { Polish.isPlan($0) && $0 != "half" || ["i", "we", "he", "she", "they", "you", "and", "or"].contains($0) }) else { return nil }
        return swapped(s, e, c, rest)
    }
    /// "six years of experience, well, five and a half"
    private func wellNumber(_ i: Int) -> [Word]? {
        guard at(i) == "well" || at(i) == "or" && at(i + 1) == "well" || at(i) == "okay", pause(i - 1) == "," else { return nil }
        let e = at(i) == "or" ? i + 2 : i + 1, c = number(e)
        guard c > e, pause(c - 1) != nil, let (s, rest) = before(i), let f = b[rest].first, Self.periods.contains(f), !b[rest].contains("and") else { return nil }
        return swapped(s, e, c, rest)
    }
    /// "Thursdays and Fridays, I mean Fridays only", "Priya and Sam, sorry, I mean just Sam"
    private func onlyThat(_ i: Int, _ e: Int) -> [Word]? {
        let lead = ["just", "only"].contains(at(e)), x = lead ? e + 1 : e
        guard pause(i - 1) != "?", let m = (1...3).first(where: { m in x + m <= n && i - 2 * m - 1 >= 0 && b[(i - m)..<i].elementsEqual(b[x..<(x + m)]) && at(i - m - 1) == "and" }), open(x..<(x + m - 1)) else { return nil }
        let after = x + m, trail = !lead && pause(after - 1) == nil && ["only", "alone"].contains(at(after)), ends = trail && pause(after) == nil && ["now", "please"].contains(at(after + 1)) && pause(after + 1) != nil
        guard lead && (after >= n || pause(after - 1) != nil) || trail && (ends || after + 1 >= n || pause(after) != nil) else { return nil }
        let old = i - 2 * m - 1
        guard m == 1 || at(old) == at(i - m), open(old..<(i - 1)) else { return nil }
        // "He's coming with the kids": what comes before the first of the two stays.
        return joined(old, Array(words[e..<(trail ? after + 1 : after)]), trail ? after + 1 : after)
    }
    /// "Brian won't be in tomorrow, he has the dentist. Sorry, I mean on Thursday, not tomorrow."
    private func notThe(_ i: Int, _ e: Int) -> [Word]? {
        guard stops(i - 1), pause(i - 1) != "?", b[i..<e].contains("mean") || b[i..<e].contains("sorry"), let c = (e..<n).first(where: { stops($0) }) ?? Optional(n - 1), let k = (e + 1..<max(e + 1, min(c, e + 5))).first(where: { at($0) == "not" }), c - k <= 3 else { return nil }
        let m = c - k, f = from(i - 1), new = Array(words[e..<k])
        guard let o = (f + 1..<max(f + 1, i - m + 1)).last(where: { b[$0..<($0 + m)].elementsEqual(b[(k + 1)...c]) }), Polish.isPlan(at(c)) == Polish.isPlan(at(k - 1)), Polish.isPlan(at(c)) || !Polish.isFunctionWord(at(c)), !b[e..<k].contains(where: { Tidy.helpers.contains($0) || ["i", "we", "you", "he", "she", "they", "it"].contains($0) }) else { return nil }
        // "on Friday", where "on" stands there already
        let skip = new.count > 1 && at(o - 1) == at(e) ? 1 : 0
        var w = Array(words[..<o]) + new.dropLast().dropFirst(skip) + [closed(new[new.count - 1], like: words[o + m - 1])] + Array(words[(o + m)..<i])
        if c + 1 < n { w += words[(c + 1)...] }
        return w
    }
    /// "a script that deletes, no, archives all the projects"
    private func does(_ i: Int, _ e: Int) -> [Word]? {
        func verb(_ w: String) -> Bool { w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") && !Polish.isFunctionWord(w) && (Kinds.isDoing(String(w.dropLast())) || w.hasSuffix("es") && Kinds.isDoing(String(w.dropLast(2)))) }
        guard pause(i - 1) == ",", ["that", "which", "who", "it", "he", "she"].contains(at(i - 2)), pause(i - 2) == nil, at(i - 1) != at(e), at(i - 1).hasSuffix("s"), verb(at(i - 1)) || verb(at(e)), at(e).hasSuffix("s"), !at(e).hasSuffix("ss"), !Polish.isFunctionWord(at(e)), pause(e) == nil, e + 1 < n else { return nil }
        return joined(i - 1, Array(words[e...]), n)
    }
    /// "by tomorrow, no, by Monday is fine, so that …"
    private func isFine(_ i: Int, _ e: Int) -> [Word]? {
        guard Self.preps.contains(at(e)), let v = (e + 2..<max(e + 2, min(n - 1, e + 4))).first(where: { ["is", "works"].contains(at($0)) }), open(e..<v), b[(e + 1)..<v].allSatisfy(Polish.isPlan), let p = (max(from(i), i - 4)..<max(from(i), i - 1)).last(where: { at($0) == at(e) }), b[(p + 1)..<i].allSatisfy({ Polish.isPlan($0) || $0 == "the" }) else { return nil }
        let z = at(v) == "is" ? v + 1 : pause(v) != nil ? v : at(v + 1) == "too" ? v + 1 : v
        guard at(v) == "works" || ["fine", "better", "okay", "ok", "good", "enough", "easier"].contains(at(z)), pause(z) != nil else { return nil }
        return joined(p, Array(words[e..<(v - 1)]) + [closed(words[v - 1], like: words[z])], z + 1)
    }
    /// "Deploy on Thursday morning. Actually no, let's do Friday morning, since …"
    private func letsSay(_ i: Int, _ e: Int) -> [Word]? {
        let says = [["let's", "do"], ["let's", "say"], ["let's", "make", "it"], ["let's", "go", "with"], ["let's", "go", "for"], ["go", "for"], ["make", "it"], ["do"]]
        guard let l = says.first(where: { e + $0.count < n && b[e..<(e + $0.count)].elementsEqual($0) }), open(e..<(e + l.count)), pause(i - 1) != "?" else { return nil }
        let v = e + l.count; var z = v; while z < n, Polish.isPlan(at(z)) || Self.parts.contains(at(z)) { z += 1; if pause(z - 1) != nil { break } }
        guard z > v, z >= n || pause(z - 1) != nil || l.last == "say" && ["a", "per", "each", "every"].contains(at(z)) else { return nil }
        let f = from(i - 1); var s = i; while s > f, Polish.isPlan(at(s - 1)) || Self.parts.contains(at(s - 1)), s == i || pause(s - 1) == nil { s -= 1 }
        guard s < i, s > f, Polish.isMonthOrDay(at(v)) || ["today", "tomorrow", "tonight"].contains(at(v)) || l.last == "say" && Polish.isNumber(at(v)) && (v..<z).allSatisfy({ Polish.isNumber(at($0)) }) && (s..<i).allSatisfy({ Polish.isNumber(at($0)) }), Polish.isMonthOrDay(at(s)) == Polish.isMonthOrDay(at(v)), Polish.isNumber(at(s)) == Polish.isNumber(at(v)), !["and", "or", "not", "between"].contains(at(s - 1)), !b[f..<s].contains(where: { $0 == "not" || $0.hasSuffix("n't") }) else { return nil }
        return joined(s, Array(words[v..<z]), z)
    }
    /// "Rename it from user name to customer name. Sorry, I mean to account name.", "… in local storage. No, scratch that, in the user settings, so …"
    private func overStop(_ i: Int, _ e: Int) -> [Word]? {
        guard stops(i - 1), pause(i - 1) != "?", b[i..<e] != ["no"] || pause(i) != nil, let l = b[i..<e].last(where: { !Self.sounds.contains($0) }), !["well", "oh", "or", "actually"].contains(l) || pause(e - 1) != nil else { return nil }
        let c = (e..<n).first { pause($0) != nil } ?? n - 1, f = from(i - 1)
        guard c > e, !b[f..<i].contains(where: { $0 == "not" || $0 == "never" || $0.hasSuffix("n't") }) else { return nil }
        // A short piece that begins like the end of the sentence before.
        if Self.preps.contains(at(e)), c - e < 6, !["the", "a"].contains(at(c)), !["end", "meantime", "fact", "case", "general", "moment", "least", "first", "all", "way", "once"].contains(at(c)), !b[e...c].contains(where: { Tidy.helpers.contains($0) || ["i", "we", "you", "he", "she", "they", "it", "there"].contains($0) || $0.contains("'") }),
           let p = (max(f + 1, i - 7)..<max(f + 1, i - 1)).last(where: { at($0) == at(e) }), open(p..<(i - 1)), Polish.isPlan(at(i - 1)) == Polish.isPlan(at(c)), !b[(p + 1)..<i].contains(where: { Tidy.helpers.contains($0) || ["that", "which", "who", "when", "because"].contains($0) }) { return joined(p, Array(words[e...]), n) }
        return nil
    }
    /// "… and attach the raw numbers. Scratch that, attach only the summary.", "… then mention the prize from 2021. No, strike that, the prize from 2022."
    private func taken(_ i: Int) -> [Word]? {
        guard stops(i - 1), pause(i - 1) != "?" else { return nil }
        var e = i; while e < n, ["no", "oh", "wait", "actually", "sorry"].contains(at(e)) || Self.sounds.contains(at(e)) { e += 1 }
        guard ["scratch", "strike", "scrap", "delete"].contains(at(e)), at(e + 1) == "that", pause(e + 1) != nil else { return nil }
        e += 2
        guard e + 1 < n, pause(e) == nil else { return nil }
        let f = from(i - 1)
        // Two things to do, joined: only the second one is said anew.
        if Kinds.isDoing(at(e)), let v = (f + 2..<max(f + 2, i - 1)).last(where: { at($0) == at(e) && ["and", "then", "to"].contains(at($0 - 1)) }), at(e - 2) != "delete" || at(v + 1) == at(e + 1) { return joined(v, Array(words[e...]), n) }
        if at(e - 2) != "delete" || at(e + 1) == at(i - 1), let v = (f + 1..<max(f + 1, i - 2)).last(where: { at($0) == at(e) && at($0 + 1) == at(e + 1) }), i - v < 8, !Kinds.isDoing(at(e)) { return joined(v - f < 3 ? f : v, Array(words[e...]), n) }
        return nil
    }
    /// "Put the logo top left. No top right."
    private func placed(_ i: Int) -> [Word]? {
        guard at(i) == "no", i + 1 < n, Self.sides.contains(at(i + 1)), Self.sides.contains(at(i - 1)), pause(i - 1) != "?", pause(i - 1) != nil else { return nil }
        let z = Self.sides.contains(at(i + 2)) && pause(i + 1) == nil ? i + 2 : i + 1
        guard z >= n - 1 || pause(z) != nil else { return nil }
        let s = Self.sides.contains(at(i - 2)) && pause(i - 2) == nil ? i - 2 : i - 1
        guard i - s == z - i, !b[s..<i].elementsEqual(b[(i + 1)...z]) else { return nil }
        return joined(s, Array(words[(i + 1)...z]), z + 1)
    }
    /// "I spoke with Ruben. Um, with Robin, sorry, from the insurance company"
    private func trailing(_ i: Int) -> [Word]? {
        guard pause(i - 1) != nil, pause(i - 1) != "?" else { return nil }
        let e = Self.sounds.contains(at(i)) ? i + 1 : i
        guard Self.preps.contains(at(e)), at(i - 2) == at(e), pause(i - 2) == nil, pause(e) == nil, e + 3 < n, pause(e + 1) == ",", at(e + 2) == "sorry", pause(e + 2) == ",", at(e + 1) != at(i - 1), Polish.isPlan(at(e + 1)) == Polish.isPlan(at(i - 1)), Polish.isNameLike(words[e + 1].text) == Polish.isNameLike(words[i - 1].text), !Polish.isFunctionWord(at(e + 1)) else { return nil }
        return joined(i - 2, [words[e], bareOf(words[e + 1])], e + 3)
    }
    private static let lacking: Set<String> = ["wants", "needs", "says", "said", "thinks", "has", "is", "was", "gets", "likes", "asked", "gives", "will", "can", "should", "would", "are", "were", "want", "need", "have"]
    /// "the client wants, the client is asking for a second round", "can the sales team, can Yusra send me the numbers"
    private func sameSubject(_ i: Int) -> [Word]? {
        var s = from(i - 1); while s < i - 1, ["so", "and", "but", "well", "okay", "ok", "because", "basically", "now"].contains(at(s)) { s += 1 }
        let len = i - s
        guard len >= 2, len <= 7, open(s..<(i - 1)), i + 2 < n else { return nil }
        if len > 2, len < 6, Self.lacking.contains(at(i - 1)), i + len + 1 < n, b[s..<(i - 1)].elementsEqual(b[i..<(i + len - 1)]), ["the", "my", "our", "your", "his", "her", "their"].contains(at(s)), at(i + len - 1) != at(i - 1), open(i..<(i + len + 1)) { return joined(s, Array(words[i...]), n) }
        if len > 2, Self.asking.contains(at(s)), at(i) == at(s), ["the", "someone", "somebody", "anyone", "one"].contains(at(s + 1)), Polish.isNameLike(words[i + 1].text) || ["the", "someone", "you", "somebody"].contains(at(i + 1)), open(i..<(i + 3)), !Kinds.isDoing(at(i - 1)) || ["team", "office", "group", "department"].contains(at(i - 1)), !b[(s + 1)..<i].contains(where: { ["me", "it", "us", "them", "please"].contains($0) }), !b[i..<n].prefix(12).contains("or") { return joined(s, Array(words[i...]), n) }
        // "for last year, starting, starting in February"
        return nil
    }
    /// "I need size four no size five", "we land at Gatwick sorry Stansted at nine", "let's meet tonight well tomorrow morning"
    private func inOneBreath(_ i: Int) -> [Word]? {
        guard i >= 2, i + 1 < n, pause(i - 1) == nil, pause(i) == nil, pause(i - 2) == nil else { return nil }
        let next = at(i + 1)
        if ["no", "sorry"].contains(at(i)), at(i - 2) == next, !Polish.isFunctionWord(next), !Polish.isPlan(next), Polish.isNumber(at(i - 1)), Polish.isNumber(at(i + 2)), at(i - 1) != at(i + 2), pause(i + 1) == nil { return joined(i - 2, Array(words[(i + 1)...]), n) }
        if at(i) == "sorry", Self.preps.contains(at(i - 2)), proper(i - 1), proper(i + 1), at(i - 1) != next, !Tidy.helpers.contains(at(i + 2)), !["i", "we", "he", "she", "they", "you", "it", "and"].contains(at(i + 2)) { return joined(i - 1, Array(words[(i + 1)...]), n) }
        let near = ["today", "tonight", "tomorrow"]
        if ["well", "sorry"].contains(at(i)), near.contains(at(i - 1)), near.contains(next), at(i - 1) != next { return joined(i - 1, Array(words[(i + 1)...]), n) }
        return nil
    }
    private func proper(_ k: Int) -> Bool { k > 0 && k < n && words[k].text.first?.isUppercase == true && Polish.isNameLike(words[k].text) && !stops(k - 1) }
    /// "Plot six, no, plot seven is still empty.": the same thing with another number, whatever it is.
    private func sameNumbered(_ i: Int, _ e: Int) -> [Word]? {
        guard i >= 2, e + 1 < n, at(i - 2) == at(e), at(e).count > 2, !Polish.isFunctionWord(at(e)), !Polish.isPlan(at(e)), !Kinds.isDoing(at(e)) || Kinds.isThing(at(e)),
              Polish.isNumber(at(i - 1)), Polish.isNumber(at(e + 1)), at(i - 1) != at(e + 1), pause(i - 2) == nil, pause(e) == nil, !stops(i - 1) else { return nil }
        var new = Array(words[e...])
        // "…, plot seven, is next week": the pause belonged to the correction.
        if new.count > 2, new[1].text.last == ",", ["is", "are", "was", "were", "has", "will", "for", "on", "in", "at", "to", "from", "of", "by", "and"].contains(at(e + 2)) { new[1].text.removeLast() }
        return joined(i - 2, new, n)
    }
    /// "I, uh, we need two more chairs", "to gate, uh, to terminal two"
    private func someoneElse(_ i: Int, _ e: Int) -> [Word]? {
        guard pause(i - 1) == ",", pause(e) == nil, e + 1 < n else { return nil }
        if Self.starting.contains(at(i - 1)), Self.starting.contains(at(e)) || at(e) == "it", at(i - 1) != at(e), stops(i - 2) || pause(i - 2) == nil && ["so", "and", "but", "because", "then", "that", "if", "when", "said", "says", "think", "thinks", "hope", "know", "guess"].contains(at(i - 2)) { return joined(i - 1, Array(words[e...]), n) }
        let marked = ["gate", "terminal", "platform", "room", "floor", "page", "slide", "line", "row", "seat", "step", "chapter", "aisle", "level", "zone", "door"]
        if i >= 2, at(i - 2) == at(e), Self.preps.contains(at(e)), marked.contains(at(i - 1)), marked.contains(at(e + 1)), Polish.isNumber(at(e + 2)), pause(e + 1) == nil { return joined(i - 2, Array(words[e...]), n) }
        return nil
    }
    /// "the party is on the ninth, sorry, nineteenth and we need a tent", "the flight is at seven, sorry, eleven and I need a ride", "get there for eight, um, quarter to eight"
    private func valued(_ i: Int, _ e: Int, _ soft: Bool) -> [Word]? {
        guard pause(i - 1) == ",", i >= 2, pause(i - 2) == nil else { return nil }
        if soft, ["at", "for", "by", "until", "before", "after"].contains(at(i - 2)), Polish.isNumber(at(i - 1)), ["half", "quarter"].contains(at(e)), ["past", "to"].contains(at(e + 1)), Polish.isNumber(at(e + 2)), open(e..<(e + 2)) { return joined(i - 1, Array(words[e...]), n) }
        guard !soft, at(e) != at(i - 1), pause(e) == nil else { return nil }
        func ordinal(_ k: Int) -> Bool { k >= 0 && k < n && Repair.isOrdinal(b[k...k]) }
        let day = ordinal(i - 1) && ordinal(e), count = !day && Polish.isNumber(at(i - 1)) && Polish.isNumber(at(e)) && !ordinal(i - 1) && !ordinal(e)
        guard day || count, at(i - 2) == "the" || ["at", "to", "by", "until", "from", "for"].contains(at(i - 2)) else { return nil }
        let after = at(e + 1), goes = ["and", "but", "so", "because"].contains(after) && (Self.starting.contains(String(at(e + 2).prefix { $0 != "'" })) || ["it", "it's", "there", "there's", "please"].contains(at(e + 2)))
        guard goes || ["if", "when", "which", "because"].contains(after) || at(i - 2) == "the" && !Self.joining.contains(after) && !Polish.isNumber(after) && !Tidy.helpers.contains(after) else { return nil }
        return joined(i - 1, Array(words[e...]), n)
    }
    private static let bits = set("th sh wh ch st tr pl br cl fr gr bl fl sp str thr dr pr cr")
    /// "th the van", "m my flight", "w we should": the beginning of a word, then the word.
    private func bit(_ i: Int) -> [Word]? {
        let k = i - 1, f = at(k)
        guard !f.isEmpty, f.count < 4, at(i).count > f.count, at(i).hasPrefix(f), words[k].text == f, words[i].text.first?.isLowercase == true, pause(k) == nil else { return nil }
        guard Self.bits.contains(f) || f.count == 1 && (f.first.map { "bcdfghjklmnprstvwy".contains($0) } ?? false) && (k == 0 || pause(k - 1) != nil || "bfgklprw".contains(f) && Self.starting.union(["and", "that", "so", "to", "but"]).contains(at(k - 1))) else { return nil }
        return Array(words[..<k]) + words[i...]
    }
    /// "tape, glue, actually no glue Bao has some, and scissors", "milk eggs actually no eggs we have loads, bread": it is not on the list any more.
    private func notNeeded(_ i: Int) -> [Word]? {
        var j = i
        while ["oh", "actually", "wait", "um", "uh"].contains(at(j)) { j += 1 }
        guard at(j) == "no", pause(j) == nil, j > i || pause(i - 1) != nil, let m = (1...2).last(where: { m in i - m > 0 && j + m < n && b[(i - m)..<i].elementsEqual(b[(j + 1)...(j + m)]) }), !Polish.isFunctionWord(at(j + m)), !Polish.isPlan(at(j + m)) else { return nil }
        let r = j + m + 1
        guard ["we", "i", "you", "she", "he", "they", "we've", "i've"].contains(at(r)) || r < n && Polish.isNameLike(words[r].text), pause(r) == nil,
              let v = (r..<min(n, r + 4)).first(where: { ["have", "has", "got", "we've", "i've"].contains(at($0)) }),
              let c = (v + 1..<max(v + 1, min(n, v + 4))).first(where: { ["some", "loads", "plenty", "lots", "enough", "it", "them", "one", "already", "tons", "left", "those"].contains(at($0)) && (pause($0) != nil || at($0 + 1) == "and") }) else { return nil }
        var head = Array(words[..<(i - m)])
        if c == n - 1 { head[head.count - 1] = closed(head[head.count - 1], like: words[c]); return head }
        if Repair.small.contains(Polish.bare(head[head.count - 1].text)), head.count > 1 { head.removeLast() }
        if Repair.mark(head[head.count - 1]) == nil, pause(c) == "," { head[head.count - 1].text += "," }
        return head + words[(c + 1)...]
    }
    /// "the guy who, the guy from the bank"
    private func theOneWho(_ i: Int) -> [Word]? {
        guard i >= 3, pause(i - 1) == ",", ["who", "that"].contains(at(i - 1)), at(i - 3) == at(i), at(i - 2) == at(i + 1), ["the", "that", "a"].contains(at(i)), open((i - 3)..<(i - 1)), pause(i) == nil, pause(i + 1) == nil, Self.preps.contains(at(i + 2)) || ["with", "from", "next", "down", "over"].contains(at(i + 2)) else { return nil }
        return joined(i - 3, Array(words[i...]), n)
    }
    /// "cancel the gym, no wait, just pause the gym"
    private func doesInstead(_ i: Int, _ e: Int) -> [Word]? {
        let v = ["just", "only"].contains(at(e)) ? e + 1 : e
        guard v > e, pause(i - 1) == ",", Kinds.isDoing(at(v)), Lists.isChore(at(v)), let m = (2...4).last(where: { m in i - m >= 0 && v + m <= n && b[(i - m + 1)..<i].elementsEqual(b[(v + 1)..<(v + m)]) }), Kinds.isDoing(at(i - m)), Lists.isChore(at(i - m)), at(i - m) != at(v), open((i - m)..<(i - 1)), open(v..<(v + m - 1)), i - m == 0 || pause(i - m - 1) != nil || ["to", "and", "then", "please"].contains(at(i - m - 1)) else { return nil }
        return joined(i - m, Array(words[e...]), n)
    }
    /// "order the salmon, no not the salmon she had it yesterday, the chicken", "invite Fenwick, no not Fenwick he's away, invite Kemi"
    private func notBecause(_ i: Int, _ e: Int) -> [Word]? {
        guard at(e) == "not", pause(e) == nil, let m = (1...3).last(where: { m in i - m > 0 && e + m < n && b[(i - m)..<i].elementsEqual(b[(e + 1)...(e + m)]) }), open((i - m)..<(i - 1)), open((e + 1)..<(e + m + 1)), !Polish.isFunctionWord(at(i - 1)) else { return nil }
        let r = e + m + 1, p = i - m
        guard ["it", "he", "she", "they", "we", "i", "that", "you"].contains(String(at(r).prefix { $0 != "'" })), let c = (r + 1..<max(r + 1, min(n - 1, r + 9))).first(where: { pause($0) != nil }), pause(c) == "," else { return nil }
        let y = c + 1, z = (y..<n).first { pause($0) != nil } ?? n - 1
        guard z - y < 6 else { return nil }
        if ["the", "a", "an", "my", "our", "your"].contains(at(y)), at(y) == at(p), z > y { return joined(p, Array(words[y...]), n) }
        if at(y) == at(p - 1), Kinds.isDoing(at(y)), z > y { return joined(p - 1, Array(words[y...]), n) }
        if y == z, Polish.isNameLike(words[y].text), Polish.isNameLike(words[p].text) { return joined(p, Array(words[y...]), n) }
        return nil
    }
    /// "What I need is, uh, I need a second pair of eyes"
    private func whatIs(_ i: Int) -> [Word]? {
        let s = from(i - 1)
        var e = i; while Self.sounds.contains(at(e)) { e += 1 }
        guard pause(i - 1) == ",", i - s == 4, b[s] == "what", at(i - 1) == "is", Self.starting.contains(at(s + 1)), at(e) == at(s + 1), at(e + 1) == at(s + 2), open(s..<(i - 1)), pause(e) == nil, pause(e + 1) == nil, e + 2 < n else { return nil }
        return joined(s, Array(words[e...]), n)
    }
    /// "free between eight and twelve, no sorry, between twelve and four"
    private func between(_ i: Int, _ e: Int) -> [Word]? {
        guard at(e) == "between", pause(e) == nil, let p = (from(i - 1)..<i).last(where: { at($0) == "between" }), i - p <= 8, i - p >= 4, open(p..<(i - 1)), b[(e + 1)..<min(n, e + 7)].contains("and") else { return nil }
        return joined(p, Array(words[e...]), n)
    }
    /// "thirty nine, wait, forty nine forty nine dollars": the new one said twice.
    private func saidTwice(_ i: Int, _ e: Int) -> [Word]? {
        guard let k = (1...3).last(where: { k in e + 2 * k < n && b[e..<(e + k)].elementsEqual(b[(e + k)..<(e + 2 * k)]) && b[e..<(e + k)].allSatisfy { Polish.isNumber($0) } }), open(e..<(e + 2 * k)), Held.units.contains(at(e + 2 * k)) || Self.measures.contains(at(e + 2 * k)) else { return nil }
        return Array(words[..<e]) + words[(e + k)...]
    }
    /// "we start tomorrow. Uh, no, not tomorrow, on Monday"
    private func notThatDay(_ i: Int, _ e: Int) -> [Word]? {
        guard at(e) == "not", at(e + 1) == at(i - 1), Polish.isPlan(at(i - 1)), pause(e) == nil, pause(e + 1) == ",", pause(i - 1) != "?", e + 2 < n, pause(i - 2) == nil, !["not", "and", "or"].contains(at(i - 2)) else { return nil }
        let on = Self.preps.contains(at(e + 2)), v = on ? e + 3 : e + 2
        guard Polish.isPlan(at(v)), at(v) != at(i - 1), !Tidy.helpers.contains(at(v + 1)) else { return nil }
        let had = Self.preps.contains(at(i - 2))
        return joined(on && had ? i - 2 : i - 1, Array(words[(on || !had ? e + 2 : v)...]), n)
    }
    /// "Delete the, no don't delete, archive the old project", "send the, no don't send it, print the form"
    private func dont(_ i: Int, _ e: Int) -> [Word]? {
        guard ["don't", "not"].contains(at(e)), let p = (max(from(i - 1), i - 4)..<i).last(where: { at($0) == at(e + 1) }), Kinds.isDoing(at(p)), ["the", "a", "it", "this", "that", "my", "your", "our"].contains(at(i - 1)), pause(i - 1) == ",", open(p..<(i - 1)),
              let c = (e + 1..<min(n, e + 5)).first(where: { pause($0) != nil }), pause(c) == ",", c == e + 1 || ["it", "that", "this", "them"].contains(at(c)) && c == e + 2, c + 2 < n, Kinds.isDoing(at(c + 1)), !["and", "but", "just"].contains(at(c + 1)) else { return nil }
        return joined(p, Array(words[(c + 1)...]), n)
    }
    /// "The plumber comes on Wednesday. Sorry, Thursday night.", "to Wiebke. Sorry, Wencke, she's the new one", "the gate still needs paint, scratch that, the gate is done too"
    private func afterStop(_ i: Int, _ e: Int) -> [Word]? {
        if b[(e - 1)..<e] == ["that"], pause(i - 1) == ",", ["the", "my", "our", "your", "his", "her", "their"].contains(at(e)), !Polish.isFunctionWord(at(e + 1)), let s = (from(i - 1) + 1..<max(from(i - 1) + 1, i - 2)).last(where: { pause($0 - 1) != nil }), at(s) == at(e), at(s + 1) == at(e + 1), open(s..<(i - 1)), Tidy.helpers.contains(at(e + 2)) { return joined(s, Array(words[e...]), n) }
        // "landing on Wednesday. Sorry, Thursday night so the guest room has to be ready"
        if stops(i - 1), pause(i - 1) == ".", b[i..<e].contains("sorry"), Self.preps.contains(at(i - 2)), pause(i - 2) == nil, Polish.isMonthOrDay(at(i - 1)), Polish.isMonthOrDay(at(e)), at(e) != at(i - 1), !b[from(i - 1)..<i].contains(where: { $0 == "not" || $0.hasSuffix("n't") }) {
            let z = Self.parts.contains(at(e + 1)) && pause(e) == nil ? e + 1 : e
            if pause(z) != nil || ["so", "because", "and", "but", "if", "when"].contains(at(z + 1)) { return joined(i - 1, Array(words[e...]), n) }
        }
        guard stops(i - 1), pause(i - 1) == ".", b[i..<e].contains("sorry"), proper(i - 1), words[e].text.first?.isUppercase == true, Polish.isNameLike(words[e].text), at(e) != at(i - 1), pause(e) != nil, Self.preps.contains(at(i - 2)), pause(i - 2) == nil else { return nil }
        // Two names that sound nearly the same.
        let x = Array(at(i - 1)), y = Array(at(e))
        guard x.count > 2, y.count > 2, x[0] == y[0], abs(x.count - y.count) < 3, zip(x, y).filter({ $0 == $1 }).count * 2 >= min(x.count, y.count) else { return nil }
        return joined(i - 1, Array(words[e...]), n)
    }
}
