import Foundation

/// Words said twice by accident: "I, I think", "the the app", "I want to, I want to build", "th- the". Repeats that mean something stay:
/// "very very good", "no, no, no", "again and again and again", "555 555 1234", "I know, I know". Only for English.
enum Repeats {
    typealias Word = LiveTranscript.Word

    /// Said twice on purpose, or good English: "had had", "that that", "long, long time", "much much better", "knock knock".
    private static let meant: Set<String> = [
        "had", "that", "is", "was", "will", "do", "can", "bye", "no", "yes", "yeah", "nope", "yep", "yup", "her", "him", "his", "in", "on", "up", "out", "go",
        "there", "here", "very", "much", "so", "too", "really", "ha", "haha", "oh", "ok", "okay", "blah", "yada", "wait", "stop", "bang", "boom", "hey", "hello", "hi",
        "please", "thanks", "sorry", "never", "ever", "more", "work", "knock", "tick", "cheers", "right", "well", "good", "nice", "come", "look", "listen",
        "way", "super", "many", "big", "little", "tiny", "huge", "long", "old", "far", "great", "bad", "same", "extra", "real", "deep", "easy",
    ]
    /// Words that leave a sentence hanging. Said again after a pause, the first one was a false start.
    private static let hanging: Set<String> = [
        "the", "a", "an", "my", "our", "your", "their", "and", "but", "or", "because", "if", "we", "they", "he", "she", "i",
        "i'm", "i've", "i'll", "i'd", "we're", "we've", "we'll", "we'd", "they're", "they've", "they'll", "he's", "she's", "it's", "that's", "there's", "you're", "you've", "you'll",
        "what's", "let's", "gonna", "wanna", "whether",
    ]
    /// These too, but they can also end a sentence ("I saw you, you looked great"): only right at the start of one, or at the end of a longer repeat.
    private static let hangingAtStart: Set<String> = [
        "it", "you", "this", "that", "so", "to", "of", "for", "with", "at", "from", "by", "in", "on", "as", "when", "what", "how", "why", "where", "who", "which", "then", "than", "into", "about",
        "is", "are", "was", "were", "am", "be", "do", "does", "did", "don't", "doesn't", "didn't", "can", "can't", "could", "would", "should", "will", "won't", "have", "has", "had", "not", "just", "like", "also", "even", "maybe",
    ]
    /// "Better than she, she said", "such as they are, they are fine": the first one ends its part of the sentence. So does "So do I, I think".
    private static let endsThere: Set<String> = ["than", "as", "what", "whatever", "who", "whoever", "wherever", "however"]
    /// "That's all I have, I have to go now", "Everything he does, he does for money"
    static let whole: Set<String> = ["all", "everything", "anything", "nothing", "something", "one", "ones", "thing", "things", "whatever", "wherever", "everywhere", "everyone", "once"]
    private static let chants: Set<String> = ["thank", "thanks", "please", "hey", "wait", "no", "yes", "yeah", "okay", "ok", "come", "let's", "go", "oh", "bye", "good", "blah", "hello"]

    private static func bare(_ s: String) -> String { Polish.bare(s).replacingOccurrences(of: "’", with: "'") }
    private static func isNumber(_ w: String) -> Bool { w.contains(where: \.isNumber) || Polish.isNumber(w) }

    private static let owners: Set<String> = ["i", "he", "she", "we", "they", "it", "you"]
    private static let begun: Set<String> = ["am", "is", "are", "was", "were", "have", "has", "had", "do", "does", "did", "can", "could", "will", "would", "should", "might", "not", "going", "gonna", "to", "just", "really", "also", "still", "don't", "didn't", "can't", "won't", "isn't", "wasn't", "no", "never", "been"]
    /// What comes in place of the word at `i` needs its capital: not "and I'll, we'll", where the "I" has one anywhere.
    private static func raises(_ w: [Word], _ i: Int) -> Bool {
        guard w[i].text.first?.isUppercase == true else { return false }
        let b = bare(w[i].text); return i == 0 || !(b == "i" || b.hasPrefix("i'")) || ".?!…\n".contains(w[i - 1].text.last ?? " ")
    }
    /// A sentence begun again without a pause: "She told me she was she had been …", "a red a blue jacket", "We've had three, we've had four complaints".
    private static func anew(_ words: [Word]) -> [Word] {
        guard words.count >= 5 else { return words }
        var cut = 0, sure = false
        var w = words, b = w.map { bare($0.text).replacingOccurrences(of: "’", with: "'") }, i = 0, held = Held.marks(w)
        func mark(_ k: Int) -> Character? { k >= 0 && k < w.count ? w[k].text.last.flatMap { ",.?!;:…—–-".contains($0) ? $0 : nil } : "." }
        func at(_ k: Int) -> String { k >= 0 && k < b.count ? b[k] : "" }
        func who(_ s: String) -> String { String(s.prefix { $0 != "'" }) }
        func plain(_ r: Range<Int>) -> Bool { r.lowerBound >= 0 && r.upperBound <= w.count && !r.contains { mark($0) != nil } }
        /// How many words from `i` on were taken back by what follows.
        func gone(_ i: Int) -> Int? {
            let first = i == 0 || ".?!…".contains(mark(i - 1) ?? " "), free = first || mark(i - 1) == "," || ["and", "but", "that", "me", "him", "her", "them", "because", "think", "thought", "um", "uh"].contains(at(i - 1))
            // "she was she had been", "I'm not I'm no longer", "I'm going to I'll probably"
            if free, owners.contains(who(b[i])) {
                for n in 2...4 where i + n + 1 < w.count && who(b[i + n]) == who(b[i]) && (b[i + n].contains("'") || begun.contains(at(i + n + 1))) && plain(i..<(i + n)) {
                    let old = b[(i + 1)..<(i + n)], rest = b[(i + n)...]
                    guard old.allSatisfy(begun.contains), b[i].contains("'") || !["can", "will", "do", "did"].contains(old.last!), !rest.starts(with: b[i..<(i + n)]), mark(i + n) == nil else { return nil }
                    // "I know what it is it was": not a new start.
                    let s = (0..<i).last { ".?!…".contains(mark($0) ?? " ") }.map { $0 + 1 } ?? 0
                    if b[s..<i].contains(where: { ["what", "who", "how", "all", "where", "if", "when", "whether", "as", "than", "whatever", "wherever", "why", "until", "since", "unless", "once", "like", "yes", "no", "said"].contains($0) }) { return nil }
                    return n
                }
            }
            if free, b[i] == "please", at(i + 2) == "please", ["don't", "do"].contains(at(i + 1)), ["do", "don't"].contains(at(i + 3)), plain(i..<(i + 2)) { return 2 }
            // "The meeting's been, it's been moved": the same words with "it" for the thing.
            if mark(i) == ",", i > 1, at(i - 1).hasSuffix("'s"), ["it's", "he's", "she's"].contains(at(i + 1)), at(i + 2) == b[i], ["been", "not", "going", "just"].contains(b[i]), mark(i + 1) == nil, mark(i + 2) == nil { w[i].text = String(w[i].text.dropLast()); cut = 1; return 2 }
            // "If it rains we'll, if the weather's bad we'll just do it indoors."
            if mark(i - 1) == nil || first || mark(i - 1) == ",", ["if", "when", "because", "so", "but", "and"].contains(b[i]), let c = (i..<min(w.count - 2, i + 9)).first(where: { mark($0) != nil }), c > i + 1, mark(c) == ",", b[c].hasSuffix("'ll") || b[c].hasSuffix("'ve") || b[c].hasSuffix("'re") || b[c] == "i'm", b[c + 1] == b[i] { return c + 1 - i }
            // "Let's start with, actually, can we start with the budget?", "I was hoping we could, could we maybe talk tomorrow?": broken off, and begun anew.
            if first, let c = (i + 1..<max(i + 1, min(w.count - 4, i + 9))).first(where: { mark($0) != nil }), mark(c) == "," {
                var k = c + 1, cue = false
                while k < c + 4, ["actually", "sorry", "no", "wait", "um", "uh"].contains(at(k)) { cue = cue || !["um", "uh"].contains(at(k)); k += 1 }
                let fresh = Tidy.subjects.contains(who(at(k))) || at(k) == "let's" || Tidy.helpers.contains(at(k)) && Tidy.subjects.contains(at(k + 1)) && !(at(k) == "do" && ["it", "that", "this"].contains(at(k + 1)))
                if cue, fresh, ["the", "a", "an", "my", "your", "our", "of", "with", "from", "at", "for"].contains(b[c]), !["what", "who", "where", "which", "how", "that"].contains(where: b[i..<c].contains), (k...min(w.count - 1, k + 2)).allSatisfy({ $0 == min(w.count - 1, k + 2) || mark($0) == nil }) { return k - i }
                if ["can", "could", "should", "shall", "would", "will"].contains(b[c]), c - 1 > i, at(c + 1) == b[c], owners.contains(at(c - 1)), at(c + 2) == at(c - 1), let q = (c + 2..<w.count).first(where: { ".?!…".contains(mark($0) ?? " ") }), mark(q) == "?", q - c > 4 { sure = true; return c + 1 - i }
            }
            // "Well, I, I, I'm not sure."
            if owners.contains(b[i]), mark(i) == ",", at(i + 1) == b[i], mark(i + 1) == ",", at(i + 2).hasPrefix(b[i] + "'") { return 2 }
            // "I, I'm not totally convinced."
            if owners.contains(b[i]), mark(i) == ",", at(i + 1).hasPrefix(b[i] + "'"), at(i + 1) != "it's" || first || at(i - 1) == b[i] { return 1 }
            // "wondering if you, whether you'd be free"
            if b[i] == "if", owners.contains(at(i + 1)), mark(i + 1) == ",", at(i + 2) == "whether", who(at(i + 3)) == at(i + 1) { return 2 }
            // "a red a blue jacket", "the 40, the 45 bus", "a forty minute, a fifty minute drive"
            if ["a", "an", "the"].contains(b[i]), i + 4 < w.count, mark(i) == nil {
                let same = ["a", "an"].contains(at(i + 2)) && b[i] != "the" || at(i + 2) == b[i]
                if same, mark(i + 1) == nil, mark(i + 2) == nil, mark(i + 3) == nil, Kinds.colours.contains(at(i + 1)), Kinds.colours.contains(at(i + 3)), at(i + 1) != at(i + 3), !Polish.isFunctionWord(at(i + 4)) { return 2 }
                if same, b[i] == "the", mark(i + 1) == ",", Polish.isNumber(at(i + 1)), Polish.isNumber(at(i + 3)), at(i + 1) != at(i + 3), mark(i + 2) == nil, mark(i + 3) == nil, !Polish.isFunctionWord(at(i + 4)), !Polish.isPlan(at(i + 4)), i > 0, mark(i - 1) == nil { return 2 }
                if b[i] != "the", ["a", "an"].contains(at(i + 3)), i + 6 < w.count, mark(i + 1) == nil, mark(i + 2) == nil || mark(i + 2) == ",", Polish.isNumber(at(i + 1)), Polish.isNumber(at(i + 4)), at(i + 1) != at(i + 4), at(i + 2) == at(i + 5), !["hundred", "thousand", "million"].contains(at(i + 1)), !Polish.isFunctionWord(at(i + 2)), !Polish.isFunctionWord(at(i + 6)), mark(i + 4) == nil, mark(i + 5) == nil { return 3 }
            }
            // "We could meet at the park the beach on Sunday."
            if b[i] == "the", i > 2, ["at", "to"].contains(b[i - 1]), at(i + 2) == "the", plain((i - 1)..<(i + 3)), at(i + 1) != at(i + 3), !Polish.isPlan(at(i + 1)), !Polish.isPlan(at(i + 3)), Kinds.isThing(at(i + 1)), Kinds.isThing(at(i + 3)), mark(i + 3) == nil ? ["on", "at", "by", "before", "after"].contains(at(i + 4)) && Polish.isPlan(at(i + 5)) : false, b[..<i].contains(where: { ["meet", "go", "going", "eat", "be", "see"].contains($0) }) { return 2 }
            // "about ten, about twelve kids"
            if ["about", "around", "almost", "nearly", "roughly", "maybe"].contains(b[i]), mark(i) == nil, mark(i + 1) == ",", at(i + 2) == b[i], mark(i + 2) == nil, Polish.isNumber(at(i + 1)), Polish.isNumber(at(i + 3)), at(i + 1) != at(i + 3), mark(i + 3) == nil, !Polish.isFunctionWord(at(i + 4)), !Polish.isPlan(at(i + 4)), at(i + 4) != "" { return 2 }
            // "on, what was it, on Saturday"
            if i > 0, Tidy.places.contains(b[i]), mark(i) == ",", ["what was it", "what is it", "what's it called", "what was that", "what's that"].contains(where: { let p = $0.split(separator: " ").map(String.init), z = i + 1 + p.count; return z < b.count && b[(i + 1)..<z].elementsEqual(p) && mark(z - 1) == "," && b[z] == b[i] && mark(z) == nil }) { return b[(i + 1)...].firstIndex(of: b[i])! - i }
            // "It's cheaper and it's, it matches the sofa", "I'll, we'll keep an eye on it", "he'll, he's home all day": such a word never ends anything.
            if mark(i) == ",", i + 2 < w.count, mark(i + 1) == nil, let c = b[i].firstIndex(where: { "'’".contains($0) }), ["i", "you", "he", "she", "we", "they", "it"].contains(String(b[i][..<c])), i == 0 || mark(i - 1) != nil || ["and", "but", "so", "because", "that", "if", "when"].contains(b[i - 1]) {
                let who_ = String(b[i][..<c]), end = String(b[i][c...].dropFirst()), x = at(i + 1), y = String(x.prefix { !"'’".contains($0) }), z = String(x.drop { !"'’".contains($0) }.dropFirst())
                if y == who_, !["think", "guess", "mean", "know", "suppose", "believe", "hope", "say"].contains(at(i + 2)) || z == end { return x == b[i] ? nil : 1 }
                if end == "ll", z == "ll" { return 1 }
            }
            // "We've had three, we've had four complaints"
            if first, owners.contains(who(b[i])) { for n in 2...4 where i + 2 * n + 1 < w.count && mark(i + n) == "," && plain(i..<(i + n)) && Polish.isNumber(b[i + n]) && Polish.isNumber(at(i + 2 * n + 1)) && b[i + n] != at(i + 2 * n + 1) && b[i..<(i + n)] == b[(i + n + 1)..<(i + 2 * n + 1)] && plain((i + n + 1)..<(i + 2 * n + 2)) && !Polish.isFunctionWord(at(i + 2 * n + 2)) && !["hundred", "thousand"].contains(at(i + 2 * n + 2)) { return n + 1 } }
            return nil
        }
        while i + 3 < w.count {
            guard let n = gone(i), sure || !held[i..<(i + n)].contains(true) || b[i].hasSuffix("'m") && n == 2 && at(i + 1) == "not" else { cut = 0; i += 1; continue }
            if cut == 0, Self.raises(w, i) { w[i + n].text = Polish.capitalised(w[i + n].text) }
            w.removeSubrange((i + cut)..<(i + cut + n)); b.removeSubrange((i + cut)..<(i + cut + n)); cut = 0; sure = false; held = Held.marks(w)
        }
        return w
    }

    static func run(_ words: [Word]) -> [Word] {
        guard words.count >= 2 else { return words }
        var w = startsOver(cutOff(halfWords(anew(Slips.stutters(words))))), b = w.map { bare($0.text) }, held = Held.marks(w), i = 0
        // From left to right; after something was taken out the same place is looked at again ("I, I, I think").
        while i < w.count {
            var n = min(8, (w.count - i) / 2), found = false
            while n > 0 {
                if b[i] == b[i + n], b[i..<(i + n)] == b[(i + n)..<(i + 2 * n)], !held[i..<(i + 2 * n)].contains(true), slip(w, b, i, n) {
                    let first = w[i], capital = first.text.first?.isUppercase == true && (n > 1 || w[i + 1].text.first?.isLowercase == true)
                    w.removeSubrange(i..<(i + n)); b.removeSubrange(i..<(i + n)); held.removeSubrange(i..<(i + n))
                    if capital { w[i].text = Polish.capitalised(w[i].text) }
                    // A pause between the two can have given the second one a capital that does not belong there.
                    else if first.text.first?.isLowercase == true, w[i].text.first?.isUppercase == true, EnglishWords.containsExactLowercase(b[i]) { w[i].text = w[i].text.prefix(1).lowercased() + w[i].text.dropFirst() }
                    w[i].start = first.start
                    if n == 1 { w[i].confidence = max(w[i].confidence, first.confidence) }
                    found = true; break
                }
                n -= 1
            }
            if !found { i += 1 } else { i = max(0, i - 1) }
        }
        return w
    }

    /// "The person I called called me back", "She gave her her keys"
    static func twice(_ b: [String], _ i: Int) -> Bool {
        guard i > 1 || i > 0 && b[i] == "her", i + 2 < b.count else { return false }
        if b[i] == "her" { return ["gave", "give", "gives", "giving", "show", "showed", "send", "sent", "hand", "handed", "bring", "brought", "lend", "lent", "tell", "told", "wish", "wished"].contains(b[i - 1]) && !Polish.isFunctionWord(b[i + 2]) }
        return ["i", "you", "he", "she", "we", "they"].contains(b[i - 1]) && !Polish.isFunctionWord(b[i - 2]) && !Polish.isPlan(b[i - 2]) && (b[i].hasSuffix("ed") || Tidy.pasts.contains(b[i])) && Polish.isFunctionWord(b[i + 2])
    }
    /// "one on one", "face to face", "back to back"
    static func isPair(_ a: String, _ to: String) -> Bool { ["on", "to", "by"].contains(to) && ["one", "face", "back", "side", "day", "end", "door", "head", "step", "hand", "peer", "coast", "eye", "person", "word", "line", "house"].contains(a) }
    private static let codes: Set<String> = Set("code codes password passcode pin pins serial plate license combination key token login username extension reference tracking booking confirmation account iban flight gate locker".split(separator: " ").map(String.init))
    private static let alphabet: Set<String> = Set("alpha alfa bravo charlie delta echo foxtrot golf hotel juliet juliett kilo lima mike november oscar papa quebec romeo sierra tango uniform victor whiskey xray x-ray yankee zulu dash dot slash underscore star hash pound".split(separator: " ").map(String.init))
    /// "zero zero four two", "alpha alpha seven", "the password is tiger tiger", "A A four": spelled out, so every word counts.
    static func isSpelled(_ b: [String], _ i: Int, pause: Bool) -> Bool {
        guard i + 1 < b.count, b[i] == b[i + 1] else { return false }
        guard !b[i].contains("'") else { return false }
        let w = b[i], near = b[max(0, i - 1)..<i] + b[min(b.count, i + 2)..<min(b.count, i + 3)]
        func digit(_ s: String) -> Bool { isNumber(s) || s == "oh" || s == "o" || s == "double" || s == "triple" }
        // "one margherita, one one pepperoni"
        if w == "one", !pause, i + 2 < b.count, !near.contains(where: digit), !Polish.isFunctionWord(b[i + 2]), (max(0, i - 6)..<max(0, i - 1)).contains(where: { isNumber(b[$0]) && !isNumber(b[$0 + 1]) }), !b[..<i].contains(where: codes.contains) { return false }
        if digit(w) { return !pause || near.contains(where: digit) }
        if ["i", "a"].contains(w) ? near.contains(where: { digit($0) || $0.count == 1 && !["a", "i"].contains($0) }) : w.count == 1 { return true }
        if near.contains(where: { alphabet.contains($0) || digit($0) }), alphabet.contains(w) || !Polish.isFunctionWord(w) && !pause && b[min(b.count, i + 2)..<min(b.count, i + 3)].contains(where: digit) { return true }
        return !Polish.isFunctionWord(w) && !codes.contains(w) && b[max(0, i - 5)..<i].contains(where: codes.contains) && b[max(0, i - 3)..<i].contains(where: { ["is", "was", "are", "code", "password", "pin", "to", "called", "it's"].contains($0) })
    }
    /// "I have a script that that reads a file": the thing in front does it.
    static func reads(_ b: [String], _ i: Int) -> Bool {
        guard i > 2, i + 2 < b.count, b[i] == "that", b[i + 1] == "that", b[i + 2].hasSuffix("s"), !Polish.isFunctionWord(b[i + 2]), Kinds.isDoing(String(b[i + 2].dropLast())), !Polish.isFunctionWord(b[i - 1]) else { return false }
        return b[(i - 3)..<(i - 1)].contains { ["a", "an", "one"].contains($0) } && !["idea", "fact", "point", "hope", "belief", "chance", "reason", "way", "claim", "proof", "news", "sense", "sign", "evidence", "risk", "think", "thought", "said", "say", "know", "rumour", "rumor", "bit", "lot", "feeling", "guess", "assumption", "theory", "worry", "concern"].contains(b[i - 1])
    }
    /// Are the `n` words from `i`, which are said again right after, a slip of the tongue?
    private static func slip(_ w: [Word], _ b: [String], _ i: Int, _ n: Int) -> Bool {
        let one = b[i..<(i + n)]
        // "The total was fifty, fifty five dollars": begun, and then said in full.
        if n == 1, b[i].hasSuffix("ty"), isNumber(b[i]), w[i].text.last == ",", i > 0, ["was", "were", "exactly"].contains(b[i - 1]), w[i - 1].text.last?.isLetter == true, i + 2 < b.count, ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"].contains(b[i + 2]), w[i + 1].text.last?.isLetter == true, w[i + 2].text.last != ",", !["page", "room", "number"].contains(b[i - 1]), i + 3 == b.count || !isNumber(b[i + 3]) && !["and", "or", "to"].contains(b[i + 3]) { return true }
        // "one point one point one", "dot zero dot zero": every word counts.
        guard !one.contains(""), !one.allSatisfy({ isNumber($0) || ["point", "dot", "oh"].contains($0) }) || one.allSatisfy({ ["point", "dot", "oh"].contains($0) }) && n == 1 else { return false }
        // Nothing but the last word may be followed by a mark: "yes, sir yes, sir" is no slip.
        guard !w[i..<(i + n - 1)].contains(where: { ",.?!;:…".contains($0.text.last ?? " ") }) else { return false }
        guard n == 1 || !w[(i + n)..<(i + 2 * n - 1)].contains(where: { ",.?!;:…".contains($0.text.last ?? " ") }) else { return false }
        let mark = w[i + n - 1].text.last.flatMap { ",.?!;:…—–-".contains($0) ? $0 : nil }
        let starts = i == 0 || ",.?!;:…—–".contains(w[i - 1].text.last ?? " ")
        let last = b[i + n - 1], before = i > 0 ? b[i - 1] : ""

        // "explaining that that the delivery", "a bit, a bit overwhelmed", "let's not let's not overthink it"
        if n == 1, last == "that", mark == nil, i + 2 < b.count, ["the", "a", "an", "my", "our", "your", "his", "their", "we", "they", "he", "she", "i"].contains(b[i + 2]), !["is", "was", "it's", "like", "do", "did", "say", "said"].contains(before) { return true }
        if n == 2, b[i] == "a" && ["bit", "little"].contains(last) || b[i] == "let's" && last == "not", mark == nil || mark == ",", i + 4 < w.count, w[i + 3].text.last?.isLetter == true, !["and", "or", "at", "by"].contains(b[i + 4]) { return true }
        // "I'm not saying no, I just, I just need to understand it"
        if n == 2, b[i] == "i", ["just", "really", "only"].contains(last), mark == ",", i + 4 < w.count, w[i + 3].text.last?.isLetter == true { return true }
        if n == 1 {
            // "Section three, I I don't understand the chart"
            if last == "i", mark == nil, i + 2 < b.count, b[i + 2].hasSuffix("n't") || b[i + 2].hasSuffix("n’t") || Tidy.helpers.contains(b[i + 2]) || ["think", "know", "want", "need", "just", "really", "like", "love", "guess"].contains(b[i + 2]) { return true }
            if isSpelled(b, i, pause: mark != nil), !(last == "a" && i + 2 < b.count && ["hundred", "thousand", "million", "billion", "dozen"].contains(b[i + 2])) { return false }
            switch mark {
            case nil:
                if ["in", "on", "is", "was"].contains(last), starts, i + 2 < w.count { return true }
                if last == "is", i + 2 < b.count, b[i + 2] == "that" || b[i + 2] == "not" && !b[max(0, i - 4)..<i].contains(where: { endsThere.contains($0) || whole.contains($0) }) { return true }
                // "The thing is is we can't make Friday"
                if last == "is", ["thing", "point", "problem", "issue", "question", "truth", "idea", "trouble"].contains(before), i > 1, b[i - 2] != "what", i + 2 < b.count { return true }
                if last == "that", reads(b, i) { return true }
                if last == "that", ["thing", "one", "part"].contains(before) || !Polish.isFunctionWord(before) && Kinds.isThing(before) && !Kinds.isDoing(before), i + 2 < b.count, b[i + 2].hasSuffix("s"), !Polish.isFunctionWord(b[i + 2]), Kinds.isDoing(String(b[i + 2].dropLast())), b[i + 2] != "is" { return true }
                // "So so the plan is to leave"
                if last == "so", starts, i + 2 < b.count, dets.contains(b[i + 2]) || Polish.isMonthOrDay(b[i + 2]) || ["i", "we", "you", "it", "it's", "they", "don't", "please", "that", "if"].contains(b[i + 2]) { return true }
                if last == "much", w[i + 1].text.last?.isLetter == false { return true }      // "Not much much."
                // "a whole folder on on Sunday", "the update in in March"
                if ["in", "on", "at", "to"].contains(last), i + 2 < b.count, Polish.isPlan(b[i + 2]) || last == "to" && !Polish.isFunctionWord(b[i + 2]), !Polish.isFunctionWord(before), Kinds.isThing(before) { return true }
                if meant.contains(last) { return false }
                // "What he does does not matter"
                if last == "a", i + 2 < b.count, ["hundred", "thousand", "million", "billion", "dozen"].contains(b[i + 2]) { return true }
                if ["does", "did", "do", "has", "have"].contains(last), i + 2 < b.count, b[i + 2] == "not", i > 1, ["what", "whatever", "who", "whoever", "all", "everything"].contains(b[i - 2]) { return false }
                // "I told you you could", "when I got to it it was gone": one ends its part, the other starts the next.
                if ["you", "it"].contains(last), ["tell", "told", "to", "into", "with", "of", "about", "see", "saw", "got", "get", "gave", "give", "show", "showed", "know", "knew", "hope", "do", "did", "than", "as"].contains(before) { return false }
                if twice(b, i), i < 2 || !".?!".contains(w[i - 2].text.last ?? " ") { return false }
                // Names stay ("Bora Bora"), and so does a word said three times ("work work work").
                if hanging.contains(last) || hangingAtStart.contains(last) { return true }
                if w[i].text.first?.isUppercase == true, w[i + 1].text.first?.isUppercase == true { return false }
                return !(i + 2 < b.count && b[i + 2] == last) && !(i > 0 && before == last)
            case ",", "…", "—", "–", "-":
                // "at version, uh, version four"
                if mark == ",", !Polish.isFunctionWord(last), !Polish.isPlan(last), i + 2 < b.count, isNumber(b[i + 2]), w[i + 1].text.last?.isLetter == true, w[i].text.first?.isLowercase == true, Tidy.places.contains(before) || dets.contains(before) { return true }
                // "That doesn't make, make sense", "I need, need more time"
                if mark == ",", i + 2 < b.count, w[i + 1].text.last?.isLetter == true, !Polish.isFunctionWord(last), Kinds.isDoing(last), !Tidy.helpers.contains(b[i + 2]), ["don't", "doesn't", "didn't", "can't", "couldn't", "won't", "wouldn't", "shouldn't", "to", "can", "could", "will", "would", "should"].contains(before) || ["i", "we", "you", "they"].contains(before) && ["need", "want", "think", "feel", "guess"].contains(last), !["him", "her", "it", "them"].contains(b[i + 2]) { return true }
                if endsThere.contains(before) || last == "i" && ["do", "did", "am", "was", "have", "had", "can", "could", "will", "would", "should", "said", "says", "nor"].contains(before) { return false }
                // "He did, didn't he, he has always been like that"
                if ["he", "she", "we", "they", "it", "you", "i"].contains(last), before.hasSuffix("n't") { return false }
                // "Neither did they, they were asleep", "She can't swim, can she, she grew up …", but "Where did they, they go?"
                if ["he", "she", "we", "they", "it", "you"].contains(last), ["do", "did", "does", "am", "is", "are", "was", "were", "have", "has", "had", "can", "could", "will", "would", "should"].contains(before), i > 1,
                   !["what", "where", "when", "why", "how", "who", "which", "and", "but", "or"].contains(b[i - 2]), !".?!".contains(w[i - 2].text.last ?? " ") { return false }
                if hanging.contains(last) { return true }
                if last == "is", i + 2 < b.count, b[i + 2] == "that" { return true }            // "the thing is, is that"
                return starts && hangingAtStart.contains(last) && !["so", "do", "not", "like", "that"].contains(last)
            case ".": return ["the", "a", "an", "my", "our", "your", "and", "because"].contains(last)
            default: return false
            }
        }
        // "again and again and again", "step by step by step", "day by day"
        if before == last || one.first == last { return false }
        if n == 2, isPair(b[i], last) { return false }                      // "a one on one on Monday"
        let joins: Set<String> = ["and", "by", "or", "after"]
        if joins.contains(last) || last == "to" && before == "from" || last == "on" && one.contains("so") { return false }
        if mark == ",", endsThere.contains(before) || endsThere.contains(b[i]) && !hanging.contains(last) { return false }
        if mark == ",", n < 4, whole.contains(before), ["i", "you", "he", "she", "we", "they", "it"].contains(b[i]), last != b[i] { return false }
        if n == 2, chants.contains(b[i]), !hanging.contains(last) { return false }
        let openEnd = hanging.contains(last) || hangingAtStart.contains(last)
        if joins.contains(b[i]), !openEnd { return false }                 // "a little worse and a little worse and a little worse"
        // Said again and then nothing more: that is stress ("I love you I love you"), not a new start.
        let goesOn = i + 2 * n < w.count && !",.?!;:…".contains(w[i + 2 * n - 1].text.last ?? " ")
        switch mark {
        case nil:
            // "I like the red dress the red dress fits": one sentence ends with it, and the next one begins with it.
            if n > 2, dets.contains(b[i]), i > 1, ["i", "we", "they", "you"].contains(b[i - 2]), ["like", "liked", "love", "loved", "hate", "want", "bought", "got", "have", "took", "sent", "read", "tried"].contains(before), Tidy.doesSomething(b[(i + 2 * n)...]) || i + 2 * n < b.count && b[i + 2 * n].hasSuffix("s") && Kinds.isDoing(String(b[i + 2 * n].dropLast())) { return false }
            return goesOn || openEnd || (n >= 3 && !starts)
        case ",", "…", "—", "–", "-":
            // "We tried the new version, the new version crashed twice"
            if !starts, !openEnd, hanging.contains(b[i]), !["if", "whether", "because"].contains(b[i]), Tidy.doesSomething(b[(i + 2 * n)...]) { return false }
            // "an assistant that reviews, that reviews cover letters"
            if n == 2, !starts, ["that", "which", "who"].contains(b[i]), goesOn { return true }
            // "If we move, we move in August"
            if ["if", "when", "once", "unless"].contains(before), !openEnd { return false }
            return goesOn && (openEnd || n >= 3)
        case ".": return goesOn && (hanging.contains(last) || ["to", "of", "with"].contains(last))
        default: return false
        }
    }

    /// "th- the", "re- the redesign": a word broken off and then said in full. "Pre- and post-launch" stays.
    private static let forms: [[String]] = [["don't", "doesn't"], ["go", "goes"], ["seen", "saw"], ["has", "have"], ["was", "were"], ["is", "are"], ["do", "does"], ["done", "did"], ["come", "came"], ["run", "ran"], ["haven't", "hasn't"], ["wasn't", "weren't"], ["isn't", "aren't"], ["give", "gave"], ["knowed", "knew"], ["buyed", "bought"], ["goed", "went"], ["eated", "ate"]]
    /// "The restau restaurant", "He go, he goes there", "Is there, are there any seats?", "Do you, do you want to come?"
    private static func halfWords(_ words: [Word]) -> [Word] {
        guard words.count >= 3 else { return words }
        var w = words, i = 0
        func at(_ k: Int) -> String { k < w.count ? bare(w[k].text) : "" }
        func pause(_ k: Int) -> Character? { k >= 0 && k < w.count ? w[k].text.last.flatMap { ",.?!;:…".contains($0) ? $0 : nil } : "." }
        while i + 1 < w.count {
            let a = at(i), b = at(i + 1), first = i == 0 || ".?!…".contains(pause(i - 1) ?? " "), up = Self.raises(w, i)
            var n = 0
            if a.count >= 4, b.count >= a.count + 2, b.hasPrefix(a), pause(i) == nil || pause(i) == ",", a.allSatisfy(\.isLetter), !up || first, !EnglishWords.contains(a), EnglishWords.contains(b) { n = 1 }
            if i + 4 < w.count, first || pause(i - 1) == ",", pause(i) == nil, pause(i + 1) == ",", pause(i + 2) == nil {
                let c = at(i + 2), d = at(i + 3)
                func other(_ x: String, _ y: String) -> Bool { x != y && (forms.contains { $0.contains(x) && $0.contains(y) } || y == x + "s" && !Polish.isFunctionWord(x) && ["he", "she", "it"].contains(a)) }
                if owners.contains(a), c == a, other(b, d) { n = 2 }
                if b == d, owners.contains(b) || b == "there", other(a, c) { n = 2 }
                if first, a == c, b == d, owners.contains(b), ["do", "did", "does", "can", "could", "will", "would", "are", "is", "have", "has", "should"].contains(a), pause(i + 3) == nil { n = 2 }
            }
            guard n > 0 else { i += 1; continue }
            if up { w[i + n].text = Polish.capitalised(w[i + n].text) }
            w.removeSubrange(i..<(i + n))
        }
        return w
    }
    private static func cutOff(_ words: [Word]) -> [Word] {
        guard words.contains(where: { $0.text.dropFirst().contains(where: { "-–—".contains($0) }) }) else { return words }
        var out: [Word] = [], raise = false
        for (i, w) in words.enumerated() {
            let part = bare(w.text)
            // "Th-the server", "I-I don't know": the first letters came twice.
            if let c = w.text.firstIndex(where: { "-–".contains($0) }), c > w.text.startIndex, case let (x, y) = (w.text[..<c].lowercased(), String(w.text[w.text.index(after: c)...])), let f = y.first, f.isLetter, isStutter(x, bare(y), capital: w.text.first!.isUppercase, first: out.last.map { ".?!…".contains($0.text.last ?? " ") } ?? true) {
                var w = w; w.text = w.text.first!.isUppercase ? Polish.capitalised(y) : y
                out.append(w); continue
            }
            // "in ten min- ten minutes"
            if w.text.last == "-", part.count > 1, i > 0, i + 2 < words.count, let l = out.last, bare(l.text) == bare(words[i + 1].text), bare(words[i + 2].text).hasPrefix(part) { raise = raise || l.text.first?.isUppercase == true; out.removeLast(); continue }
            // "spending" may follow after a comma as well: "sp-, um, spending".
            let end = w.text.last == "," ? w.text.dropLast().last : w.text.last
            if "-–—".contains(end ?? " "), !part.isEmpty, part.count <= 8, !["pre", "post", "non", "anti", "self", "multi", "semi"].contains(part),
               words[(i + 1)...].prefix(4).contains(where: { let n = bare($0.text); return n.hasPrefix(part) && n.count > part.count }) {
                raise = raise || w.text.first?.isUppercase == true && (out.last.map { ".?!".contains($0.text.last ?? " ") } ?? true)
                continue
            }
            // "you didn't st- go off", "W- I had a choice": a few letters that are no word. "Bio- and geo-" and a "B-" in maths stay.
            if end == "-", w.text.last == "-", part.count <= 5, i + 1 < words.count, !["and", "or", "to"].contains(bare(words[i + 1].text)), part.allSatisfy(\.isLetter), !EnglishWords.contains(part) || part.count == 1 || !part.contains(where: { "aeiouy".contains($0) }),
               !["pre", "post", "non", "anti", "self", "multi", "semi", "bio", "geo", "eco", "neuro", "socio", "nano", "micro", "macro", "inter", "intra", "extra", "ultra", "super", "sub", "mid", "ex", "co", "re", "un", "bi", "tri", "vice", "auto", "tele", "mono", "poly"].contains(part),
               w.text.first?.isLowercase == true || part.count <= 5 && (out.last.map { ".?!".contains($0.text.last ?? " ") } ?? true) && !["a", "b", "c", "d"].contains(part) {
                raise = raise || w.text.first?.isUppercase == true
                continue
            }
            var w = w
            if raise { w.text = Polish.capitalised(w.text); raise = false }
            out.append(w)
        }
        return out
    }
    private static func isStutter(_ x: String, _ y: String, capital: Bool, first: Bool) -> Bool {
        if x == y { return ["i", "the", "we", "a", "you", "he", "she", "they", "it", "and", "my", "is"].contains(x) }
        guard x.count <= 3, y.count > x.count, y.hasPrefix(x), x.allSatisfy(\.isLetter), y.allSatisfy({ $0.isLetter || "'’".contains($0) }), first || !capital || y == "i" else { return false }
        if ["re", "co", "de", "pre", "non", "e"].contains(x) || ["t-test", "t-tests", "d-day", "b-ball", "s-shaped", "c-class", "a-ha", "t-total"].contains(x + "-" + y) { return false }
        return EnglishWords.contains(y.replacingOccurrences(of: "’", with: "'")) || y.contains { "'’".contains($0) }
    }

    // MARK: Thoughts that start over

    private static let modals: Set<String> = ["can", "could", "should", "would", "will", "might", "must", "may", "can't", "couldn't", "shouldn't", "wouldn't", "won't", "is", "are", "was", "were", "been", "has", "have", "had", "need", "want", "needs", "wants", "gonna", "wanna", "isn't", "wasn't"]
    /// A thought cannot end with these: "I'll probably, …", "Please make sure, …", "This should be, …"
    private static let open: Set<String> = ["kinda", "sorta", "probably", "definitely", "maybe", "really", "just", "be", "been", "sure", "gonna", "want", "need", "wants", "needs", "wanted", "needed", "going", "send", "get", "give", "make", "take", "put", "bring", "find", "buy", "use", "try", "fix", "add", "set", "keep"]
    private static let pronouns: Set<String> = ["i", "you", "we", "they", "he", "she", "it", "this", "that", "there"]
    private static func subject(_ w: String) -> String { String(w.prefix { $0 != "'" }) }

    /// "Let me, let me just, let me check", "I really want, I really need a holiday", "We need to - we need to talk", "Send me the report, send me the report."
    private static func startsOver(_ words: [Word]) -> [Word] {
        guard words.count >= 4 else { return words }
        var w = words, k = 0, tries = 0
        let kept = Set(zip(words, Held.marks(words)).filter(\.1).map { "\($0.0.start) \($0.0.text)" })       // words that may not go
        func held(_ r: ClosedRange<Int>) -> Bool { !kept.isEmpty && r.contains { kept.contains("\(w[$0].start) \(w[$0].text)") } }
        var b = w.map { bare($0.text) }
        let most = 400 + 2 * words.count
        while k < w.count - 1, tries < most {
            tries += 1
            if b.count != w.count { b = w.map { bare($0.text) } }
            // A dash that stands alone: "So we - so we decided to stop."
            if b[k].isEmpty, k > 0, "-–—".contains(w[k].text.first ?? " ") {
                if let n = (1...6).last(where: { k - $0 >= 0 && k + $0 < b.count && b[(k - $0)..<k] == b[(k + 1)..<(k + 1 + $0)] && ($0 > 1 || hanging.contains(b[k - 1])) && !w[(k - $0)..<k].contains(where: { ",.?!".contains($0.text.last ?? " ") }) }), k + n + 1 < b.count {
                    let capital = Self.raises(w, k - n)
                    w.removeSubrange((k - n)...k); if capital { w[k - n].text = Polish.capitalised(w[k - n].text) }
                    k = max(0, k - n); continue
                }
                // "I was going to say - I think we should wait."
                let s = (0..<k).last { ".?!".contains(w[$0].text.last ?? " ") }.map { $0 + 1 } ?? 0
                if k - s >= 2, k - s <= 8, k + 3 < b.count, ["say", "to", "the", "a", "and", "because", "was", "is"].contains(b[k - 1]), !w[s..<k].contains(where: { ",;:".contains($0.text.last ?? " ") }), pronouns.contains(subject(b[k + 1])), pronouns.contains(subject(b[s])), !kept.contains("\(w[k - 1].start) \(w[k - 1].text)") { w.removeSubrange(s...k); w[s].text = Polish.capitalised(w[s].text); k = s; continue }
                k += 1; continue
            }
            // "I can be a- annoying": a word that broke off is no pause.
            guard let m = w[k].text.last, ",.?!—–-…".contains(m), m != "-" || b[k].count > 2 && EnglishWords.contains(b[k]) || ["i", "we", "to", "the", "is", "it", "so"].contains(b[k]) else {
                // "five five thirty"
                if Polish.isNumber(b[k]), k + 2 < b.count, b[k] == b[k + 1], ["fifteen", "thirty", "forty", "twenty"].contains(b[k + 2]), k > 0, ["at", "by", "until", "around", "to"].contains(b[k - 1]) { w.remove(at: k); continue }
                k += 1; continue
            }
            let p = (0..<k).last { ",.?!;:…—–".contains(w[$0].text.last ?? " ") }.map { $0 + 1 } ?? 0, n = k + 1
            let e = (n..<w.count).first { ",.?!;:…".contains(w[$0].text.last ?? " ") } ?? w.count - 1
            let first = p == 0 || ".?!…".contains(w[p - 1].text.last ?? " "), stop = (n..<w.count).first { ".?!…".contains(w[$0].text.last ?? " ") } ?? w.count - 1
            let a = Array(b[p...k]), c = Array(b[n...e])
            func drop() { let capital = Self.raises(w, p); w.removeSubrange(p...k); if capital { w[p].text = Polish.capitalised(w[p].text) } else if m != ",", b[n] != "i", !b[n].hasPrefix("i'"), EnglishWords.containsExactLowercase(b[n]) { w[p].text = w[p].text.prefix(1).lowercased() + w[p].text.dropFirst() }; k = p }
            // "She is, was, our first hire", "My, our, launch is Friday": one little word for the other.
            if m == ",", !held(k...n), let l = swapped(b, p, k), k + l < w.count - 1, !w[n..<(k + l)].contains(where: { ",.?!".contains($0.text.last ?? " ") }), w[k + l].text.last == "," || l == 1 && w[k + l].text.last?.isLetter == true && b[k + 1 + l] != "" && !dets.contains(b[k]), !["and", "or", "but"].contains(b[k + 1 + l]) {
                let capital = Self.raises(w, k - l + 1)
                if w[k + l].text.last == "," { w[k + l].text.removeLast() }
                w.removeSubrange((k - l + 1)...k); if capital { w[k - l + 1].text = Polish.capitalised(w[k - l + 1].text) }
                k = max(0, k - l); continue
            }
            // "First, fix auth. Second, second, update docs."
            if m == ",", p == k, first, b[n] == b[k], n == e, !held(k...n), Tidy.links.contains(b[k]), !Polish.isNumber(b[k]) || ["first", "second", "third", "fourth", "fifth"].contains(b[k]), n + 1 < w.count, b[n + 1] != b[k] { w.remove(at: n); continue }
            if m == ",", let r = numberTwice(w, b, p, k, e), !held(r.lowerBound...min(b.count - 1, r.upperBound)) { w.removeSubrange(r); k = max(0, r.lowerBound - 1); continue }
            // "Change the color to blue, to green.", "Let's meet at five, at six."
            if m == ",", n + 1 == e, e == stop, ".!?".contains(w[e].text.last ?? " ") || e == w.count - 1, k - p >= 2, k > 1, b[k - 1] == b[n], Tidy.places.contains(b[n]), b[k] != b[e], !held((k - 1)...e), first,
               Kinds.colours.contains(b[k]) && Kinds.colours.contains(b[e]) || Polish.kind(b[k]) != nil && Polish.kind(b[k]) == Polish.kind(b[e]) { w.removeSubrange((k - 1)...k); continue }
            // The whole sentence twice.
            if a == c, a.count >= 3, first, ",.?!".contains(m), e == stop, m == "," || w[e].text.last != "!" || m == "!", !held(p...e), a.count >= 5 || !a.contains(where: { ["love", "sorry", "miss", "promise", "swear", "know", "hate", "please", "go", "no"].contains($0) }), !(a.count == 3 && a[0].hasSuffix("n't")) { drop(); continue }
            // "Take a. Take care of yourself.", "Of the... Of course we can.": nothing ends with such a word.
            if first, ".…".contains(m), (2...5).contains(a.count), a[0] == b[n], ["the", "a", "an", "my", "your", "our"].contains(a.last!), stop > n, !held(p...k) { drop(); continue }
            // "I think we should. I think we should wait until Monday."
            if m == ".", first, a.count >= 3, c.count > a.count + 1, Array(c.prefix(a.count)) == a, a.last.map({ modals.contains($0) || hanging.contains($0) || ["to", "of", "with", "for"].contains($0) }) == true, !held(p...k) { drop(); continue }
            guard m == "," || "—–-".contains(m), !a.contains(""), !held(p...k), first || ["and", "but", "so", "because"].contains(a[0]) else { k += 1; continue }
            let lead = ["and", "but", "so", "because", "yeah", "okay"].contains(a[0]) && a.count > 1 ? 1 : 0, x = Array(a[lead...]), y = Array(b[n...stop])
            if x.count <= 6, y.count > x.count || y.count == x.count && y == c, fresh(x, y, part: Array(c)) {
                if lead > 0 { w.removeSubrange((p + 1)...k); k = p } else { drop() }
                continue
            }
            k += 1
        }
        return w
    }
    /// Whether `x` broke off and `y` starts the same thought again with other words.
    private static func fresh(_ x: [String], _ y: [String], part: [String]) -> Bool {
        guard let l = x.last, let f = y.first, y.count > 1, !(f == "i" && ["mean", "meant"].contains(y[1])) else { return false }
        let same = zip(x, y).prefix { $0 == $1 }.count
        if x.contains(where: { ["what", "who", "how", "if", "when", "where", "why", "not"].contains($0) }) && same < x.count { return false }
        // "Let me, let me check", "We should, I think we should wait"
        if x == ["let", "me"] || x == ["let", "me", "just"], y.starts(with: ["let", "me"]) { return true }
        if x.count == 2, pronouns.contains(x[0]), modals.contains(l), y.count > 4, ["think", "guess"].contains(y[1]), y[0] == "i", y[2...].starts(with: x) { return true }
        if y.last.map(modals.contains) == true, y.count <= x.count + 1 { return false }
        let s = subject(x[0])
        if pronouns.contains(s), subject(f) == s {
            // "You should, you might want to", "I've been, I was working": one of these for the other.
            let xm = x.count == 1 || x.count <= 3 && modals.contains(l) || x.count == 3 && l == "be"
            let second = y[1], ym = modals.contains(second) || f.contains("'")
            if x.count >= 2, x.count <= 3, xm, ym, y.count >= x.count + (y == part ? 1 : 2), x[1] != second || x[0] != f, !["just", "only"].contains(second), !["need", "want", "have"].contains(second) || ["need", "want", "can", "could", "should"].contains(l) && l != "can" && l != "could" { return true }
            // "I really want, I really need a holiday", "I'll probably, I'll definitely be there"
            if x.count >= 2, open.contains(l), same >= 1 || x[0] != f, part.count >= x.count, l != "just" || same == x.count - 1 {
                if ["want", "need", "wants", "needs", "wanted", "needed"].contains(l) ? y.prefix(4).contains(where: { ["want", "need", "wants", "needs", "wanted", "needed", "would", "like"].contains($0) }) : ["probably", "definitely", "maybe", "really", "kinda", "sorta", "gonna", "be", "been", "sure", "just"].contains(l) && (x.count <= 4 || same >= x.count - 2) { return true }
            }
            // "I can do Monday, I can't do Monday"
            func plain(_ w: [String]) -> [String] { w.map { $0 == "can't" ? "can" : $0 == "won't" ? "will" : $0.hasSuffix("n't") ? String($0.dropLast(3)) : $0 } }
            if x.count >= 4, x != part, plain(x) == plain(part), x.contains(where: { $0.hasSuffix("n't") }) != part.contains(where: { $0.hasSuffix("n't") }) { return true }
        }
        // "He wants, she wants a refund."
        if x.count == 2, ["i", "he", "she", "we", "they"].contains(x[0]), ["i", "he", "she", "we", "they"].contains(f), f != x[0], y[1] == x[1], y.count >= 4, y == part, !modals.contains(l) || l.hasPrefix("want") || l.hasPrefix("need"), !["know", "knows", "said", "says", "think", "hope", "see"].contains(l) { return true }
        // "Could you maybe, could you please", "Please make sure, please double check", "Can you send, can you resend the invite?"
        if ["could", "can", "would", "will", "please", "let's"].contains(x[0]), f == x[0], x.count <= 4, x.count >= 2, same >= 1, open.contains(l), y.count > x.count { return x[0] == "please" || x[0] == "let's" || same >= 2 }
        // "The app is, the website is down"
        if x.count == 3, ["the", "my", "our"].contains(x[0]), f == x[0], ["is", "are", "was", "were"].contains(l), y.count >= 4, y[2] == l { return true }
        // "Let's go with the blue, let's go with the green one"
        if same >= 4, x.count == same + 1, y.count > same + 1, !["could", "can", "might"].contains(x[1]), Kinds.colours.contains(l), Kinds.colours.contains(y[same]) { return true }
        // "The app is crashing, the app keeps crashing."
        if x.count >= 4, part.count == x.count, same == x.count - 2, x.last == part.last, modals.contains(x[same]), ["keeps", "keep", "kept"].contains(part[same]) { return true }
        return false
    }
    private static let dets: Set<String> = ["my", "our", "your", "his", "her", "their", "the", "a", "an"]
    private static let alike: [Set<String>] = [["is", "was", "are", "were", "am"], ["can", "could", "should", "will", "would", "might", "must"], ["have", "has", "had"], dets]
    /// How many words before the pause at `k` have their like right after it: "can, could" one, "have to, had to" two.
    private static func swapped(_ b: [String], _ p: Int, _ k: Int) -> Int? {
        if k + 1 < b.count, b[k] != b[k + 1], k > p || dets.contains(b[k]), alike.contains(where: { $0.contains(b[k]) && $0.contains(b[k + 1]) }), !(b[k] == "her" && k > p) { return 1 }
        if k - 1 > p, k + 2 < b.count, b[k] == "to", b[k + 2] == "to", b[k - 1] != b[k + 1], alike[2].contains(b[k - 1]), alike[2].contains(b[k + 1]) { return 2 }
        return nil
    }
    /// "three, three developers", "nine, nine thirty", "thirty, thirty five dollars"
    private static func numberTwice(_ w: [Word], _ b: [String], _ p: Int, _ k: Int, _ e: Int) -> Range<Int>? {
        guard Polish.isNumber(b[k]), k + 1 < b.count, Polish.isNumber(b[k + 1]) else { return nil }
        var s = k; while s > p, Polish.isNumber(b[s - 1]) { s -= 1 }
        let n = k - s + 1, one = b[s...k]
        guard k + n < b.count, b[(k + 1)...(k + n)] == one, !w[(k + 1)..<(k + n)].contains(where: { ",.?!".contains($0.text.last ?? " ") }) else { return nil }
        let before = s > 0 ? b[s - 1] : "", ends = ",.?!;:".contains(w[k + n].text.last ?? " "), after = !ends && k + n + 1 < b.count ? b[k + n + 1] : ""
        guard !ends, !after.isEmpty, !["zero", "oh", "first", "second", "third"].contains(b[k]), !(s == p && p > 0), !["page", "step", "room", "number", "version", "section", "chapter", "gate", "row", "table", "part", "level", "phase", "day", "week", "when", "was", "turned"].contains(before), !(b[k] == "one" && !["has", "have", "had", "need", "needs", "only", "about", "just"].contains(before)) else { return nil }
        if Polish.isNumber(after) { return ["at", "by", "until", "around", "costs", "about", "is"].contains(before) || before.hasSuffix("'s") ? s..<(k + 1) : nil }
        if ["at", "by", "until", "around", "in"].contains(before) { return Polish.kind(after) != nil ? s..<(k + 1) : nil }
        return Polish.isFunctionWord(after) ? nil : s..<(k + 1)
    }
}
