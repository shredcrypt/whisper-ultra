import Foundation

/// Where the meaning decides: "Are we meeting at five? No, at six." is an answer, "John called, I mean Joan called, about it" is a slip,
/// "Don't scratch it, it'll get worse" is neither. English only.
extension Stays {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let he = set("i you he she we they it")

    static func sense(_ words: [Word], _ b: [String], pauses: [Character?], ends: [Bool]) -> [ClosedRange<Int>] {
        let n = b.count
        guard n >= 4 else { return [] }
        var out: [ClosedRange<Int>] = []
        func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
        func pause(_ k: Int) -> Character? { k >= 0 && k < n ? pauses[k] : "." }
        func starts(_ k: Int) -> Bool { k <= 0 || k <= n && ends[k - 1] }
        func hold(_ a: Int, _ z: Int) { if a <= z { out.append(max(0, a)...min(n - 1, z)) } }
        for i in 0..<n {
            let next = at(i + 1)
            // "Don't scratch it, it'll only get worse.", "Leave it, it's hot."
            if b[i] == "it", pause(i) == ",", ["it'll", "it's", "it", "it'd"].contains(next), i > 0, pause(i - 1) == nil, Kinds.isDoing(b[i - 1]) || ["leave", "let", "touch"].contains(b[i - 1]), starts(i - 1) || i > 1 && starts(i - 2) && ["don't", "never", "please", "just", "you"].contains(b[i - 2]) { hold(i, i + 1) }
            // "The dress is like new."
            if b[i] == "like", next == "new", pause(i) == nil, pause(i + 1) != nil || ["and", "but", "again", "after"].contains(at(i + 2)), i > 0, pause(i - 1) == nil { hold(i - 1, i + 1) }
            // "I for one welcome the change."
            if he.contains(b[i]), next == "for", at(i + 2) == "one", pause(i) == nil || pause(i) == ",", pause(i + 1) == nil, i == 0 || starts(i) || ["and", "but", "so"].contains(b[i - 1]) { hold(i, i + 2) }
            // "That's simple, and I like simple, but it means we pay the same."
            if b[i] == "i", ["like", "love", "hate", "prefer", "want", "need", "enjoy"].contains(next), i > 1, ["and", "but"].contains(b[i - 1]), pause(i - 2) == ",", at(i + 2) == b[i - 2], pause(i + 2) != nil { hold(i - 2, i + 2) }
            // "He kept saying, I'm fine, I'm fine, but he was limping."
            if ["saying", "repeating", "shouting", "yelling", "muttering", "whispering", "chanting"].contains(b[i]), let c = (i + 1..<min(n, i + 7)).first(where: { pause($0) != nil && $0 > i }), pause(c) == "," {
                let k = c - i, z = c + k
                if z < n, k > 0, b[(i + 1)...c].elementsEqual(b[(c + 1)...z]) { hold(i + 1, z) }
            }
            // "Are we meeting at five? No, at six.": a question and its answer. "Can we meet at five? No, at six?" is one thing put right.
            if b[i] == "no", i > 2, words[i - 1].text.last == "?", let s = (0..<(i - 1)).last(where: { starts($0) }), Swaps.Text(words).answers(i), let z = (i + 1..<n).first(where: { ends[$0] }) { hold(s, z) }
            // "Call the plumber, or rather, let me call him since he owes me.": who is meant stands only in front.
            if b[i] == "or", next == "rather", i > 1, pause(i - 1) != nil, let s = (0..<i).last(where: { starts($0) }), i - s < 8 {
                let e = i + 2, z = (e..<max(e, min(n, e + 6))).first { ["him", "her", "them", "it"].contains(b[$0]) }
                if let z, b[s..<i].contains(where: { Kinds.isDoing($0) && b[e..<z].contains($0) }), ["let", "i'll", "i", "we", "we'll", "can", "should"].contains(at(e)) { hold(s, i - 1) }
            }
            // "That's what friends are for, for better or worse.", "The one I told you about, about ten years old."
            if ["for", "about", "with", "to", "of", "in"].contains(b[i]), next == b[i], pause(i) == ",", pause(i + 1) == nil, i > 1, !Swaps.dets.contains(at(i + 2)), let s = (0...i).last(where: { starts($0) }), b[s..<i].contains(where: { ["what", "who", "where", "whatever", "whoever", "one", "ones", "thing", "things"].contains($0) }) { hold(i, i + 1) }
            // "What did you talk about, about the wedding?", "the one you were looking at, at the market". "What do you think of, of the plan?" is a stumble.
            if ["for", "about", "with", "to", "of", "in", "at", "on", "from"].contains(b[i]), next == b[i], pause(i) == ",", pause(i + 1) == nil, i > 2, b[i - 1] != "think", let s = (0...i).last(where: { starts($0) }), let z = (i..<n).first(where: { ends[$0] }) {
                let persons = Set(["i", "you", "he", "she", "we", "they"]), helping = Set(["did", "do", "does", "are", "is", "was", "were", "have", "has", "will", "would", "can", "could", "should"])
                let asks = words[z].text.last == "?" && (s..<min(i, s + 3)).contains { ["what", "who", "where"].contains(b[$0]) && helping.contains(at($0 + 1)) && persons.contains(at($0 + 2)) }
                let which = (s + 1..<max(s + 1, i - 1)).contains { ["one", "ones", "thing", "things"].contains(b[$0]) && persons.contains(b[$0 + 1]) }
                if asks || which { hold(i, i + 1) }
            }
            // "You did what, what were you thinking?"
            if b[i] == "what", next == "what", pause(i) == ",", i > 0, ["did", "said", "do", "want", "bought", "told"].contains(b[i - 1]), let s = (0...i).last(where: { starts($0) }), i - s < 4 { hold(s, i + 1) }
            // "In the end, the end result was good."
            if i > 1, pause(i) == ",", next == b[i - 1], at(i + 2) == b[i], ["the", "a", "my", "our", "your"].contains(next), ["in", "at", "on", "by", "for", "after", "before", "with"].contains(b[i - 2]), starts(i - 2), pause(i - 1) == nil, pause(i - 2) == nil, pause(i + 2) == nil, Kinds.isThing(b[i]), Kinds.isThing(at(i + 3)) { hold(i - 1, i + 2) }
            // "Ring flat B, not A, um, the A buzzer is dead.": the letter.
            if b[i] == "a", words[i].text.first == "A", !starts(i), pause(i) != nil { hold(i - 1, i) }
        }
        return out
    }
}

/// A second thought that is a sentence of its own: "Ask Tom, or actually Lisa knows more about it.", "Let's order Thai, actually Indian sounds better."
/// Marked before anything is cleaned up, so nothing in front of it is taken out. "Ask Tom, or actually Lisa." still puts it right.
extension Stays {
    private static let turning = set("or actually no nope wait sorry well oh hmm um uh er erm")
    private static let hums = set("um uh er erm hmm oh")
    /// After these a sentence may begin, so the words behind them can be its first ones: "I think Tom, no, Lisa handles it".
    private static let leading = set("think thinks thought know knows knew say says said hope hopes guess believe bet sure if when whenever that because whether while since until before after once as so and or but where why how what who which whose than tell told heard hear wish mean means suppose see make makes let lets ensure imagine assume maybe perhaps notice remember")
    private static let persons = set("i you he she we they it")
    private static let finite = set("is are was were has have had will would can could should might may must does do did isn't aren't wasn't weren't hasn't haven't hadn't won't wouldn't can't couldn't shouldn't doesn't don't didn't")
    /// Said of something in one word: "tacos sound good", "Mike handles that".
    private static let saying = set("sound look work seem feel taste know need want like make take get go come cost run fit suit")
    private static let seeming = set("sounds sound looks look seems seem feels feel tastes taste smells smell works work suits fits goes is are would might")
    private static let judged = set("good better best fine great nice nicer perfect right easier easiest fun cheaper faster quicker closer safer nearer simpler amazing lovely wonderful ok okay enough too way much even more well")
    private static let into = set("to in on at for from with by into under over near about of off through during without between around if when whenever where what who which that because since until before after while than as and or but not just only maybe let's lets let please then so how why via per")

    static func own(_ words: [Word]) -> [Word] {
        let n = words.count
        guard n >= 5 else { return words }
        let b = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }
        var w = words, i = 1
        func pause(_ k: Int) -> Character? { Repair.mark(words[k]) }
        func named(_ k: Int) -> Bool { words[k].text.first?.isUppercase == true && Polish.isNameLike(words[k].text) }
        while i < n - 2 {
            let from = i; i += 1
            // "hold on", "hang on", "I mean"
            func longer(_ k: Int) -> Bool { k + 1 < n && (["hold", "hang"].contains(b[k]) && b[k + 1] == "on" || b[k] == "i" && b[k + 1] == "mean" && pause(k + 1) == ",") }
            guard turning.contains(b[from]) || longer(from), let p = pause(from - 1), ",.?!—–".contains(p), !hums.contains(b[from - 1]) || from < 2 else { continue }
            var e = from, long = false; while e < n, turning.contains(b[e]) || longer(e) { if longer(e) { long = true; e += 1 }; e += 1 }
            guard e < n - 1, b[from..<e].contains(where: { !hums.contains($0) && $0 != "or" && $0 != "well" }) else { continue }
            i = e
            // "Plot six, no, plot seven is still empty.": another number.
            if from >= 2, b[from - 2] == b[e], Polish.isNumber(b[from - 1]), Polish.isNumber(b[e + 1]) { continue }
            let c = (e..<n).first { pause($0) != nil } ?? n - 1
            if let v = second(words, b, from, e, c) ?? told(words, b, from, e, c, named) {
                let end = from - 1, s = (0..<end).last { Repair.ends(words[$0]) }.map { $0 + 1 } ?? 0
                for k in s...v where !hums.contains(b[k]) && !(k + 1 < n && b[k] == b[k + 1]) { w[k].kept = true }
                continue
            }
            if long { i = from + 1; continue }
            // "Tomorrow morning, sorry, my banking app is down.": a reason, not a second thought.
            if b[from..<e].allSatisfy({ hums.contains($0) || $0 == "sorry" }), ["my", "our", "i'm", "we're"].contains(b[e]) { continue }
            guard !"?!".contains(p), let v = act(words, b, e, c, named) else { continue }
            // What was said before it has to be a whole thought too, with its own verb, and not the same one.
            let end = from - 1, s = (0..<end).last { Repair.ends(words[$0]) }.map { $0 + 1 } ?? 0
            let a = (s..<end).last { pause($0) != nil || leading.contains(b[$0]) }.map { $0 + 1 } ?? s
            guard end - a >= 1, does(words, b, a, end), !b[s...end].contains(where: { Repair.stem($0) == Repair.stem(b[v]) }) else { continue }
            for k in max(s, end - 4)...v where !hums.contains(b[k]) && !(k + 1 < n && b[k] == b[k + 1]) { w[k].kept = true }
        }
        return w
    }
    /// "I will take the train. Actually, I love the train.": the verb of the second thought, when it is one.
    private static func second(_ words: [Word], _ b: [String], _ from: Int, _ e: Int, _ c: Int) -> Int? {
        let end = from - 1, s = (0..<end).last { Repair.ends(words[$0]) }.map { $0 + 1 } ?? 0
        // "Did the parcel come? Actually, the parcel came.": an answer, not another way to ask.
        let asks = ["can", "could", "will", "would", "did", "do", "does", "should", "shall", "is", "are", "was", "were", "have", "has"].contains(b[s]), told = asks && Repair.mark(words[c]) != "?"
        if told, words[end].text.last == "?", !persons.contains(b[e]), Repair.small.contains(b[e]) || Polish.isNameLike(words[e].text), let v = (e + 1..<min(c + 1, e + 4)).first(where: { Tidy.pasts.contains(b[$0]) || finite.contains(b[$0]) }) { return v }
        guard let new = Thought.read(b, e, c + 1) else { return nil }
        // "Can you send me the address? Actually, you sent me the address."
        if told, words[end].text.last == "?" || new.frame == .past && (new.verb != "be" || new.who != "it") && new.verb != "say", !["mean", "know"].contains(new.verb), end - s >= 2 { return new.at }
        // "I was going to, actually, I went by bus": the first was broken off.
        guard end - s >= 2, !["to", "the", "a", "an", "my", "your", "our", "his", "her", "their", "of", "for", "with", "from", "and", "or", "but", "is", "are", "was", "were", "i", "we", "he", "she", "they", "will", "would", "can", "could", "should", "might", "must", "not", "that"].contains(b[end]), !words[s...end].contains(where: { $0.text.hasSuffix(":") }), let old = Thought.first(b, s, end + 1), !["mean", "know"].contains(new.verb) || new.verb == "know" && new.who != "you" || new.verb == "mean" && new.who != "i", new.differs(from: old) else { return nil }
        // "Dinner is at seven, sorry, it's at eight.": "it" is still the dinner.
        if new.verb == "be", new.who == "it" || ["sorry", "wrong"].contains(new.at < b.count ? b[new.at] : "") { return nil }
        // "It was cold, no, it was raining.": both say how it was.
        if new.who == "it", old.who == "it", e + 1 < b.count, b[e].contains("'") ? b[s] == b[e] : b[s] == b[e] && b[s + 1] == b[e + 1] { return nil }
        // "Kim said she'd call them, or was it, no, she said she'd email them."
        if new.verb == "say", b[s...end].contains(where: { ["say", "says", "said"].contains($0) }) { return nil }
        // "I'll bring the drinks and you bring dessert, actually, you bring salad.": the last of what was said is said again.
        for k in s..<end where b[k].hasPrefix(new.who) {
            if let t = Thought.read(b, k, end + 1), t.who == new.who, t.verb == new.verb, !(new.who != old.who && t.at == old.at) { return nil }
        }
        return new.at
    }
    private static let happened = set("fell went broke took came ran gave ate saw drove flew wrote spoke forgot chose grew knew threw rang sang drank swam rose stole woke wore did was were left lost won died arrived started stopped ended failed worked crashed happened burned burnt")
    /// "We should order the cake today. No, the cake fell down.", "Is my sister coming? Sorry, my sister hates parties.": the same person or thing, and what it does. Its verb.
    private static func told(_ words: [Word], _ b: [String], _ from: Int, _ e: Int, _ c: Int, _ named: (Int) -> Bool) -> Int? {
        let end = from - 1, s = (0..<end).last { Repair.ends(words[$0]) }.map { $0 + 1 } ?? 0, tags = Kinds.of(words[e...c].map(\.text))
        guard end - s >= 2, Repair.mark(words[c]) != "?", named(e) || ["the", "my", "our", "your", "his", "her", "their", "this", "that"].contains(b[e]) else { return nil }
        func verb(_ v: Int) -> Bool {
            let w = b[v], next = v < c ? b[v + 1] : ""
            if finite.contains(w) || happened.contains(w) { return !["did", "do", "does"].contains(w) || v < c }
            guard tags[v - e] == .verb, v < c else { return false }
            return w.hasSuffix("s") && !w.hasSuffix("ss") && Kinds.isDoing(Thought.base(w)) || (w.hasSuffix("ed") || Tidy.pasts.contains(w)) && ["the", "a", "an", "my", "our", "it", "me", "us", "him", "them", "his", "their"].contains(next)
        }
        // Whoever it is about, and the word behind that.
        for h in e...min(c, e + 3) where h > e || named(e) {
            guard h < c, Repair.mark(words[h]) == nil, !finite.contains(b[h]), !into.contains(b[h]), !persons.contains(b[h]) else { return nil }
            var v = h + 1; while v < c, ["already", "just", "really", "also", "still", "never", "always", "actually", "now", "only"].contains(b[v]) { v += 1 }
            // "…, I mean Munich, no, Berlin was right": that puts it right. "the blue one": which one.
            if ["was", "is"].contains(b[v]), v < c, ["right", "correct", "fine", "better"].contains(b[v + 1]) || ["one", "ones"].contains(b[h]) { return nil }
            guard !Polish.isFunctionWord(b[h]), verb(v), let o = (s...end).last(where: { b[$0] == b[h] }) else { continue }
            // Asked about, or something was to be done with it: then it is no other end of that sentence.
            // "The first test passed": that is who it is about.
            let first = o - s <= 3 && Repair.small.contains(b[s]) && !b[(s + 1)..<max(s + 1, o)].contains { Polish.isFunctionWord($0) || Kinds.isDoing($0) && !Kinds.isThing($0) || $0.hasSuffix("s") }
            let p = first ? s : (s..<o).last { !Repair.small.contains(b[$0]) || $0 == s }.map { $0 + (Repair.small.contains(b[$0]) ? 0 : 1) } ?? s
            let asks = words[end].text.last == "?"
            if asks || p > s && (o == end || !finite.contains(b[o + 1]) && !happened.contains(b[o + 1])) { return v }
            guard p == s, o < end, let new = Thought.read(["he"] + b[(h + 1)...c], 0, c - h + 1), let old = Thought.read(["he"] + b[(o + 1)...end], 0, end - o + 1), new.differs(from: old) || Self.turns(words, b, o + 1, end, h + 1, c) else { return nil }
            return v
        }
        return nil
    }
    /// "is for Tom" and "is ready", "is on Main Street" and "is closed": where it is or whom it is for, and then how it is.
    private static func turns(_ words: [Word], _ b: [String], _ o: Int, _ end: Int, _ v: Int, _ c: Int) -> Bool {
        guard o < end, v < c, b[o] == b[v], ["is", "are", "was", "were"].contains(b[o]), ["for", "on", "in", "at", "from", "with", "by"].contains(b[o + 1]) else { return false }
        return !Polish.isPlan(b[v + 1]) && !Polish.isFunctionWord(b[v + 1]) && !Tidy.places.contains(b[v + 1]) && Kinds.of(words[(v - 1)...c].map(\.text))[2] == .adjective
    }
    /// The verb of the sentence that begins at `e`: its subject comes first, and nothing in between ties it to what was said before.
    private static func act(_ words: [Word], _ b: [String], _ e: Int, _ c: Int, _ named: (Int) -> Bool) -> Int? {
        guard e < c, !into.contains(b[e]), !finite.contains(b[e]), !persons.contains(b[e]), !b[e].contains("'") else { return nil }
        // "No, sorry, number two is get the visas", "Sorry, three is buy a bell": the item of a list. "Actually six is better" is a thought.
        if ["number", "item", "step", "point", "bullet", "question", "rule"].contains(b[e]) || Polish.isNumber(b[e]) && !(e + 2 < words.count && seeming.union(finite).contains(b[e + 1]) && judged.contains(b[e + 2])) { return nil }
        func pause(_ w: Word) -> Character? { Repair.mark(w) }
        let tags = Kinds.of(words[e...c].map(\.text))
        for v in (e + 1)...min(c, e + 5) {
            if into.contains(b[v - 1]) && v - 1 > e { return nil }
            let last = v - 1
            // "the one Tom likes", "the one he likes": that tells which one.
            if v - e >= 2, persons.contains(b[last]) || named(last) && !named(last - 1) && Repair.small.contains(b[e]) { return nil }
            if finite.contains(b[v]) { return v }
            let next = v < c ? b[v + 1] : ""
            if v == c ? ["works", "helps", "fits", "counts", "suits"].contains(b[v]) : pause(words[v]) == nil && seeming.contains(b[v]) && judged.contains(next) { return v }
            guard v < c, !Polish.isFunctionWord(b[v]), !Polish.isPlan(b[v]) else { continue }
            if tags[v - e] == .verb, b[v].hasSuffix("s"), !b[v].hasSuffix("ss"), Kinds.isDoing(String(b[v].dropLast())) || Kinds.isDoing(String(b[v].dropLast(2))) { return v }
            if saying.contains(b[v]), Polish.isPlural(b[last]), tags[v - e] == .verb { return v }
            if tags[v - e] == .verb, b[v].hasSuffix("ed") || Tidy.pasts.contains(b[v]) && !saying.contains(b[v]), ["it", "that", "this", "the", "them", "him", "her", "me", "us", "you", "already", "my", "our"].contains(next) { return v }
        }
        return nil
    }
    /// A sentence of its own begins at `e`, not with "I" or "it": "the weather's better", "Eva has the drinks".
    static func speaks(_ words: [Word], _ e: Int) -> Bool {
        let b = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }, c = (e..<words.count).first { Repair.mark(words[$0]) != nil } ?? words.count - 1
        if let v = (e..<min(c, e + 3)).first(where: { b[$0].hasSuffix("'s") }), v > e || b[e].hasSuffix("'s"), judged.contains(b[v + 1]) || into.contains(b[v + 1]) || b[v + 1].hasSuffix("ing") || b[v + 1].hasSuffix("ed") || b[v + 1] == "not" { return true }
        // "my car broke down"
        if Swaps.dets.contains(b[e]), let v = (e + 2..<max(e + 2, min(c + 1, e + 4))).first(where: { Tidy.pasts.contains(b[$0]) }), !into.contains(b[v - 1]) { return true }
        return act(words, b, e, c) { words[$0].text.first?.isUppercase == true && Polish.isNameLike(words[$0].text) } != nil
    }
    /// Something is done or said in the words from `a` to `z`: "ask Tom", "we can do Monday", "let's order Thai".
    private static func does(_ words: [Word], _ b: [String], _ a: Int, _ z: Int) -> Bool {
        var a = a; while a < z, hums.contains(b[a]) || ["please", "just", "also", "then", "hey", "okay", "ok"].contains(b[a]) { a += 1 }
        if b[a] == "let's" || Kinds.isDoing(b[a]) && !Polish.isPlan(b[a]), a < z { return true }
        for k in a..<z where finite.contains(b[k]) || persons.contains(String(b[k].prefix { $0 != "'" })) && (b[k].contains("'") || k + 1 < z && !Polish.isFunctionWord(b[k + 1])) { return true }
        return false
    }
}

extension Swaps.Text {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let sayers = set("he she we they i you it"), little = set("on in at to for of with from by the a an my your our his her their and but or so if as like is are was were actually because")
    private static let being = set("am is are was were has had have do does did will would can could should might must")
    private static let titled = set("mr mrs ms dr miss prof")
    func raised(_ k: Int) -> Word { var x = w[k]; x.text = Polish.capitalised(x.text); return x }
    private func told(_ k: Int, _ m: String) -> Word { var x = w[k]; x.text = bared(x.text) + m; return x }
    private func tail(_ k: Int) -> String { w[k].text.last.map { ",.?!;:".contains($0) ? String($0) : "" } ?? "" }
    private func upper(_ k: Int, like j: Int) -> Word { var x = w[k]; if w[j].text.first?.isUppercase == true { x.text = Polish.capitalised(x.text) }; return x }
    /// Behind "no", "sorry", "I mean", "or rather" and the like; nil when only "um" or nothing stands there.
    private func behind(_ i: Int) -> Int? {
        var e = i, cue = false
        while e < n - 1 {
            if Swaps.sounds.contains(b[e]) || ["oh", "well"].contains(b[e]), mark(e) != nil { e += 1; continue }
            if b[e] == "i", ["mean", "meant"].contains(at(e + 1)) || b[e] == "or" && at(e + 1) == "rather" || ["scratch", "make"].contains(b[e]) && at(e + 1) == "that" { e += 2; cue = true; continue }
            // "no, actually wait for me"
            if b[e] == "wait", mark(e) == nil, ["for", "until", "till", "here", "there", "a", "and", "outside", "with"].contains(at(e + 1)) { break }
            if ["no", "sorry", "wait", "actually"].contains(b[e]), mark(e) == "," || e > i || b[e] == "actually" { if b[e] == "no", mark(e) != ",", at(e + 1) != "wait", at(e + 1) != "actually", at(e + 1) != "sorry" { break }; e += 1; cue = true; continue }
            break
        }
        return cue && e < n && !ends(e - 1) ? e : nil
    }

    func sense(_ i: Int) -> [Word]? {
        guard i > 0, i < n else { return nil }
        if let x = begunAgain(i) ?? doubled(i) ?? scratched(i) { return x }
        guard mark(i - 1) == ",", i > 1, let e = behind(i) else { return nil }
        if let x = goesOn(i, e) { return x }
        return itWas(i, e) ?? makeIt(i, e) ?? sameEnd(i, e) ?? oneAfter(i, e) ?? notThat(i, e) ?? afterAll(i, e) ?? sameStart(i, e) ?? nameFor(i, e) ?? noonFor(i, e) ?? partOfDay(i, e)
    }
    /// "Are we meeting at five? No, at six." begins its answer here.
    func answers(_ i: Int) -> Bool {
        guard i > 2, b[i] == "no", mark(i) == ",", w[i - 1].text.last == "?", !["sorry", "wait", "actually", "i", "make", "scratch", "no"].contains(at(i + 1)) || at(i + 1) == "i" && at(i + 2) != "mean" && at(i + 2) != "meant" else { return false }
        let s = since(i - 1)
        guard i - s > 3, ["is", "are", "do", "does", "did", "was", "were", "has", "have", "isn't", "aren't", "don't", "doesn't", "didn't", "wasn't"].contains(b[s]), let z = (i + 1..<n).first(where: { ends($0) }) else { return false }
        return w[z].text.last == "."
    }
    /// "Feed the cat twice, I mean once, a day.", "until 2, I mean 3, p.m.", "Table 6, no, table 16, wants the bill.", "He typed, I mean he wrote, the whole letter":
    /// the pause behind the new words belongs to the slip, and what follows goes on with the sentence.
    private func goesOn(_ c: Int, _ e: Int) -> [Word]? {
        guard let r = (e..<min(n - 1, e + 4)).first(where: { mark($0) != nil }), mark(r) == ",", w[r].text.last == "," else { return nil }
        let next = b[r + 1], s = (0..<(c - 1)).last { mark($0) != nil }.map { $0 + 1 } ?? 0
        let often = ["a", "per", "every", "each"].contains(next) && ["day", "week", "month", "year", "night", "hour", "minute"].contains(at(r + 2)) && (["once", "twice", "times"].contains(b[r]) || number(b[r]) || Held.units.contains(b[r]))
        let clock = ["pm", "am", "p.m", "a.m", "o'clock"].contains(next) && number(b[r])
        let does = (s == 0 || ends(s - 1)) && c - s <= 3 && b[r] != b[c - 1] && b[s] == b[e] && content(b[s]) && next.count > 3 && next.hasSuffix("s") && !next.hasSuffix("ss") && Kinds.isDoing(String(next.dropLast())) && mark(r + 1) == nil
        let what = c - s == 2 && r == e + 1 && b[s] == b[e] && Self.sayers.contains(b[e]) && Swaps.dets.contains(next) && !Polish.isFunctionWord(b[r])
        guard often || clock || does || what else { return nil }
        var a = w; a[r].text = bared(a[r].text)
        return a
    }
    /// "and on, um, on Wednesday", "is like, um, like new", "I actually, um, actually forgot", "It's, um, it is what it is"
    private func begunAgain(_ i: Int) -> [Word]? {
        guard mark(i - 1) == ",", Swaps.sounds.contains(b[i]) else { return nil }
        var e = i; while e < n, Swaps.sounds.contains(b[e]) { if ends(e) { return nil }; e += 1 }
        guard e + 1 < n else { return nil }
        if b[e] == b[i - 1], Self.little.contains(b[e]), mark(e) == nil, i < 2 || b[i - 2] != b[e] { return Array(w[..<(i - 1)]) + [upper(e, like: i - 1)] + w[(e + 1)...] }
        let long = ["it's": "it is", "that's": "that is", "he's": "he is", "she's": "she is", "i'm": "i am", "we're": "we are", "they're": "they are", "you're": "you are"]
        if let l = long[b[i - 1]], b[e] + " " + at(e + 1) == l, mark(e) == nil { return Array(w[..<(i - 1)]) + [upper(e, like: i - 1)] + w[(e + 1)...] }
        return nil
    }
    /// "so so that", "I saw that that he was crying", "that that neighbours should", "Mrs. Kowalski Mrs. Kowalski", "including the material and including the material and", "and please and please"
    private func doubled(_ i: Int) -> [Word]? {
        func open(_ a: Int, _ z: Int) -> Bool { !(a..<z).contains { mark($0) != nil } }
        if b[i] == b[i - 1], mark(i - 1) == nil, mark(i) == nil, i + 1 < n {
            let next = b[i + 1], plural = next.count > 4 && next.hasSuffix("s") && !next.hasSuffix("ss") && !next.contains("'") && Kinds.isThing(next)
            // "a 429, wait wait two seconds and try again"
            if b[i] == "wait", number(next) || ["until", "till"].contains(next), i + 2 < n, Held.units.contains(b[i + 2]) || !number(next) { return Array(w[..<i]) + w[(i + 1)...] }
            // "if you've had had a chance"
            if b[i] == "had", i > 1, ["have", "has", "you've", "i've", "we've", "they've", "haven't", "hasn't"].contains(b[i - 2]), mark(i - 2) == nil { return Array(w[..<i]) + w[(i + 1)...] }
            // "what I got was was a medium"; "what it was was a mess" needs both.
            if ["is", "was"].contains(b[i]), i > 3, Tidy.pasts.contains(b[i - 2]), !["was", "were", "had", "did", "been"].contains(b[i - 2]), mark(i - 2) == nil, Self.sayers.contains(b[i - 3]), b[i - 4] == "what" { return Array(w[..<i]) + w[(i + 1)...] }
            if b[i] == "so", next == "that" { return Array(w[..<i]) + w[(i + 1)...] }
            if b[i] == "that", i > 1, Self.sayers.contains(next) || plural, Self.being.contains(at(i + 2)), mark(i + 2) == nil { return Array(w[..<i]) + w[(i + 1)...] }
            if ["in", "on", "at"].contains(b[i]), i > 1, ["time", "day", "year", "place", "world", "once", "week", "month"].contains(b[i - 2]), ["what", "my", "the", "a", "our", "your", "this", "that"].contains(next) { return Array(w[..<i]) + w[(i + 1)...] }
        }
        if i >= 2, i + 1 < n, Self.titled.contains(b[i]), b[i - 2] == b[i], b[i - 1] == b[i + 1], w[i - 1].text.last?.isLetter == true { return Array(w[..<i]) + w[(i + 2)...] }
        // "please tell Ms. Brandt please tell Ms. Brandt before the end of the month"
        for k in 3...6 where i >= k && i + k <= n && Self.titled.contains(b[i + k - 2]) && w[i - 1].text.last?.isLetter == true && equal((i - k)..<i, i..<(i + k)) && !(i - k..<i - 2).contains(where: { mark($0) != nil }) { return Array(w[..<i]) + w[(i + k)...] }
        guard b[i] == "and", mark(i) == nil, i + 2 < n else { return nil }
        for k in (2...4).reversed() where i - k > 0 && i + k + 1 < n && b[i + k + 1] == "and" && ["including", "with", "for", "without", "plus"].contains(b[i + 1]) {
            if equal((i - k)..<i, (i + 1)..<(i + k + 1)), open(i - k, i), open(i + 1, i + k + 1) { return Array(w[..<i]) + w[(i + k + 1)...] }
        }
        if i >= 2, ["please", "then", "also"].contains(b[i + 1]), b[i - 1] == b[i + 1], b[i - 2] == "and", mark(i - 1) == nil, mark(i - 2) == nil, mark(i + 1) == nil { return Array(w[..<i]) + w[(i + 2)...] }
        return nil
    }
    /// "Apples, bananas, scratch bananas, grapes"
    private func scratched(_ i: Int) -> [Word]? {
        guard ["scratch", "strike", "forget"].contains(b[i]), mark(i) == nil, mark(i - 1) == ",", let r = (i + 1..<min(n, i + 4)).first(where: { mark($0) != nil }), i > 1 else { return nil }
        var o = i + 1; if ["the", "that", "those"].contains(b[o]), o < r { o += 1 }
        let k = r - o + 1, p = i - k
        guard p > 0, equal(p..<i, o..<(r + 1)), content(b[r]), mark(p - 1) != nil, mark(p - 1) != "." || mark(r) == "," else { return nil }
        guard mark(r) == "," else { return mark(p - 1) == "," ? Array(w[..<(p - 1)]) + [told(p - 1, tail(r))] + w[(r + 1)...] : nil }
        return Array(w[..<p]) + [p == 0 || ends(p - 1) ? upper(r + 1, like: p) : w[r + 1]] + w[(min(n, r + 2))...]
    }
    /// "We met on a Tuesday, no, it was a Wednesday."
    private func itWas(_ c: Int, _ e: Int) -> [Word]? {
        guard ["it", "that"].contains(b[e]) && ["was", "is"].contains(at(e + 1)) || ["it's", "that's"].contains(b[e]) else { return nil }
        var o = b[e].contains("'") ? e + 1 : e + 2; if ["a", "the", "on", "in", "at"].contains(at(o)) { o += 1 }
        guard o < n, mark(o) != nil, Polish.isMonthOrDay(b[o]), Polish.isMonthOrDay(b[c - 1]), b[o] != b[c - 1], !b[since(c)..<c].contains(where: isNot) else { return nil }
        return Array(w[..<(c - 1)]) + [w[o]] + w[(o + 1)...]
    }
    /// "A single to the airport, no, make it a return."
    private func makeIt(_ c: Int, _ e: Int) -> [Word]? {
        guard b[e] == "make", at(e + 1) == "it", ["a", "an"].contains(at(e + 2)), let r = (e + 3..<min(n, e + 6)).first(where: { mark($0) != nil }), ends(r), b[(e + 3)...r].allSatisfy(content) else { return nil }
        let s = since(c), first = (s..<(c - 1)).filter { ["a", "an"].contains(b[$0]) }
        guard first.count == 1, let p = first.first, let q = (p + 1..<c).first(where: { ["to", "for", "with", "at", "in", "on", "from", "by", "of", "please"].contains(b[$0]) }), q > p + 1, q - p < 4, (p + 1..<q).allSatisfy({ content(b[$0]) }), !b[(p + 1)..<q].elementsEqual(b[(e + 3)...r]) else { return nil }
        var new = Array(w[(e + 2)...r]); new[0] = upper(e + 2, like: p); new[new.count - 1] = told(r, "")
        for k in new.indices { new[k].start = w[p].start; new[k].end = w[p].end }
        var out = Array(w[..<p]); out += new; out += w[q..<(c - 1)]; out.append(told(c - 1, tail(r))); out += w[(r + 1)...]
        return out
    }
    /// "John called, I mean Joan called, about the invoice.", "Let's do the demo first, sorry, the budget first, and then the demo", "start without me, no, actually wait for me",
    /// "two microphones and, no, three microphones"
    private func sameEnd(_ c: Int, _ e: Int) -> [Word]? {
        guard let r = (e..<min(n, e + 6)).first(where: { mark($0) != nil }), r > e else { return nil }
        // "two microphones and, no, three microphones"
        if ["and", "or"].contains(b[c - 1]), c > 3, b[r] == b[c - 2], r == e + 1, number(b[e]), number(b[c - 3]), b[e] != b[c - 3] { return Array(w[..<(c - 3)]) + w[e...] }
        guard b[r] == b[c - 1] else { return nil }
        let s = (0..<(c - 1)).last { mark($0) != nil }.map { $0 + 1 } ?? 0
        // A name for a name.
        if c - s == 2, r - e == 1, mark(r) == ",", w[s].text.first?.isUppercase == true, w[e].text.first?.isUppercase == true, Polish.isNameLike(w[e].text), Polish.isNameLike(w[s].text), content(b[r]), Tidy.places.contains(at(r + 1)) || ["about", "to", "and", "because"].contains(at(r + 1)) {
            return Array(w[..<s]) + [w[e], told(r, "")] + w[(r + 1)...]
        }
        // "the demo first" for "the budget first"
        if r - e == 2, c - 3 >= s, Swaps.dets.contains(b[e]), Swaps.dets.contains(b[c - 3]), b[e + 1] != b[c - 2], ["first", "last", "next", "instead"].contains(b[r]) { return Array(w[..<(c - 3)]) + [upper(e, like: c - 3)] + w[(e + 1)...] }
        // Doing something for doing something else.
        guard ends(r), ["me", "it", "him", "her", "us", "them"].contains(b[r]), Lists.isChore(b[e]) || Kinds.isDoing(b[e]), r - e <= 4 else { return nil }
        var p = s; while p < c - 1, ["so", "and", "then", "but", "please", "just"].contains(b[p]) { p += 1 }
        guard c - p <= 5, c - p >= 2, Lists.isChore(b[p]) || Kinds.isDoing(b[p]), b[p] != b[e], !Swaps.dets.contains(b[p]) else { return nil }
        return Array(w[..<p]) + [upper(e, like: p)] + w[(e + 1)...]
    }
    /// "Take the next exit, sorry, the one after next."
    private func oneAfter(_ c: Int, _ e: Int) -> [Word]? {
        guard b[e] == "the", at(e + 1) == "one", ["after", "before"].contains(at(e + 2)), at(e + 3) == "next" || at(e + 3) == "that", mark(e + 3) != nil, c > 2, b[c - 2] == "next" || b[c - 2] == "first" || b[c - 2] == "last", b[c - 3] == "the" else { return nil }
        return Array(w[..<(c - 3)]) + [upper(e, like: c - 3)] + w[(e + 1)...]
    }
    /// "it's probably the brakes, no, not the brakes, the wheel bearing", "swimsuit, no, not the swimsuit, the hiking boots, and"
    private func notThat(_ c: Int, _ e: Int) -> [Word]? {
        guard b[e] == "not", let r = (e + 1..<min(n, e + 6)).first(where: { mark($0) != nil }), mark(r) == ",", r > e, r + 1 < n, let z = (r + 1..<min(n, r + 6)).first(where: { mark($0) != nil }) else { return nil }
        var o = e + 1; if Swaps.dets.contains(b[o]), o < r { o += 1 }
        let k = r - o + 1
        guard c - k >= 0, equal((c - k)..<c, o..<(r + 1)), content(b[r]), b[r + 1] != b[o], Swaps.dets.contains(b[r + 1]) || number(b[r + 1]), !(r + 1...z).contains(where: { Tidy.helpers.contains(b[$0]) || ["is", "are", "was", "were"].contains(b[$0]) }) else { return nil }
        var p = c - k; if p > 0, Swaps.dets.contains(b[p - 1]), mark(p - 1) == nil { p -= 1 }
        return Array(w[..<p]) + [p == 0 || ends(p - 1) ? upper(r + 1, like: p) : w[r + 1]] + w[(r + 2)...]
    }
    /// "We're not cancelling, sorry, we are cancelling."
    private func afterAll(_ c: Int, _ e: Int) -> [Word]? {
        guard let r = (e..<min(n, e + 5)).first(where: { mark($0) != nil }), ends(r), r - e >= 2, b[r] == b[c - 1], content(b[r]), Self.sayers.contains(b[e]) else { return nil }
        let s = since(c)
        guard c - s <= 5, b[s].prefix(while: { $0 != "'" }) == b[e], b[s..<c].contains(where: isNot), !b[e...r].contains(where: isNot), open(s..<(c - 1)), b[(e + 1)...r].allSatisfy({ Self.being.contains($0) || b[s..<c].contains($0) }) else { return nil }
        return Array(w[..<s]) + [upper(e, like: s)] + w[(e + 1)...]
    }
    /// "Give me the short version, no, actually, give me the whole thing."
    private func sameStart(_ c: Int, _ e: Int) -> [Word]? {
        let s = since(c)
        guard c - s >= 4, c - s <= 8, open(s..<(c - 1)), equal(s..<(s + 3), e..<min(n, e + 3)), Lists.isChore(b[s]) || ["give", "send", "show", "tell"].contains(b[s]), let r = (e..<n).first(where: { mark($0) != nil }), ends(r), r - e >= 3, r - e < 9 else { return nil }
        return Array(w[..<s]) + [upper(e, like: s)] + w[(e + 1)...]
    }
    /// "at 4 in the afternoon, I mean at 5, because": still in the afternoon.
    private func partOfDay(_ c: Int, _ e: Int) -> [Word]? {
        let hours = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        func hour(_ s: String) -> Int? { Int(s) ?? hours.firstIndex(of: s).map { $0 + 1 } }
        let k = b[e] == "at" ? e + 1 : e
        guard c > 4, ["morning", "afternoon", "evening"].contains(b[c - 1]), b[c - 2] == "the", b[c - 3] == "in", let old = hour(b[c - 4]), k < n, let new = hour(b[k]), old != new, abs(old - new) <= 2, new <= 12, mark(k) != nil, open((c - 5)..<(c - 1)) else { return nil }
        var x = w[k]; x.text = bared(x.text); x.start = w[c - 4].start; x.end = w[c - 4].end
        return Array(w[..<(c - 4)]) + [x] + w[(c - 3)..<(c - 1)] + [told(c - 1, tail(k))] + w[(k + 1)...]
    }
    /// "scrolling until midnight, no, one, and then"
    private func noonFor(_ c: Int, _ e: Int) -> [Word]? {
        guard c > 1, ["noon", "midnight", "midday"].contains(b[c - 1]), ["until", "till", "at", "by", "before", "after", "from", "around"].contains(b[c - 2]), mark(c - 2) == nil, number(b[e]), mark(e) != nil, b[e...].dropFirst().first != "of" else { return nil }
        return Array(w[..<(c - 1)]) + w[e...]
    }
    /// "Please write it for MySQL, no, Postgres and explain why."
    private func nameFor(_ c: Int, _ e: Int) -> [Word]? {
        func name(_ k: Int) -> Bool { Polish.isNameLike(w[k].text) && !Polish.isFunctionWord(b[k]) }
        guard name(e), name(c - 1), b[e] != b[c - 1], mark(e) == nil, ["and", "so", "because", "then"].contains(at(e + 1)), at(e + 2) != b[c - 1], !name(min(n - 1, e + 2)), c > 2, ["for", "in", "to", "with", "on", "from", "at", "call", "ask", "use", "email", "tell", "invite"].contains(b[c - 2]), mark(c - 2) == nil else { return nil }
        var x = w[e]; x.start = w[c - 1].start
        return Array(w[..<(c - 1)]) + [x] + w[(e + 1)...]
    }
}

extension Swaps {
    /// "Let's do 6 people for the reservation. Wait, no, 7 people, I forgot about Amir.": the correction is made as if it stood alone, and the reason for it follows.
    static func withReason(_ words: [Word]) -> [Word] {
        guard words.count > 7, words.contains(where: { opening.contains(bare($0.text)) }) else { return words }
        var w = words, i = 2, t = Text(w)
        while i < w.count - 4 {
            if let x = reasoned(t, i) ?? otherTime(t, i) { w = x; t = Text(w) }
            i += 1
        }
        return w
    }
    private static let opening = set("no wait sorry actually scratch strike oh")
    /// "Remind me to pay the bill tomorrow. Scratch that, remind me tonight.": the errand stays, and only the time is new.
    private static func otherTime(_ t: Text, _ i: Int) -> [Word]? {
        guard opening.contains(t.b[i]), t.ends(i - 1), t.w[i - 1].text.last == "." else { return nil }
        var e = i; while e < t.n - 2, e < i + 4, opening.contains(t.b[e]) || t.b[e] == "that" || sounds.contains(t.b[e]) { e += 1 }
        let s = t.since(i - 1)
        // "Remind me to call the vet tomorrow. Scratch that, call me tonight."
        if e > i, t.b[i..<e].contains("scratch"), t.has(["remind", "me", "to"], s), t.at(e + 1) == "me", t.at(s + 3) == t.b[e], t.at(s + 4) != "me" { return Array(t.w[..<s]) + [t.raised(e)] + t.w[(e + 1)...] }
        guard e > i, i - s > 4, ["remind", "call", "wake", "text", "ping", "email", "tell"].contains(t.b[s]), ["me", "him", "her", "us", "them"].contains(t.b[s + 1]), t.has([t.b[s], t.b[s + 1]], e), t.open(s..<(i - 1)), let r = (e..<t.n).first(where: { t.mark($0) != nil }), r > e + 1 else { return nil }
        let days = set("tomorrow tonight today later monday tuesday wednesday thursday friday saturday sunday")
        // How many words at the end up to `z` say when.
        func when(_ z: Int, from a: Int) -> Int? {
            if days.contains(t.b[z]) { return z > a && t.b[z - 1] == "on" ? 2 : 1 }
            if t.number(t.b[z]), z > a, t.b[z - 1] == "at" { return 2 }
            if ["morning", "evening", "afternoon", "night"].contains(t.b[z]), z > a, t.b[z - 1] == "tomorrow" || Polish.isMonthOrDay(t.b[z - 1]) { return 2 }
            if ["morning", "evening", "afternoon"].contains(t.b[z]), z > a + 1, t.b[z - 1] == "the", t.b[z - 2] == "in" { return 3 }
            return nil
        }
        guard let new = when(r, from: e + 1), new == r - e - 1, let old = when(i - 1, from: s + 2), old < i - s - 2 else { return nil }
        // "tomorrow" and then "at 6" is tomorrow at 6; "at 5" and then only "on Tuesday" may still be at 5.
        let hour = t.b[i - old] == "at", newHour = t.b[e + 2] == "at"
        if hour, !newHour, new < 2 || t.b[e + 2] == "on" { return nil }
        var out = Array(t.w[..<(!hour && newHour ? i : i - old)])
        if !hour, newHour { out[i - 1] = t.plain(out[i - 1]) }
        out += t.w[(e + 2)...]
        return out
    }
    private static func reasoned(_ t: Text, _ i: Int) -> [Word]? {
        guard opening.contains(t.b[i]), t.w[i - 1].text.last == ".", t.ends(i - 1) else { return nil }
        var e = i, cue: [String] = []
        while e < t.n - 3 {
            if sounds.contains(t.b[e]) || t.b[e] == "oh" { e += 1; continue }
            guard let c = cues.filter({ t.has($0, e) && t.open(e..<(e + $0.count - 1)) }).max(by: { $0.count < $1.count }) else { break }
            cue += c; e += c.count
        }
        // "Sorry, the red one is mine, I forgot." has no slip in it, and "No, two people, I said." says no to someone.
        guard !cue.isEmpty, cue != ["sorry"], cue != ["wait"], e < t.n - 3, let r = (e..<min(t.n - 2, e + 6)).first(where: { t.mark($0) != nil }), t.w[r].text.last == ",", r > e,
              dets.contains(t.b[e]) || t.number(t.b[e]), !(e...r).contains(where: { Tidy.helpers.contains(t.b[$0]) || ["is", "are", "was", "were"].contains(t.b[$0]) }) else { return nil }
        let a = r + 1, z = (a..<t.n).first { t.ends($0) } ?? t.n - 1
        guard z - a >= 1, z - a < 12, ["it's", "it", "i", "i'm", "i've", "we", "we're", "we've", "he", "he's", "she", "she's", "they", "they're", "there's", "there", "that's", "because", "since", "my", "our", "the", "his", "her"].contains(t.b[a]), !["said", "think", "guess", "mean", "meant", "believe"].contains(t.at(a + 1)),
              (a...z).contains(where: { let b = t.b[$0]; return b.contains("'") || ["is", "are", "was", "were", "has", "have", "had", "will", "can", "need", "needs", "want", "wants"].contains(b) || Tidy.pasts.contains(b) || Kinds.isDoing(b) || b.hasSuffix("ed") }) else { return nil }
        let s = t.since(i - 1)
        guard i - s >= 3, i - s < 16 else { return nil }
        var alone = Array(t.w[s...r]); alone[alone.count - 1].text = t.bared(alone[alone.count - 1].text) + "."
        let old = Text(alone).b[..<(i - s)], done = Stays.guarded(Stays.marked(run(Aloud.run(alone)))) { Repair.run(Tidy.carried($0)) }, new = Text(done)
        // One sentence came out of the two, it begins like the first, and it has the new words in it.
        guard new.n >= 3, abs(new.n - old.count) <= 3, new.b[0] == old.first, !(0..<(new.n - 1)).contains(where: { new.ends($0) }), new.b.contains(t.b[r]) || t.b[r].hasPrefix("one"), !new.b.elementsEqual(old), !new.b.contains(where: { ["scratch", "actually", "wait", "sorry"].contains($0) }) else { return nil }
        var out = Array(t.w[..<s]); out += done
        out[out.count - 1].text = t.bared(out[out.count - 1].text) + ","
        return out + t.w[a...]
    }
}
