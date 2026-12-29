import Foundation
import NaturalLanguage

/// Corrections that were announced: "at four, no, five", "Send it to Priya. Sorry, to Anika.", "the salad, scratch that, the soup".
/// What comes after the cue takes the place of what it fits: a number for a number, a name for a name, "the soup" for "the salad".
/// When nothing fits, everything stays as it was said: a correction that was not made can be seen, a wrong word can not. English only.
enum Repair {
    typealias Word = LiveTranscript.Word
    /// How clearly the words say that something is taken back.
    enum Force: Int { case hint, plain, firm }
    struct Cue { var end: Int, force: Force, words: [String] }

    private static let phrases: [([String], Force)] = {
        let all: [(String, Force)] = [
            ("let me rephrase that", Force.firm), ("i misspoke", Force.firm), ("sorry i misspoke", Force.firm), ("let me rephrase", Force.firm), ("let me correct that", Force.firm), ("let me correct myself", Force.firm), ("i meant to say", Force.firm),
            ("i mean to say", Force.firm), ("change that to", Force.firm), ("make that a", Force.plain), ("i should say", Force.firm), ("or should i say", Force.firm),
            ("scratch that", Force.firm), ("scrap that", Force.firm), ("strike that", Force.firm), ("delete that", Force.firm), ("forget that", Force.firm), ("no no no", Force.firm),
            ("no no", Force.firm), ("my mistake", Force.firm), ("my bad", Force.plain), ("no wait", Force.firm), ("wait no", Force.firm),
            ("actually no", Force.firm), ("no actually", Force.firm), ("sorry no", Force.firm), ("no sorry", Force.firm), ("oops no", Force.firm),
            ("excuse me", Force.plain), ("what am i saying", Force.firm), ("i take that back", Force.firm), ("i'm sorry", Force.plain), ("i’m sorry", Force.plain), ("let me think", Force.hint), ("let me see", Force.hint),
            ("or rather", Force.firm), ("no rather", Force.firm), ("no i'm sorry", Force.firm), ("no i’m sorry", Force.firm), ("no hold on", Force.firm), ("no hang on", Force.firm), ("or you know what", Force.plain), ("i meant", Force.firm), ("i mean", Force.plain), ("make that", Force.firm),
            ("make it", Force.plain), ("never mind", Force.hint), ("nevermind", Force.hint), ("hold on", Force.plain), ("hang on", Force.plain),
            ("let's say", Force.hint), ("let’s say", Force.hint), ("let's do", Force.hint), ("let’s do", Force.hint), ("correction", Force.firm),
            ("oops", Force.firm), ("whoops", Force.firm), ("sorry", Force.plain), ("nope", Force.plain), ("no", Force.plain),
            ("wait", Force.hint), ("actually", Force.hint), ("instead", Force.hint), ("rather", Force.hint), ("well", Force.hint),
            ("or", Force.hint),
        ]
        return all.map { ($0.0.split(separator: " ").map(String.init), $0.1) }
    }()
    /// These can only come after another cue: "actually let's say Wednesday".
    private static let trailing: Set<String> = ["let's", "let’s"]
    private static let sounds: Set<String> = ["um", "uh", "uhm", "umm", "er", "erm", "ah", "oh", "ugh", "hmm"]
    static let small: Set<String> = ["the", "a", "an", "my", "our", "your", "his", "her", "their", "this", "that", "these", "those", "every", "next", "another"]
    private static let ordinals: Set<String> = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth", "thirtieth"]
    static let large: Set<String> = ["hundred", "thousand", "million", "billion", "dozen", "couple"]
    static let subjects: Set<String> = ["i", "we", "he", "she", "they", "it", "you", "there", "who", "that's", "that’s", "let's", "let’s", "it's", "it’s", "i'm", "i’m", "we're", "we’re", "he's", "he’s", "she's", "she’s", "they're", "they’re", "you're", "you’re", "i'll", "i’ll", "we'll", "we’ll", "i've", "i’ve", "we've", "we’ve", "there's", "there’s", "i'd", "i’d", "we'd", "we’d", "you'll", "you’ll", "they'll", "they’ll", "he'll", "he’ll", "she'll", "she’ll", "it'll", "it’ll"]
    private static let helpers: Set<String> = ["is", "are", "was", "were", "am", "be", "been", "do", "does", "did", "can", "could", "will", "would", "should", "may", "might", "must", "has", "have", "had", "needs", "need", "wants", "want", "says", "said", "goes", "went", "isn't", "isn’t", "can't", "can’t", "won't", "won’t", "don't", "don’t", "doesn't", "doesn’t", "gets", "got", "keeps", "makes", "made"]
    /// Words that say how much more is meant, not something else: "the beach, actually the whole island".
    private static let adding: Set<String> = ["whole", "entire", "all", "both", "also", "too", "even", "more", "most", "really", "very", "quite", "pretty", "super", "so", "especially", "always", "definitely"]
    private static let stretch: Set<String> = ["and", "or", "but", "so", "then", "because", "which", "who", "when", "if", "while", "although", "though", "since", "plus"]
    private static let limits: Set<String> = ["just", "only", "maybe", "about", "around", "like", "probably", "roughly", "almost", "at", "least", "more"]

    private static let titles: Set<String> = ["Dr.", "Mr.", "Mrs.", "Ms.", "Prof.", "St.", "Mt.", "Lt.", "Sgt.", "Capt."]
    private static let called: Set<String> = ["dr", "mr", "mrs", "ms", "miss", "prof", "professor", "doctor", "captain", "capt", "sergeant", "officer", "judge", "sir", "lady", "lord", "father", "sister", "coach", "nurse", "president", "senator", "detective", "inspector", "major", "colonel", "general", "chief", "principal", "pastor", "reverend", "rabbi"]
    /// "Dr. Lee", "J. K. Rowling": this full stop ends nothing.
    private static func isTitle(_ s: String) -> Bool { titles.contains(s) || s.count == 2 && s.last == "." && s.first!.isUppercase && !"ABCDIXYZ".contains(s.first!) }
    static func mark(_ w: Word) -> Character? { isTitle(w.text) ? nil : w.text.last.flatMap { ",.?!;:…—–".contains($0) || $0 == "-" ? $0 : nil } }
    static func ends(_ w: Word) -> Bool { !isTitle(w.text) && w.text.last.map { ".?!…".contains($0) } ?? false }

    static func run(_ words: [Word]) -> [Word] {
        guard words.count >= 3 else { return words }
        var w = afterwards(asksAnew(refined(didISay(anewFrom(restated(twice(Mended.run(words)))))))), n = 0
        while n < 24, let next = once(w) { w = next; n += 1 }
        return w
    }

    /// "It's in downloads no desktop no sorry documents": put right twice in one breath.
    private static func twice(_ words: [Word]) -> [Word] {
        let b = words.map { Polish.bare($0.text) }
        guard b.count >= 7, let i = (2..<(b.count - 4)).first(where: { b[$0] == "no" && b[$0 + 2] == "no" && ["sorry", "wait", "actually"].contains(b[$0 + 3]) }) else { return words }
        let said = [b[i - 1], b[i + 1], b[i + 4]]
        guard Set(said).count == 3, Polish.isFunctionWord(b[i - 2]), !["is", "are", "was", "were", "have", "has", "had", "there's", "i", "no", "not"].contains(b[i - 2]), !(i - 1..<(i + 3)).contains(where: { ".?!".contains(words[$0].text.last ?? " ") }),
              said.allSatisfy({ !Polish.isFunctionWord($0) && $0.count > 2 && !["one", "problem", "thanks", "way", "need"].contains($0) }) else { return words }
        return Array(words[..<(i - 1)]) + words[(i + 4)...]
    }
    /// "Give the dog a bath, scratch that, just brush him.": something else to do. "Translate this into Spanish, I mean the second paragraph.": what "this" was.
    private static func anewFrom(_ words: [Word]) -> [Word] {
        guard words.count >= 7 else { return words }
        let b = words.map { Polish.bare($0.text) }
        func start(_ i: Int) -> Int { (0..<i).last { ends(words[$0]) }.map { $0 + 1 } ?? 0 }
        for i in 3..<(b.count - 2) where mark(words[i - 1]) == "," || mark(words[i - 1]) == "." {
            if b[i] == "scratch", b[i + 1] == "that", mark(words[i + 1]) != nil, b[i + 2] == "just", i + 3 < b.count, Kinds.isDoing(b[i + 3]) {
                let s = mark(words[i - 1]) == "." ? start(i - 1) : start(i)
                if Kinds.isDoing(b[s]), !b[s..<i].contains(b[i + 3]) { var next = words[i + 2]; if words[s].text.first?.isUppercase == true { next.text = Polish.capitalised(next.text) }; return Array(words[..<s]) + [next] + words[(i + 3)...] }
            }
            if b[i] == "i", b[i + 1] == "mean", mark(words[i - 1]) == ",", i + 3 < b.count, ["the", "my", "your", "our"].contains(b[i + 2]) {
                let s = start(i), stop = (i + 2..<b.count).first { mark(words[$0]) != nil } ?? b.count - 1, new = b[(i + 3)...max(i + 3, min(stop, b.count - 1))]
                guard (1...3).contains(new.count), !new.contains(where: Polish.isFunctionWord), ends(words[stop]), let k = (s..<(i - 2)).last(where: { ["this", "that", "it"].contains(b[$0]) }), k > s, Kinds.isDoing(b[k - 1]), b[k + 1] == "into", i - k == 3, words[i - 1].text.first?.isUppercase == true else { continue }
                var said = Array(words[(i + 2)...stop]), rest = Array(words[(k + 1)..<i]); let end = String(said[said.count - 1].text.suffix(1))
                said[said.count - 1].text.removeLast(); rest[rest.count - 1].text = String(rest[rest.count - 1].text.dropLast()) + end
                return Array(words[..<k]) + said + rest + words[(stop + 1)...]
            }
        }
        return words
    }
    /// "Come at five, did I say five, I meant six."
    private static func didISay(_ words: [Word]) -> [Word] {
        let b = words.map { Polish.bare($0.text) }
        guard words.count >= 8, let i = (1..<(b.count - 5)).first(where: { b[$0] == "did" && b[$0 + 1] == "i" && b[$0 + 2] == "say" }), mark(words[i - 1]) != nil,
              let c = (i + 3..<min(b.count - 2, i + 7)).first(where: { mark(words[$0]) != nil }), b[(i + 3)...c].allSatisfy(Polish.isPlan), b[c + 1] == "i", ["mean", "meant"].contains(b[c + 2]) else { return words }
        return Array(words[..<i]) + words[(c + 1)...]
    }
    /// "Paint the bedroom white. Actually off white.", "Get me a coffee. Sorry, an iced coffee.": the same thing, said more exactly.
    private static func refined(_ words: [Word]) -> [Word] {
        guard words.count >= 5 else { return words }
        let b = words.map { Polish.bare($0.text) }
        for t in 1..<(b.count - 2) where words[t].text.last == "." && ["actually", "sorry", "no", "wait"].contains(b[t + 1]) && !Polish.isFunctionWord(b[t]) && !Polish.isPlan(b[t]) {
            guard let c = (t + 2..<min(b.count, t + 6)).first(where: { mark(words[$0]) != nil }), ends(words[c]), b[c] == b[t] else { continue }
            var p = t, f = t + 2
            if f == c { continue }
            if small.contains(b[f]) { if small.contains(b[t - 1]) { p -= 1 } else { continue } }
            else if small.contains(b[t - 1]), c - f > 2 { continue }
            let more = b[(small.contains(b[f]) ? f + 1 : f)..<c]
            guard (1...2).contains(more.count), !more.contains(where: { Polish.isFunctionWord($0) && $0 != "off" || ["not", "very", "really", "so", "too", "pretty", "more", "most", "quite", "extremely"].contains($0) || $0.hasSuffix("ly") }), t - 1 > ((0..<t).last { ends(words[$0]) } ?? -1) + 1 else { continue }
            // "oat milk. Actually, soy milk.": one kind for the other.
            if p == t, !Polish.isFunctionWord(b[t - 1]), !Kinds.colours.contains(b[t]), Kinds.of(words[max(0, t - 6)...t].map(\.text)).last != .adjective { continue }
            while small.contains(b[f]), b[f] == b[p], p < t { p += 1; f += 1 }
            var new = Array(words[f...c])
            if !new[0].text.dropFirst().contains(where: \.isUppercase), EnglishWords.containsExactLowercase(b[f]) { new[0].text = new[0].text.lowercased() }
            return refined(Array(words[..<p]) + new + words[(c + 1)...])
        }
        return words
    }
    /// "Turn the volume up, down I mean.", "I need the blue folder, the green folder I mean.": the cue came last.
    private static func afterwards(_ words: [Word]) -> [Word] {
        guard words.count >= 5 else { return words }
        let b = words.map { Polish.bare($0.text) }
        for i in 3..<(b.count - 1) where b[i] == "i" && (b[i + 1] == "mean" || b[i + 1] == "meant") && (ends(words[i + 1]) || i + 2 == b.count) && mark(words[i - 1]) == nil {
            guard let c = (max(1, i - 4)..<i).last(where: { mark(words[$0 - 1]) == "," }), !["what", "how", "that", "who", "if", "do", "did", "know"].contains(b[i - 1]) else { continue }
            var cue = [words[i], words[i + 1]], new = Array(words[c..<i])
            let end = String(words[i + 1].text.last.flatMap { ".?!…".contains($0) ? $0 : nil }.map(String.init) ?? "")
            cue[1].text = b[i + 1] + ","; new[new.count - 1].text += end
            let w = Array(words[..<c]) + cue + new + words[(i + 2)...]
            if let done = Try(w, w.map { Polish.bare($0.text) }, c, Cue(end: c + 2, force: .firm, words: ["i", "meant"])).made() { return afterwards(done) }
        }
        // "It's in the top drawer, the bottom drawer, sorry."
        let n = b.count - 1
        if b[n] == "sorry", mark(words[n - 1]) == ",", let c = (1..<(n - 1)).last(where: { mark(words[$0 - 1]) != nil }), mark(words[c - 1]) == ",", n - c >= 2, n - c <= 4, small.contains(b[c]), let p = (0..<c).last(where: { small.contains(b[$0]) }), p > 0, c - p == n - c, b[c - 1] == b[n - 1], b[p..<c] != b[c..<n], !b[p..<c].contains(where: { Tidy.helpers.contains($0) }) {
            var new = Array(words[c..<n]); new[new.count - 1].text = b[n - 1] + (words[n].text.last.map { ".?!".contains($0) ? String($0) : "" } ?? "")
            return Array(words[..<p]) + new
        }
        return words
    }

    private static let askers: Set<String> = ["what", "who", "which", "when", "where", "why", "how", "whose"]
    /// "When was, no, when were they built?", "Which theory no I mean what theory led to …?": a question that starts over. Only what comes last was meant.
    private static func asksAnew(_ words: [Word]) -> [Word] {
        guard words.count >= 6 else { return words }
        let b = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }
        var s = 0
        while s < b.count {
            let t = (s..<b.count).first { ends(words[$0]) } ?? b.count - 1
            defer { s = t + 1 }
            guard words[t].text.last == "?", askers.contains(b[s]), t - s >= 4 else { continue }
            for j in ((s + 1)...min(s + 10, t - 2)).reversed() where askers.contains(b[j]) {
                var c = j, strong = false, heard = false
                while c > s + 1 {
                    let w = b[c - 1]
                    if sounds.contains(w) || w == "err" || w == "umm" { c -= 1; heard = heard || w != "oh" }
                    else if ["no", "oops", "actually"].contains(w) { c -= 1; strong = strong || w != "actually" }
                    else if ["sorry", "wait", "or"].contains(w) { c -= 1 }
                    else if ["mean", "meant"].contains(w), c - 2 > s, b[c - 2] == "i" { c -= 2; strong = true }
                    else if w == "that", c - 2 > s, ["make", "scratch"].contains(b[c - 2]) { c -= 2; strong = true }
                    else { break }
                }
                guard c < j, !["say", "says", "said", "do", "does", "did", "would", "if", "with", "have"].contains(b[c - 1]) || c - 1 == s + 1 && strong && b[c] != "i" && !b[c - 1].hasPrefix("sa") else { continue }
                // "What is er what do they need?": broken off right after the start.
                let brokeOff = heard && c - s <= 2 && (c - s == 1 || Tidy.helpers.contains(b[s + 1]))
                guard strong || brokeOff, b[j] == b[s] || !words[(c - 1)..<(j - 1)].contains(where: { mark($0) == "," }) || c - s == 2 && Tidy.helpers.contains(b[s + 1]) else { continue }
                var w = words[j]; w.text = Polish.capitalised(w.text)
                return asksAnew(Array(words[..<s] + [w] + words[(j + 1)...]))
            }
        }
        return words
    }

    /// The first correction that can be made.
    private static func once(_ words: [Word]) -> [Word]? {
        let b = words.map { Polish.bare($0.text) }
        var held: [Bool]?
        for i in b.indices.dropFirst() where b[i - 1] != "" || i > 1 {
            if let w = notThat(words, b, i) { return w }
            guard let cue = cue(words, b, i), cue.end < b.count, !staysWhole(words, b, i, cue) else { continue }
            if held == nil { held = Held.marks(words) }
            if held![i..<cue.end].contains(true) { continue }
            if let w = Try(words, b, i, cue).made() { return w }
        }
        return nil
    }

    /// A cue that takes nothing back: more is said, or shared out, or offered.
    static func staysWhole(_ words: [Word], _ b: [String], _ i: Int, _ cue: Cue) -> Bool {
        let e = cue.end
        // "We have 12 chairs, sorry, 4 in the hall and 8 outside": how they are shared out.
        if Polish.isNumber(b[e]), e + 3 < b.count, ["in", "on", "for", "at", "from", "with"].contains(b[e + 1]), let k = (e + 2..<b.count - 1).first(where: { b[$0] == "and" || Repair.ends(words[$0]) }), b[k] == "and", Polish.isNumber(b[k + 1]), !Polish.isPlan(b[k - 1]) { return true }
        // "I'll take the train, no, I'll be fine", "I know it was Tom, sorry, it was a long day", "wait, no, Dad's cooking"
        if ["i'll", "i’ll", "we'll", "we’ll", "it'll", "that's", "it's"].contains(b[e]), b[(e + 1)...].prefix(2).contains(where: { ["fine", "okay", "ok", "alright"].contains($0) }) { return true }
        if e + 3 < b.count, b[e] == "it", b[e + 1] == "was", small.contains(b[e + 2]), let k = (0..<i).last(where: { b[$0] == "was" && $0 > 0 && b[$0 - 1] == "it" }), k + 1 < i, Polish.isNameLike(words[k + 1].text) { return true }
        if b[e].hasSuffix("'s") || b[e].hasSuffix("’s"), e + 1 < b.count, b[e + 1].hasSuffix("ing"), Polish.isNameLike(words[e].text) || small.contains(b[e - 1]) { return true }
        // "sorry, the green ones as well", "sorry, the tomatoes also need it": that comes on top.
        let part = Array(b[e...((e..<b.count).first { mark(words[$0]) != nil } ?? b.count - 1)])
        if cue.words.contains("sorry"), small.contains(b[e]) || Polish.isNameLike(words[e].text), part.contains("also") && part.count > 3 || part.count > 2 && zip(part, part.dropFirst()).enumerated().contains { $1 == ("as", "well") && ($0 + 2 == part.count || part[$0 + 2] == "please") } || part.count > 1 && (part.last == "too" || zip(part, part.dropFirst()).contains { $0 == "too" && ["while", "please", "if", "when", "for", "and"].contains($1) }) { return true }
        // "You can pay me today, or rather, you can pay me Friday if that's easier."
        if b[e] == "you", e + 1 < b.count, b[e + 1] == "can", part.contains("if") { return true }
        // "Turn it up, no, louder than that", "Move it left, no, further": the same way, only more of it.
        if i > 1, e < b.count, ["up", "down", "in", "out", "left", "right", "back", "forward", "over", "along", "away", "off"].contains(b[(0..<i).last { !b[$0].isEmpty } ?? 0]), let f = b[e...].prefix(3).first(where: { !["a", "bit", "little", "much", "even", "way", "just", "go"].contains($0) }), comparing.contains(f) { return true }
        // "I'm hungry, actually starving"
        if cue.words == ["actually"], part.count == 1, i > 1, ["i'm", "i’m", "we're", "we’re"].contains(b[i - 2]), !Polish.isPlan(b[i - 1]), !Polish.isPlan(b[e]), !Kinds.isThing(b[e]), !Polish.isNameLike(words[e].text) { return true }
        return false
    }
    private static let comparing: Set<String> = ["louder", "quieter", "softer", "higher", "lower", "further", "farther", "closer", "nearer", "faster", "slower", "harder", "bigger", "smaller", "wider", "tighter", "deeper", "more", "less"]
    /// What a cue can begin with.
    static let opening: Set<String> = Set(phrases.compactMap { $0.0.first?.replacingOccurrences(of: "’", with: "'") })
    /// The cue that starts at word `i`, with everything that belongs to it: "or, um, actually, no, wait,".
    static func cue(_ words: [Word], _ b: [String], _ i: Int) -> Cue? {
        let paused = mark(words[i - 1]) != nil || words[i].start - words[i - 1].end >= 0.4
        var e = i, force: Force?, count = 0
        outer: while e < b.count {
            if b[e].isEmpty || sounds.contains(b[e]) { e += 1; continue }
            for (p, f) in phrases where e + p.count <= b.count && b[e..<(e + p.count)].elementsEqual(p) {
                let to = e + p.count, after = to < b.count ? b[to] : "", stop = mark(words[to - 1]) != nil
                switch p[0] {
                case "or" where p.count == 1:      // "or, five", "or actually, on WhatsApp"
                    if stop == false, sounds.contains(after) { break outer }          // "Friday, or, um, Saturday"
                    if stop, to < b.count, sounds.contains(after) { break outer }
                    guard stop || ["actually", "wait", "no", "sorry", "well", "maybe"].contains(after) && after != "maybe" else { break outer }
                case "well", "instead", "rather", "or": if !paused, force == nil, p.count == 1 { break outer }
                case "let's", "let’s": if force == nil { break outer }
                case "no" where p.count == 1:
                    if !stop, count > 0, b[i..<e].contains("rather") { break outer }           // "or rather, no drink at all"
                    if count == 0, e > 0, ["yeah", "yes", "well", "oh", "so", "okay", "ok", "but", "and"].contains(b[e - 1]) { break outer }      // "Yeah, no, that's fine."
                    if count == 0, let p = b[..<e].last(where: { !sounds.contains($0) }), ["yeah", "yes"].contains(p) { break outer }
                    // "no juniors please", "no problem": without a pause it belongs to the next word.
                    let makes = after == "make" && to + 1 < b.count && ["it", "that"].contains(b[to + 1]) && (paused || to + 2 < b.count && Polish.isPlan(b[to + 2]) && Polish.isPlan(b[e - 1]))
                    if !stop, !makes, !(Polish.isPlan(after) || small.contains(after) || Tidy.places.contains(after) || force == .firm || force == .plain && (paused || count > 0)) { break outer }
                    if !stop, ["more", "less", "later", "earlier", "sooner", "one", "longer", "way", "problem", "need", "rush", "worries", "idea", "doubt", "matter", "other"].contains(after) { break outer }
                case "sorry" where p.count == 1:
                    if !stop, ["for", "about", "to", "that", "if", "but", "i", "we", "it", "guys", "everyone", "sir"].contains(after) { if !(after == "i" && to + 1 < b.count && ["mean", "meant"].contains(b[to + 1])) { break outer } }
                    if e > 0, count == 0, ["i'm", "i’m", "am", "so", "very", "really", "be", "feel", "say", "said", "we're", "we’re", "was"].contains(b[e - 1]), !(b[e - 1] == "am" && after == "pm") { break outer }
                case "wait" where p.count == 1:
                    if !stop, Polish.isPlan(after), !Polish.isPlan(e > 0 ? b[e - 1] : "") { break outer }        // "finally, wait ten minutes"
                    // "Step two, wait thirty seconds", "Take one, wait four hours"
                    if !stop, paused || !Polish.isPlan(b[i - 1]), Polish.isPlan(after) || ["a", "another"].contains(after), let u = (to + 1..<min(b.count, to + 5)).first(where: { Held.units.contains(b[$0]) }), b[to..<u].allSatisfy({ Polish.isNumber($0) || ["a", "another", "more", "few", "couple", "of"].contains($0) }), !b[max(0, i - 2)..<i].contains(where: { stem($0) == stem(b[u]) }) { break outer }
                    if !stop, ["for", "until", "till", "to", "a", "and", "time", "times", "list", "here", "there", "in", "on", "at", "till"].contains(after) { break outer }
                    // "meet me at the bank wait at the bakery instead"
                    if count == 0, !paused, !(Tidy.places.contains(after) && b[max(0, i - 4)..<i].contains(after) && b[to...].prefix(6).contains("instead")) { break outer }
                case "i": if p.count == 2, !stop, ["it", "no", "what", "every", "that", "well", "business"].contains(after) { break outer }
                case "excuse", "what", "i'm", "i’m":
                    // Said on their own these are only polite: a day, a time or the same kind of place must follow.
                    guard stop, paused || count > 0, Polish.isPlan(after) || Tidy.places.contains(after) && to + 1 < b.count && (Polish.isPlan(b[to + 1]) || b[..<i].suffix(4).contains(after)) else { break outer }
                case "let" where p.count == 3 && p[2] != "rephrase":
                    guard stop, paused || count > 0, Polish.isPlan(after) || ["no", "actually"].contains(after) && to + 1 < b.count && (mark(words[to]) != nil) && Polish.isPlan(b[to + 1]), Polish.isPlan(b[i - 1]) else { break outer }
                case "make":
                    if after.isEmpty || !paused && count == 0 { break outer }
                    // "Buy the milk, make that your first job."
                    if count == 0, ["your", "my", "our", "his", "her", "their", "happen", "clear", "work", "very", "really"].contains(after) { break outer }
                case "actually" where p.count == 1:
                    if count == 0, !paused { break outer }
                    // "went for a walk, and, uh, actually cooked something"
                    if count == 0, !stop, !Polish.isPlan(after), let p = b[..<e].last(where: { !sounds.contains($0) }), ["and", "then", "but", "so"].contains(p) { break outer }
                case "correction": if !paused, !stop, !(Polish.isPlan(after) && Polish.isPlan(b[e - 1])) { break outer }
                default: break
                }
                // "thought I should say hi", "please delete that": only a pause makes these a correction.
                if count == 0, !paused, f == .firm, p.count > 1, !["scratch that", "no wait", "wait no", "actually no", "no actually", "sorry no", "no sorry", "or rather", "oops no", "no no", "no no no"].contains(p.joined(separator: " ")) { break outer }
                if count == 0, !paused, f != .firm || p.count == 1 && p[0] != "correction", !(["am", "pm"].contains(b[e - 1]) && ["am", "pm"].contains(after)) {
                    // "the header sorry, I meant footer": two cues in a row need no pause in front of them.
                    var k = to; while k < b.count, sounds.contains(b[k]) { k += 1 }
                    guard ["sorry", "no", "i"].contains(p[0]), k < b.count, phrases.contains(where: { $0.1 != .hint && $0.0[0] != "or" && $0.0[0] != p[0] && k + $0.0.count <= b.count && b[k..<(k + $0.0.count)].elementsEqual($0.0) }) else { break outer }
                }
                force = max(force?.rawValue ?? 0, count > 0 && p[0] != "or" && p[0] != "well" ? Force.plain.rawValue : 0, f.rawValue) == 2 ? .firm : (max(force?.rawValue ?? 0, count > 0 ? 1 : 0, f.rawValue) == 1 ? .plain : .hint)
                e = to; count += 1
                // "at six, no, that's too early, at seven", "no, better at six"
                if p.last == "no", e + 2 < b.count, let k = (e..<min(b.count - 1, e + 4)).first(where: { mark(words[$0]) == "," }), ["that's", "that’s", "it's"].contains(b[e]), ["too", "wrong", "not"].contains(b[e + 1]), Polish.isPlan(b[k + 1]) || Tidy.places.contains(b[k + 1]) && k + 2 < b.count && Polish.isPlan(b[k + 2]) { e = k + 1; force = .firm }
                if p.last == "no", b[e..<min(b.count, e + 1)].first == "better", e + 1 < b.count, Polish.isPlan(b[e + 1]) || Tidy.places.contains(b[e + 1]) && e + 2 < b.count && Polish.isPlan(b[e + 2]) { e += 1 }
                continue outer
            }
            break
        }
        // "Let's meet Tuesday, um, Wednesday.": one day right after the other can only be a better one.
        if count == 0, e > i, e < b.count, paused, mark(words[e - 1]) != nil, i > 1, Polish.isMonthOrDay(b[i - 1]), Polish.isMonthOrDay(b[e]), b[i - 1] != b[e], !Polish.isPlan(b[i - 2]) {
            let s = (0..<(i - 1)).last { ends(words[$0]) }.map { $0 + 1 } ?? 0, t = (e..<b.count).first { ends(words[$0]) } ?? b.count - 1
            if b[s..<i].filter(Polish.isMonthOrDay).count == 1, !b[e...t].contains(where: { ["and", "or"].contains($0) }), mark(words[e]) == nil || e == t { return Cue(end: e, force: .plain, words: Array(b[i..<e])) }
        }
        // "The fee is 40, uh, 45 dollars.", "the third, uh, fourth floor": one number for the other.
        if count == 0, e > i, e < b.count, paused, mark(words[e - 1]) != nil, i > 1, Polish.isNumber(b[i - 1]), Polish.isNumber(b[e]), b[i - 1] != b[e], isOrdinal(b[(i - 1)..<i]) == isOrdinal(b[e...e]), !Polish.isPlan(b[i - 2]), e + 1 == b.count || !Polish.isNumber(b[e + 1]) {
            let s = (0..<(i - 1)).last { ends(words[$0]) }.map { $0 + 1 } ?? 0, t = (e..<b.count).first { ends(words[$0]) } ?? b.count - 1
            if b[s...t].filter(Polish.isNumber).count == 2, !b[s...t].contains(where: { ["and", "or", "code", "pin", "number", "count", "digits", "numbers", "maybe"].contains($0) }), mark(words[e]) == nil || e == t { return Cue(end: e, force: .plain, words: Array(b[i..<e])) }
        }
        // "He's flying from Boston, er, from Chicago on Sunday."
        if count == 0, e > i, e + 1 < b.count, paused, i > 2, Tidy.places.contains(b[e]), b[i - 2] == b[e], b[i - 1] != b[e + 1], mark(words[i - 2]) == nil, mark(words[e]) == nil, Polish.isNameLike(words[i - 1].text) && Polish.isNameLike(words[e + 1].text) || Polish.isMonthOrDay(b[i - 1]) && Polish.isMonthOrDay(b[e + 1]) || Polish.isNumber(b[i - 1]) && Polish.isNumber(b[e + 1]), mark(words[e + 1]) != ",", e + 2 == b.count || !["and", "or", "to"].contains(b[e + 2]), !["from", "to"].contains(b[e]) || b[e] == "from" || !b[..<(i - 2)].suffix(4).contains("from") { return Cue(end: e, force: .plain, words: Array(b[i..<e])) }
        // "Ask for Daniel, erm, David at the desk."
        if count == 0, e > i, e + 1 < b.count, paused, mark(words[e - 1]) != nil, i > 1, b[i - 1].first == b[e].first, b[i - 1] != b[e], Polish.isNameLike(words[i - 1].text), Polish.isNameLike(words[e].text), !Polish.isPlan(b[i - 1]), !Polish.isNameLike(words[i - 2].text), mark(words[e]) == nil || ends(words[e]), !["and", "or"].contains(b[e + 1]) { return Cue(end: e, force: .firm, words: Array(b[i..<e])) }
        // "I'll have a small, hmm, medium coffee."
        let sizes: Set<String> = ["small", "medium", "large", "regular"]
        if count == 0, e > i, e < b.count, paused, i > 1, ["a", "the", "one", "two"].contains(b[i - 2]), sizes.contains(b[i - 1]), sizes.contains(b[e]), b[i - 1] != b[e], mark(words[e]) == nil, e + 1 < b.count, !["and", "or"].contains(b[e + 1]) { return Cue(end: e, force: .plain, words: Array(b[i..<e])) }
        // "That was on Thursday, uh, Friday if I remember well."
        if count == 0, e > i, e < b.count, paused, i > 1, ["on", "until", "by", "this", "next"].contains(b[i - 2]), Polish.isMonthOrDay(b[i - 1]), Polish.isMonthOrDay(b[e]), b[i - 1] != b[e], mark(words[e]) != ",", e + 1 == b.count || !["and", "or"].contains(b[e + 1]) && !Polish.isPlan(b[e + 1]) { return Cue(end: e, force: .plain, words: Array(b[i..<e])) }
        guard let force, count > 0 else { return nil }
        // "sorry, not Sam, Pam": what it was not is part of it.
        if e + 1 < b.count, b[e] == "not" {
            for n in (1...4).reversed() where i - n >= 0 && e + 1 + n < b.count && mark(words[e + n]) == "," {
                let x = Array(b[(e + 1)...(e + n)]), y = Array(b[(i - n)..<i])
                if x == y || n > 1 && x.dropFirst().elementsEqual(y.dropFirst()) || n > 1 && x[1...] == y[1...] { return Cue(end: e + 1 + n, force: .firm, words: Array(b[i..<e])) }
                // "the third floor, wait, not the third, the fourth"
                if n == 2, small.contains(x[0]), i >= 3, b[i - 3] == x[0], b[i - 2] == x[1] { return Cue(end: e + 1 + n, force: .firm, words: Array(b[i..<e])) }
                if i >= n - 1, n > 1, small.contains(x[0]), Array(x.dropFirst()) == Array(b[(i - n + 1)..<i]) { return Cue(end: e + 1 + n, force: .firm, words: Array(b[i..<e])) }
            }
        }
        return Cue(end: e, force: force, words: Array(b[i..<e]))
    }
    /// "Send it to Sam, not Sam, Pam.", "The fee is ten dollars, not ten, twelve."
    private static func notThat(_ words: [Word], _ b: [String], _ n: Int) -> [Word]? {
        guard b[n] == "not" || b[n] == "or" && n + 1 < b.count && b[n + 1] == "not", mark(words[n - 1]) == "," else { return nil }
        let i = b[n] == "or" ? n + 2 : n + 1
        for k in (1...3).reversed() where i + k < b.count && mark(words[i + k - 1]) == "," && n - k > 0 {
            let same = Array(b[i..<(i + k)])
            // "Stop the aspirin, not the, the statin."
            if same.allSatisfy(small.contains) { continue }
            guard let p = (max(1, n - k - 2)...(n - k)).last(where: { Array(b[$0..<($0 + k)]) == same }), p + k == n || same.allSatisfy(Polish.isNumber) || k == 1 && Polish.isNameLike(words[p].text) && Polish.isNameLike(words[i].text) && Polish.isNameLike(words[i + 1].text) else { continue }
            // "Paris, Texas, not Paris, France"
            if p + k < n, mark(words[p + k - 1]) == ",", Polish.isNameLike(words[p + k].text), Polish.isNameLike(words[i + k].text) { continue }
            var stop = i + k; while stop < b.count - 1, mark(words[stop]) == nil { stop += 1 }
            let new = words[(i + k)...stop]
            guard new.count <= k + 1, ends(words[stop]) || stop + 1 == b.count || p + k < n && mark(words[stop]) == "," && ["and", "but", "so"].contains(b[stop + 1]) else { continue }
            return Try(words, b, n, Cue(end: i + k, force: .firm, words: ["not"])).put(p, p + k)
        }
        return nil
    }

    // MARK: Runs of numbers and days

    struct Run { var from: Int, to: Int, isDay: Bool }
    /// Every number and every day or time of day: "nine thirty", "a hundred", "3 pm", "Monday morning".
    static func runs(_ b: [String], _ from: Int, _ to: Int) -> [Run] {
        var out: [Run] = [], i = from
        while i < to {
            guard let k = Polish.kind(b[i]), k != .clock || i > from else {
                if ["a", "an"].contains(b[i]), i + 1 < to, large.contains(b[i + 1]), Polish.isNumber(b[i + 1]) {
                    var e = i + 1; while e < to, Polish.isNumber(b[e]) || Polish.kind(b[e]) == .clock { e += 1 }
                    out.append(Run(from: i, to: e, isDay: false)); i = e; continue
                }
                i += 1; continue
            }
            let day = k != .number && k != .clock
            var e = i + 1
            while e < to {
                if day, Polish.kind(b[e - 1]) == .month, Polish.isNumber(b[e]) { e += 1; while e < to, Polish.isNumber(b[e]) { e += 1 }; continue }      // "April 4"
                if day, let x = Polish.kind(b[e - 1]), x == .day, Polish.kind(b[e]) == .day, !["tonight", "now", "later"].contains(b[e]) { break }      // "not Tuesday, Wednesday"
                if let n = Polish.kind(b[e]) { if (n != .number && n != .clock) == day { e += 1; continue } }
                if !day, b[e] == "and" || b[e] == "point", e + 1 < to, Polish.isNumber(b[e + 1]), e > i, large.contains(b[e - 1]) || b[e] == "point" { e += 2; continue }
                break
            }
            out.append(Run(from: i, to: e, isDay: day)); i = e
        }
        return out
    }
    static func isOrdinal(_ b: ArraySlice<String>) -> Bool { b.contains { ordinals.contains($0) || $0.first?.isNumber == true && ["st", "nd", "rd", "th"].contains(String($0.drop { $0.isNumber })) } }
    static func stem(_ s: String) -> String { s.count > 3 && s.hasSuffix("s") && !s.hasSuffix("ss") ? String(s.dropLast()) : s }

    // MARK: One correction

    struct Try {
        let words: [Word], b: [String], i: Int, cue: Cue
        /// The sentence that is put right: `start..<i`, and since its last pause: `part..<i`.
        let start: Int, part: Int, ended: Bool
        /// What comes instead: `e..<stop` up to the next pause, `e..<full` up to the end of the sentence.
        let e: Int, stop: Int, full: Int
        let old: Int                                        // end of the old words, without a dash that stands alone
        private var force: Force { cue.force }

        init(_ words: [Word], _ b: [String], _ i: Int, _ cue: Cue) {
            self.words = words; self.b = b; self.i = i; self.cue = cue; e = cue.end
            var o = i; while o > 0, b[o - 1].isEmpty { o -= 1 }
            old = o
            ended = o > 0 && ends(words[o - 1])
            start = (0..<max(0, o - 1)).last { ends(words[$0]) }.map { $0 + 1 } ?? 0
            let st = start
            part = (st..<max(st, o - 1)).last { mark(words[$0]) != nil }.map { $0 + 1 } ?? st
            stop = min(b.count, (cue.end..<b.count).first { mark(words[$0]) != nil }.map { $0 + 1 } ?? b.count)
            full = min(b.count, (cue.end..<b.count).first { ends(words[$0]) }.map { $0 + 1 } ?? b.count)
        }

        private static let leads: Set<String> = Tidy.places.union(["after", "before", "until", "till", "around"])
        /// The text with `p..<q` replaced by the new words. In the middle of the old sentence its rest follows them.
        func put(_ p: Int, _ q: Int, skip: Int = 0) -> [Word]? {
            let e = e + skip
            var p = p
            guard p < q, q <= old, e < stop else { return nil }
            // "a coffee, no, two coffees", "no sugar, no, one sugar", "half a tablet, no, a whole tablet": the little word goes too.
            let many = Polish.isNumber(b[e]) && !isOrdinal(b[e...e]) || ["several", "many", "some", "both", "few", "half"].contains(b[e]), own = many || small.contains(b[e])
            if p > start, ["a", "an"].contains(b[p - 1]) && own && !Polish.isNumber(b[p]) && !(b[e] == "couple" || ["hundred", "thousand", "million", "dozen"].contains(b[e])) || b[p - 1] == "no" && many || b[p - 1] == "the" && many && q - p == 1 && b[p] != b[stop - 1] && stem(b[p]) == stem(b[stop - 1]) { p -= 1 }
            if p > start, b[p - 1] == "half", ["a", "an"].contains(b[p]), own { p -= 1 }
            // "in the morning, no, at night", "on the weekend, no, after work"
            if Self.leads.contains(b[e]), !Self.leads.contains(b[p]) {
                if p - 2 >= start, small.contains(b[p - 1]), Self.leads.contains(b[p - 2]) { p -= 2 } else if p - 1 >= start, Self.leads.contains(b[p - 1]) { p -= 1 }
            }
            // "Dear Ms. Lopez, sorry, Dear Mrs. Lopez"
            if p > start, b[p - 1] == b[e], b[p] != b[e], !Polish.isNumber(b[e]) { p -= 1 }
            if p > start, b[p - 1] == "all", b[p] != b[e], ["lowercase", "uppercase", "caps", "capitals"].contains(b[p]) { p -= 1 }
            if p > start, subjects.contains(b[p - 1]), subjects.contains(b[e]), b[e].contains(where: { "'’".contains($0) }) { return nil }
            var new = Array(words[e..<b.count])
            let begins = p == 0 || ends(words[p - 1])
            // A pause gave the new words a capital that does not belong in the middle of a sentence, and the other way round.
            if begins { new[0].text = Polish.capitalised(new[0].text) }
            else if let f = new[0].text.first, f.isUppercase, b[e].count > 1 || b[e] == "a", !new[0].text.dropFirst().contains(where: \.isUppercase), b[e] != "i", !b[e].hasPrefix("i'"), !b[e].hasPrefix("i’"), EnglishWords.containsExactLowercase(b[e]), !Polish.isMonthOrDay(b[e]) {
                if ended || !Polish.isNameLike(new[0].text) { new[0].text = f.lowercased() + new[0].text.dropFirst() }
            }
            var n = stop - e                                                   // how many of the new words take the place
            var out = Array(words[..<p])
            if q < old {
                guard stop == full || mark(words[stop - 1]) == "," else { return nil }
                var end = ""
                while let l = new[n - 1].text.last, ",.?!;:…—–-".contains(l) { end = String(l) + end; new[n - 1].text.removeLast() }
                if let l = words[q - 1].text.last, ",;:".contains(l) { new[n - 1].text.append(l) }
                var rest = Array(words[q..<old])
                while let l = rest[rest.count - 1].text.last, ",.?!;:…—–-".contains(l) { rest[rest.count - 1].text.removeLast() }
                rest[rest.count - 1].text += ended && words[old - 1].text.last == "?" ? "?" : end
                new.insert(contentsOf: rest, at: n); n += rest.count
            } else if ended, words[old - 1].text.last == "?", let k = new.firstIndex(where: ends), new[k].text.last == "." { new[k].text = new[k].text.dropLast() + "?" }
            // "The meeting with Ken, I mean Len, went well": both pauses belonged to the correction.
            // "My sister, sorry, my stepsister, is getting married."
            if n + 1 < new.count, begins, !ended, new[n - 1].text.last == ",", ["is", "are", "was", "were", "has", "have", "will", "can", "should", "needs", "wants", "than", "about"].contains(Polish.bare(new[n].text)), !subjects.contains(Polish.bare(new[n + 1].text)) { new[n - 1].text.removeLast() }
            if n < new.count, new[n - 1].text.last == ",", !ended, !begins || p > 0 || q - p <= 2 {
                let next = Polish.bare(new[n].text), pauses = words[start..<part].contains { mark($0) == "," || mark($0) == ":" }
                let colon = words[start..<max(start, p)].contains { mark($0) == ":" }, more = new[n...].prefix { !ends($0) }.contains { mark($0) == "," }
                let listed: Bool = part > start && q == old && (p == part && pauses || colon && more && !Tidy.places.contains(next))
                let rest = new[n...].prefix { !ends($0) }
                let leads: Bool = p == start && small.contains(next)
                let after = new[n...].prefix { !ends($0) && mark($0) == nil }.count
                let asks: Bool = new[n..<min(new.count, n + rest.count + 1)].contains { Polish.bare($0.text) == "please" } && next != "please"
                let greets = p > 0 && ["hey", "hi", "hello", "dear", "thanks", "bye", "cheers", "morning"].contains(b[p - 1]) || ["thanks", "thank", "cheers", "bye", "see", "talk", "love"].contains(next)
                let dated: Bool = runs(new[n...].prefix(6).map { Polish.bare($0.text) }, 0, min(6, new.count - n)).first.map { r in r.isDay && r.from == 0 && n + r.to < new.count && { subjects.contains($0) || $0.contains("'") || $0.contains("’") || ["is", "was", "won't", "doesn't"].contains($0) }(Polish.bare(new[n + r.to].text)) } ?? false
                // "at six, no wait, half six, the train is crawling", "Friday morning, does that work": a new thought starts after the pause.
                let r = rest.map { Polish.bare($0.text) }, does = ["does", "do", "is", "are", "can", "could", "will", "would", "should", "did", "was"]
                let thought = n >= 1 && r.count >= 3 && !(p > 0 && Tidy.telling.contains(b[p - 1])) && !(["that", "this", "these", "those"].contains(r[0]) && !does.contains(r[1])) && (small.contains(r[0]) || ["that's", "there's", "there", "this", "that", "everyone", "everything", "nobody", "traffic"].contains(r[0])) && !["one", "ones"].contains(r[1]) && (r[0].hasSuffix("'s") || r[1...min(3, r.count - 1)].contains { does.contains($0) || ["has", "have", "were", "won't", "isn't", "doesn't", "can't", "needs", "closes", "opens", "starts", "leaves"].contains($0) })
                    || r.count >= 3 && does.contains(r[0]) && r[0] != "was" && (subjects.contains(r[1]) || ["that", "this", "everyone", "anyone"].contains(r[1]))
                // "My neighbour, Mrs. De Wit, no, De Witte, saw everything": the pause closes what the first one opened.
                let title = p > 0 && Repair.called.contains(b[p - 1]) ? p - 1 : p, begun = (start..<max(start, title - 1)).last { mark(words[$0]) != nil }.map { $0 + 1 } ?? start
                let aside = title - begun >= 2 && title - begun < 5 && mark(words[title - 1]) == "," && ["my", "our", "his", "her", "their", "your"].contains(b[begun]) && new[0].text.first?.isUppercase == true && n <= 3
                // "It's flat 3D, ring twice.", "Seven of us are coming, counting the baby."
                let tail = new[n..<min(new.count, n + rest.count + 1)].map { Polish.bare($0.text) }
                let still = (!begins || q < old) && (next.hasSuffix("ing") && next.count > 4 && tail.count >= 2 || (Kinds.isDoing(next) && !Kinds.isThing(next) || ["ring", "call", "knock", "stay", "meet", "sleep"].contains(next)) && (tail.count <= 5 || Lists.isChore(next) || ["stay", "meet", "sleep"].contains(next)) && !Tidy.helpers.contains(next) && !Polish.isFunctionWord(next) && !Tidy.places.contains(next) && !["last", "next", "near", "early", "late"].contains(next) || tail.count == 2 && tail[1].hasSuffix("ing") && !Polish.isFunctionWord(next) && !Tidy.places.contains(next)
                    || tail.count > 2 && next == "the" && ["one", "ones", "year", "day", "week", "month", "place", "street"].contains(tail[1]) || ["never", "not"].contains(next) && tail.count > 2 || ["up", "down"].contains(next) && tail.count > 1 && tail[1] == "from"
                    || tail.count == 2 && ["floor", "door", "question", "page", "line", "row"].contains(where: tail.contains) && (Swaps.ordinals.contains(next) || Polish.isNumber(tail[1])))
                // "more than a hundred invoices last month, how many users they have, and"
                let asked = ["how", "what", "why", "who", "whether"].contains(next) && tail.count > 2 && !(p > 0 && ["ask", "tell", "asked", "told", "show", "remind", "email", "text", "call"].contains(b[p - 1]))
                if !aside, !still, !asked, !thought, !listed, !dated, !asks, !greets, !stretch.contains(next), !subjects.contains(next), !(leads && after > 3), !more || !["and", "or"].contains(next) { new[n - 1].text.removeLast() }
            }
            if n < new.count, let l = new[n - 1].text.last, "-–—".contains(l), !ended { new[n - 1].text.removeLast() }
            while n < new.count, Polish.bare(new[n].text).isEmpty, !ended { new.remove(at: n) }
            // "Add to the list: milk, no, oat milk": what stands before stays as it was.
            if let l = out.last?.text.last, "-–—".contains(l), out[out.count - 1].text.count == 1 { out.removeLast() }
            out += new
            return out
        }

        func made() -> [Word]? {
            guard old > start, e < stop, !b[e].isEmpty else { return nil }
            // "Never mind" and "Hold on" also stand on their own: "I lost my keys. Never mind. I found them."
            // "Scratch that. Scratch that." and "Send it to Bob. Scratch that. Call Ann." take back whole sentences (`obeyCue`).
            // "No, no solar cell, no no no no.", "Another question. No. Yeah."
            if cue.words.count > 3, cue.words.allSatisfy({ $0 == "no" }) { return nil }
            if b[e..<stop].allSatisfy({ ["yeah", "yes", "okay", "ok", "right", "thanks", "yep", "sure", "no", "well", "oh"].contains($0) }) { return nil }
            // "Are you Tom? No, I'm Jerry.", "Do you want coffee? No, tea.": that is the answer.
            if ended, words[old - 1].text.last == "?", cue.words == ["no"], !(["can", "could", "would", "will"].contains(b[start]) && b[start + 1] == "you" && stop - e == 1 && Polish.isMonthOrDay(b[e]) && Polish.isMonthOrDay(b[old - 1])) { return nil }
            // "sorry, the other way round, videos first": that says how, not what. "to Noah, no, Noah's swamped": that says why.
            if b[e..<min(b.count, e + 4)].contains("way"), b[e..<min(b.count, e + 3)].contains("other") { return nil }
            if b[e].hasSuffix("'s") || b[e].hasSuffix("’s"), String(b[e].dropLast(2)) == b[old - 1] { return nil }
            let strikes = cue.words.filter { ["scratch", "scrap", "strike", "delete", "forget"].contains($0) }.count
            if strikes > 1 { return nil }
            let first = b[e], new = Kinds.of(words[e..<stop].map(\.text))
            let commands = first == "please" || isNot(first) && first != "no" && first != "not" || stop - e >= 2 && (new[0] == .verb || ended && (small.contains(b[e + 1]) || ["it", "them", "him", "her", "me"].contains(b[e + 1]) || Polish.isNameLike(words[e + 1].text)) && !words[e].text.dropFirst().contains(where: \.isUppercase)) && !Polish.isFunctionWord(first) && !Polish.isPlan(first) && Kinds.isDoing(first) && !first.hasSuffix("ing") && !first.hasSuffix("ed")
            // "ten am sorry pm Singapore time"
            if !ended, ["am", "pm"].contains(first), ["am", "pm"].contains(b[old - 1]), first != b[old - 1] { return Array(words[..<(old - 1)]) + words[e...] }
            // "for Tuesday, actually the small room is taken", "today, actually the client is on holiday": that is a sentence of its own.
            if small.contains(first), let v = ((e + 2)..<max(e + 2, min(stop, e + 5))).first(where: { Self.states.contains(b[$0]) }), !b[start..<old].contains(b[v]), !b[(e + 1)..<v].contains(where: { ["that", "who", "which"].contains($0) || Tidy.places.contains($0) }) { return nil }
            if commands, ended, strikes > 0, !(stop == full && stop - e == 2 && b[e] == b[start] && Polish.isNumber(b[stop - 1])) { return nil }
            if ended, stop == full, stop - e == 2, b[e] == b[start], Polish.isNumber(b[stop - 1]), let r = runs(b, start, old).last, !r.isDay { return put(r.from, r.to, skip: 1) }
            // "It is late, no, it is not late": that disagrees, it does not put right.
            if cue.words == ["no"], subjects.contains(first), b[e..<stop].contains(where: isNot) != b[start..<old].contains(where: isNot) { return nil }
            // "It's a dive. I mean, look at this": after a full stop "I mean" only puts right what clearly fits.
            let explains = ended && (cue.words.contains("meant") || cue.words.contains("mean") && (commands || subjects.contains(first)))
            // "Come at five, sorry, six suits me better": that is a sentence of its own.
            if let r = runs(b, e, stop).first, r.from <= e + 1, r.to < stop, Self.goes.contains(b[r.to]), !b[start..<old].contains(b[r.to]) { return nil }
            if old - start >= 5, ["one", "ones"].contains(b[old - 1]), mark(words[old - 1]) == ",", let k = (max(start, old - 4)..<(old - 1)).last(where: { small.contains(b[$0]) }), k > start, mark(words[k - 1]) == "," {
                // "Get the milk, the oat one, no, the almond milk."
                if whole, !isWeak, (3...4).contains(stop - e), small.contains(b[e]), b[stop - 1] == b[k - 1], let f = (max(start, k - 4)..<(k - 1)).last(where: { small.contains(b[$0]) }), f > start, !b[(f + 1)..<k].contains(where: Polish.isFunctionWord) { return put(f, old) }
            }
            if let w = closeBy() ?? timed() { return w }
            if !explains, let w = across() ?? itIs() { return w }
            if !explains, !commands, let w = beforeTime() { return w }
            var ways = explains ? [same, removed] : [removed, amounts, theOne, unit, numbered, same, flipped, swapped, turned, inPlace, oneOff, parallel, again, itDoes, elsewhere]
            if !(ended && cue.words.contains("meant")) { ways.append(otherDoing) }
            if !commands { ways += [ranged, anchored, counted, dated, named]; if !explains { ways += [listed, sameThing, likeForLike] } }
            if !explains { ways.append(doing) }
            for way in ways { if let w = way() { return w } }
            return nil
        }
        private static let states: Set<String> = ["is", "are", "was", "were", "has", "have", "had", "will", "won't", "won’t", "can", "can't", "can’t", "isn't", "isn’t", "aren't", "aren’t", "wasn't", "wasn’t", "doesn't", "doesn’t", "didn't", "didn’t", "hasn't", "hasn’t", "needs", "said", "says", "wants", "might", "should", "would"]
        private static let fractions: Set<String> = ["half", "quarter", "third", "thirds", "quarters"], hours: Set<String> = ["half", "quarter"]
        private struct Amount { var from: Int, to: Int, odd: Bool, unit: String?, small: String?, single: Bool }
        /// "half a cup", "two and a half hours", "5 feet 10 inches", "120 over 80", "an hour": how much, with everything that belongs to it.
        private func amount(_ s: Int, _ to: Int) -> Amount? {
            var k = s, odd = false, unit: String?, small: String?, single = false
            func at(_ i: Int) -> String { i < to ? b[i] : "" }
            func number() -> Bool { let f = k; while k < to, Polish.isNumber(b[k]), !["first", "second", "third", "quarter", "half"].contains(b[k]) { k += 1 }; return k > f }
            if Self.hours.contains(at(k)) || ["a", "an"].contains(at(k)) && Self.hours.contains(at(k + 1)), case let f = Self.hours.contains(at(k)) ? k + 1 : k + 2, ["past", "to", "after"].contains(at(f)), Polish.isNumber(at(f + 1)) { return Amount(from: s, to: f + 2, odd: true, unit: "o'clock", small: nil, single: false) }
            if Self.fractions.contains(at(k)) { odd = true; k += 1; if at(k) == "of", ["a", "an"].contains(at(k + 1)) { k += 2 } else if ["a", "an"].contains(at(k)) { k += 1 } }
            else if ["a", "an"].contains(at(k)) {
                k += 1
                if Self.fractions.contains(at(k)) { odd = true; k += 1; if at(k) == "of", ["a", "an"].contains(at(k + 1)) { k += 2 } }
                else if ["full", "whole"].contains(at(k)) { odd = true; k += 1 }
                else if large.contains(at(k)) { _ = number() }
                else if Held.units.contains(at(k)) { single = true } else { return nil }
            } else if number() {
                if Self.fractions.contains(at(k)) { odd = true; k += 1 }
                if at(k) == "and", ["a", "an"].contains(at(k + 1)), Self.fractions.contains(at(k + 2)) { odd = true; k += 3 }
                if ["over", "by"].contains(at(k)), Polish.isNumber(at(k + 1)) { odd = true; k += 1; _ = number(); if at(k) != "", Held.units.contains(at(k)) { unit = b[k]; k += 1 }; return Amount(from: s, to: k, odd: true, unit: unit, small: nil, single: false) }
            } else { return nil }
            if Held.units.contains(at(k)), Repair.mark(words[k]) == nil || k == to - 1 {
                unit = stem(b[k]); k += 1
                if at(k) == "and", ["a", "an"].contains(at(k + 1)), Self.fractions.contains(at(k + 2)) { odd = true; k += 3 }
                else {
                    let f = at(k) == "and" ? k + 1 : k
                    if Polish.isNumber(at(f)), Held.units.contains(at(f + 1)), stem(at(f + 1)) != unit { odd = true; small = stem(b[f + 1]); k = f + 2 }
                }
            }
            return k > s ? Amount(from: s, to: k, odd: odd, unit: unit, small: small, single: single) : nil
        }
        /// "2 hours and 30 minutes, no, 3 hours", "120 over 80, sorry, 130 over 80", "half a tablet, no, a whole tablet"
        private func amounts() -> [Word]? {
            guard whole, !isWeak, !bareWait else { return nil }
            var s = e; while s < stop - 1, limits.contains(b[s]) { s += 1 }
            guard let new = amount(s, stop) else { return nil }
            var all: [Amount] = [], k = start
            while k < old { if let a = amount(k, old) { all.append(a); k = a.to } else { k += 1 } }
            if new.unit == nil, !new.odd { all.removeAll(where: \.single) }
            guard let was = all.last(where: { $0.unit == new.unit }) ?? all.last, was.from > start else { return nil }
            // "Floss twice a day, no, once a day is fine."
            if new.to < stop, ["is", "are", "was", "were", "sounds", "works", "helps", "will", "would", "should"].contains(b[new.to]) { return nil }
            let rest = b[new.to..<stop], after = b[was.to..<old], goesOn = !rest.isEmpty && after.starts(with: rest)
            let digits = [was, new].allSatisfy { a in a.unit == nil && a.to - a.from >= 3 && b[a.from..<a.to].allSatisfy { Held.digits.contains($0) || $0.count == 1 && $0.first!.isNumber } } && was.to - was.from == new.to - new.from
            guard was.odd || new.odd || was.single || goesOn || digits, !b[was.from..<was.to].elementsEqual(b[new.from..<new.to]) else { return nil }
            // "7 pounds 6 ounces, no, 7 ounces": only the smaller part was wrong.
            if let l = was.small, new.unit == l || new.unit == nil { return nil }
            if new.unit == nil, was.unit != nil, was.odd, !new.odd { return nil }
            if new.unit == "o'clock" || was.unit == "o'clock" { guard rest.isEmpty, new.unit == was.unit || was.to == old, was.unit == nil || was.unit == "o'clock" else { return nil }; return put(was.from, was.to) }
            if rest.isEmpty { return put(was.from, was.to) }
            if goesOn { return put(was.from, was.to + rest.count) }
            guard after.isEmpty || after.count <= 2 && stem(after.last!) == stem(rest.last!), rest.count <= 2, isPhrase(s..<stop) || new.odd && rest.count == 1 && !Polish.isFunctionWord(rest.first!) else { return nil }
            return put(was.from, old)
        }
        /// "Book the small meeting room, no, the big one": the room is still a meeting room.
        private func theOne() -> [Word]? {
            guard !isWeak, whole, stop - e >= 3, stop - e <= 5, ["one", "ones"].contains(b[stop - 1]), small.contains(b[e]), !["this", "that", "these", "those"].contains(b[e]), !["very", "other", "right", "wrong", "first", "last"].contains(b[e + 1]) || stop - e == 3 && b[e + 1] != "very", !b[(e + 1)..<(stop - 1)].contains(where: { Polish.isFunctionWord($0) && Polish.kind($0) == nil }) else { return nil }
            // "batteries for the remote, the small ones, no, the big ones": one for the other, and the remote stays as it is.
            if old > start, ["one", "ones"].contains(b[old - 1]) {
                guard let k = (max(start, old - 5)..<(old - 1)).last(where: { small.contains(b[$0]) }), !b[(k + 1)..<(old - 1)].contains(where: { Polish.isFunctionWord($0) && Polish.kind($0) == nil }) else { return nil }
                return put(k, old)
            }
            var best: Range<Int>?, k = start
            while k < old {
                guard small.contains(b[k]), k > start || words[k].text.first?.isUppercase == true else { k += 1; continue }
                var q = k + 1
                while q < old, q - k <= 4, !Polish.isFunctionWord(b[q]) || Polish.kind(b[q]) != nil, mark(words[q - 1]) == nil { q += 1 }
                if let r = timeTail(k + 1, q), r > k + 1, r < q, q - r == 1, ["today", "tomorrow", "tonight"].contains(b[r]) { q = r }
                if q - k >= 2, !["one", "ones"].contains(b[q - 1]), q - k >= 3 || best == nil || best!.count < 3 { best = k..<q }
                k = max(q, k + 1)
            }
            guard let r = best, r.lowerBound > start else { return nil }
            let head = r.count == 2 ? 1 : r.count - 1 - (r.count - 2)      // how many words in front of the thing change
            var new = Array(words[e..<(stop - 1)]); let keep = r.count == 2 ? words[(r.upperBound - 1)..<r.upperBound] : words[(r.lowerBound + 1 + head)..<r.upperBound]
            var tail = Array(keep); for i in tail.indices { while let l = tail[i].text.last, ",.?!;:".contains(l) { tail[i].text.removeLast() } }
            guard !tail.isEmpty, !tail.contains(where: { $0.text.isEmpty }) else { return nil }
            tail[tail.count - 1].text += String(words[stop - 1].text.reversed().prefix { ",.?!;:".contains($0) }.reversed())
            if new.count > 1 { new[0].text = new[0].text.lowercased() }
            let w = Array(words[..<e]) + new + tail + words[stop...]
            return Try(w, w.map { Polish.bare($0.text) }, i, cue).put(r.lowerBound, r.upperBound)
        }
        /// "Add 2 tablespoons of butter, no, teaspoons": still butter.
        private func unit() -> [Word]? {
            guard whole, !isWeak, stop - e <= 2, stop == full, Held.units.contains(b[stop - 1]), stop - e == 1 || ["a", "an"].contains(b[e]), let k = (start..<max(start, old - 1)).last(where: { Held.units.contains(b[$0]) }), k > start, b[k] != b[stop - 1], ["of", "old", "long", "ago", "later", "away", "tall", "wide"].contains(b[k + 1]) else { return nil }
            if stop - e == 1 { return put(k, k + 1) }
            return ["a", "an"].contains(b[k - 1]) ? put(k - 1, k + 1) : nil
        }
        private func letter(_ k: Int) -> Bool { k < b.count && b[k].count == 1 && b[k].first!.isLetter && words[k].text.first!.isUppercase && b[k] != "i" }
        /// One word or number somewhere in the old sentence for the same kind of thing: "Head north on the highway, sorry, south", "on the 3rd of every month, I mean the 1st".
        private func across() -> [Word]? {
            guard !ended, !isWeak, !bareWait, stop == full || mark(words[stop - 1]) == "," else { return nil }
            func only(_ n: Int, _ fits: (Int) -> Bool) -> Int? { let all = (start..<max(start, old - n + 1)).filter(fits); return all.count == 1 ? all[0] : nil }
            let y = b[e]
            if stop - e == 1, Held.far.contains(y), let pair = Tidy.opposites.first(where: { $0.contains(y) }), let k = only(1, { pair.contains(b[$0]) && b[$0] != y }), k > start, k < old - 1, old - k <= 5, !Polish.isNumber(b[k + 1]), !["on", "off"].contains(y) || ["is", "are", "it", "them", "light", "lights", "heating", "fan", "tv", "music"].contains(b[k - 1]) { return put(k, k + 1) }
            if stop - e == 2, y == "the", isOrdinal(b[(e + 1)..<stop]), let k = only(2, { b[$0] == "the" && isOrdinal(b[($0 + 1)..<($0 + 2)]) }), k > start, k + 2 < old, b[k + 1] != b[e + 1] { return put(k, k + 2) }
            func days(_ k: Int) -> Bool { b[k].hasSuffix("s") && Polish.isMonthOrDay(String(b[k].dropLast())) }
            if days(stop - 1), stop - e == 1 || stop - e == 2 && y == "on", let k = only(1, days), k > start, b[k] != b[stop - 1] { return stop - e == 2 && b[k - 1] == "on" ? put(k - 1, k + 1) : put(k, k + 1, skip: stop - e - 1) }
            // "from the 4th to the 7th, sorry, the 4th to the 8th"
            let month = (e..<stop).first { b[$0] == "of" && $0 + 2 == stop && Polish.kind(b[$0 + 1]) == .month }
            let n = (month ?? stop) - e, p = old - n
            if n >= 3, n <= 8, p > start, b[p] == y, !words[p..<(old - 1)].contains(where: { mark($0) != nil }) {
                let off = (0..<n).filter { b[p + $0] != b[e + $0] }
                if off.count == 1, let d = off.first, Polish.isPlan(b[p + d]), Polish.isPlan(b[e + d]) || isOrdinal(b[(e + d)..<(e + d + 1)]) { return put(p, old) }
                if off.count == 1, let d = off.first, isOrdinal(b[(p + d)..<(p + d + 1)]), isOrdinal(b[(e + d)..<(e + d + 1)]) { return put(p, old) }
                if month != nil, n > 3, !off.isEmpty, off.allSatisfy({ isOrdinal(b[(p + $0)..<(p + $0 + 1)]) && isOrdinal(b[(e + $0)..<(e + $0 + 1)]) }) { return put(p, old) }
            }
            // "I can do Monday or Tuesday, no, just Tuesday."
            if stop == full, stop - e == 2, ["just", "only"].contains(y), old - 3 > start, b[old - 2] == "or", b[old - 1] == b[stop - 1] || b[old - 3] == b[stop - 1] { return put(old - 3, old) }
            // "We could use Stripe, or no, let's just use Paddle."
            if stop == full, cue.words.contains("no"), ["let's", "let’s"].contains(y), stop - e <= 6, old - start <= 7, let v = ((e + 1)..<stop).first(where: { !Polish.isFunctionWord(b[$0]) && !limits.contains(b[$0]) }), Kinds.isDoing(b[v]), b[start..<old].contains(b[v]) { return put(start, old) }
            return nil
        }
        private static let edges: Set<String> = ["top", "bottom", "left", "right", "front", "back", "side", "middle", "center", "centre", "end", "start", "beginning"]
        private static let wheres: Set<String> = ["outside", "inside", "upstairs", "downstairs", "outdoors", "indoors"]
        /// What fits right next to the cue: the end of a range, a clock phrase, one person for another.
        private func closeBy() -> [Word]? {
            guard !ended, old - start >= 2 else { return nil }
            let n = stop - e, y = Array(b[e..<stop]), strong = !(cue.words.count == 1 && ["actually", "wait", "well"].contains(cue.words[0]))
            func number(_ k: Int) -> Bool { k >= start && k < old && Polish.isNumber(b[k]) }
            // "I'll have a small, hmm, medium coffee."
            let sizes: Set<String> = ["small", "medium", "large", "regular"]
            if sizes.contains(b[old - 1]), sizes.contains(y[0]), b[old - 1] != y[0], !["and", "or"].contains(b[min(e + 1, b.count - 1)]) { return put(old - 1, old) }
            // "I saw him yesterday, no, the day before yesterday."
            if n >= 4, y[0] == "the", y[1] == "day", ["before", "after"].contains(y[2]), ["yesterday", "tomorrow", "today", "tonight"].contains(b[old - 1]) { return put(old - 1, old) }
            // "The train is at ten to six, no, ten past six."
            if n == 3, ["to", "past", "after", "before", "till"].contains(y[1]), Polish.isNumber(y[0]) || ["quarter", "half"].contains(y[0]), Polish.isNumber(y[2]), old - 3 > start, ["to", "past", "after", "before", "till"].contains(b[old - 2]), number(old - 1), number(old - 3) || ["quarter", "half"].contains(b[old - 3]), b[old - 4] != "from" {
                return put(b[old - 4] == "a" && y[0] != "quarter" ? old - 4 : old - 3, old)
            }
            // "from the twentieth to the thirtieth, no, the thirty first", "from two dollars to five, no, six dollars"
            if n <= 5, let now = runs(b, e, stop).first, now.from == e || now.from == e + 1 && small.contains(y[0]), now.to == stop || now.to + 1 == stop && Held.units.contains(b[stop - 1]), let was = runs(b, start, old).last, was.to == old || was.to + 1 == old && Held.units.contains(b[old - 1]), was.isDay == now.isDay {
                let p = small.contains(b[was.from - (was.from > start ? 1 : 0)]) ? was.from - 1 : was.from
                if p - 2 > start, ["to", "until", "till", "through"].contains(b[p - 1]), let f = b[start..<(p - 1)].lastIndex(of: "from"), p - f <= 6, b[(f + 1)..<(p - 1)].contains(where: Polish.isPlan), !b[was.from..<was.to].elementsEqual(b[now.from..<now.to]) { return put(now.from == e ? was.from : p, old) }
            }
            // "a table by the window, no, outside"
            if strong, n == 1, Self.wheres.contains(y[0]), let p = (start + 1..<max(start + 1, old - 1)).last(where: { Tidy.places.contains(b[$0]) }), old - p <= 4, small.contains(b[p + 1]), !b[(p + 2)..<old].contains(where: Polish.isFunctionWord) { return put(p, old) }
            // "more expensive, no, cheaper than last year"
            if old - 2 > start, ["more", "less"].contains(b[old - 2]), y[0].count > 4, y[0].hasSuffix("er"), Kinds.of(["it", "is", y[0]]).last == .adjective || y[0].hasSuffix("ier") || y[0] == "cheaper", !["number", "other", "never", "under", "after", "rather"].contains(y[0]) { return put(old - 2, old) }
            // "Put it on top, no, at the bottom."
            if strong, n <= 3, Tidy.places.contains(y[0]), Self.edges.contains(y[n - 1]), n == 2 || small.contains(y[1]), Self.edges.contains(b[old - 1]), b[old - 1] != y[n - 1] {
                let p = small.contains(b[old - 2]) ? old - 3 : old - 2
                if p > start, Tidy.places.contains(b[p]) { return put(p, old) }
            }
            // "Dinner with Anna on Friday at seven, no, with Lisa."
            if strong, n == 2, Tidy.places.contains(y[0]), isName(e + 1), let p = (start + 1..<max(start + 1, old - 2)).last(where: { b[$0] == y[0] && isName($0 + 1) }), b[start..<old].filter({ $0 == y[0] }).count == 1, Tidy.places.contains(b[p + 2]), b[(p + 3)..<old].contains(where: Polish.isPlan), b[(p + 2)..<old].allSatisfy({ Tidy.places.contains($0) || Polish.isPlan($0) }) { return put(p, p + 2) }
            // "The blue car, no, the red one is mine."
            if n >= 4, y[0] == "the", y[2] == "one", b[start] == "the", old - start == 3, !Polish.isFunctionWord(y[1]), !Polish.isFunctionWord(b[start + 1]), b[start + 1] != y[1], ["is", "was", "has", "looks", "works", "will"].contains(y[3]) { return put(start, old) }
            if n == 3, y[0] == "the", y[2] == "one", b[start] == "the", old - start == 3, b[old - 1] == "one", b[start + 1] != y[1], stop < full, ["is", "was", "has", "looks", "works", "will"].contains(b[stop]), var w = put(start, old) {
                if w[start + 2].text.last == "," { w[start + 2].text.removeLast() }
                return w
            }
            // "Call Anna, no, text her."
            if strong, stop == full, n == 2, ["her", "him", "them"].contains(y[1]), Kinds.isDoing(y[0]), old - start == 2, Kinds.isDoing(b[start]) || ["call", "text", "email", "ring", "ask", "tell", "message"].contains(b[start]), isName(old - 1), b[start] != y[0] {
                var name = words[old - 1], verb = words[e]; while let l = name.text.last, ",;:".contains(l) { name.text.removeLast() }
                if let l = words[stop - 1].text.last, ".!?".contains(l) { name.text.append(l) }
                verb.text = words[start].text.first?.isUppercase == true ? Polish.capitalised(verb.text) : verb.text
                return Array(words[..<start]) + [verb, name] + words[stop...]
            }
            // "Tell her I'll be late, no, tell her I can't come."
            if strong, n >= 4, old - start >= 4, b[start] == y[0], b[start + 1] == y[1], ["tell", "ask", "text", "remind", "write", "send", "email"].contains(y[0]), cue.words.contains("no"), !["the", "a", "my"].contains(y[1]) { return put(start, old) }
            // "Can we meet tomorrow, or no, how about Thursday?"
            if n >= 3, ["how", "what"].contains(y[0]), y[1] == "about", cue.words.contains("no"), b[start..<old].contains(where: Polish.isPlan), y.contains(where: Polish.isPlan) { return put(start, old) }
            return nil
        }
        private static let times: Set<String> = ["dawn", "dusk", "sunrise", "sunset", "bedtime", "lunchtime", "lunch", "dinner", "breakfast", "work", "school", "class", "week", "weekend", "month", "year", "day"]
        private static let ofTimes: Set<String> = ["the", "a", "this", "next", "last", "end", "start", "beginning", "middle", "of", "early", "late"]
        private static let ways: Set<String> = ["in person", "over the phone", "on the phone", "by phone", "by email", "by post", "by text", "by mail", "on zoom", "by car", "by bus", "by train", "by plane", "on foot", "by bike", "in writing", "online", "face to face"]
        /// "in the evening, sorry, at dawn", "at the end of the week, I mean on Monday", "over the phone, no, in person"
        private func timed() -> [Word]? {
            guard whole, !isWeak, !bareWait, stop == full || mark(words[stop - 1]) == ",", stop - e <= 6 else { return nil }
            for n in 1...3 where old - n > start && stop - e <= 3 && Self.ways.contains(b[(old - n)..<old].joined(separator: " ")) && Self.ways.contains(b[e..<stop].joined(separator: " ")) { return put(old - n, old) }
            func isTime(_ r: Range<Int>) -> Bool {
                r.count >= 2 && Self.leads.contains(b[r.lowerBound]) && b[r].dropFirst().allSatisfy { Self.ofTimes.contains($0) || Self.times.contains($0) || Polish.isPlan($0) } && (Self.times.contains(b[r.upperBound - 1]) || Polish.isPlan(b[r.upperBound - 1])) && !(b[r.lowerBound] == "to" || b[r.lowerBound] == "for" || b[r.lowerBound] == "from" || b[r.lowerBound] == "with")
            }
            guard isTime(e..<stop), let p = (start + 1..<max(start + 1, old - 1)).last(where: { Self.leads.contains(b[$0]) }), old - p <= 7, isTime(p..<old) else { return nil }
            let was = b[(p + 1)..<old], new = b[(e + 1)..<stop]
            guard was.contains(where: Self.times.contains) || new.contains(where: Self.times.contains), !was.elementsEqual(new) else { return nil }
            func dated(_ s: ArraySlice<String>) -> Bool { s.contains { ["week", "weekend", "month", "year", "day"].contains($0) || [.day, .month].contains(Polish.kind($0)) } }
            guard dated(was) == dated(new) || !b[start..<p].contains(where: { Polish.isPlan($0) || Self.times.contains($0) }) else { return nil }
            return put(p, old)
        }
        private func isName(_ k: Int) -> Bool { k < b.count && Polish.isNameLike(words[k].text) && !Polish.isPlan(b[k]) }
        /// "The deposit is three hundred. Actually, it's three hundred and fifty.", "… will start Monday, actually he said Wednesday."
        private func itIs() -> [Word]? {
            guard !isWeak, !bareWait, stop == full, stop - e >= 2 else { return nil }
            var k = e
            if ["it's", "it’s"].contains(b[e]) { k = e + 1 }
            else if b[e + 1] == "said", let p = (start..<max(start, old - 1)).last(where: { b[$0] == b[e] && b[$0 + 1] == "said" }), old - p <= 9 { k = e + 2 }
            guard k > e, k < stop, let new = runs(b, k, stop).first, new.from == k else { return nil }
            func clock(_ r: Run) -> Bool { b[r.from..<r.to].contains { Polish.kind($0) == .clock } }
            let was = runs(b, start, old).filter { $0.isDay == new.isDay }, rest = b[new.to..<stop]
            guard was.count == 1, was[0].from > start, clock(was[0]) == clock(new), b[was[0].to..<old].elementsEqual(rest), rest.count <= 2, !b[was[0].from..<was[0].to].elementsEqual(b[new.from..<new.to]) else { return nil }
            return put(was[0].from, old, skip: k - e)
        }
        /// "room 5 for Tuesday, no, room 6", "channel 4, uh, no, channel 5"
        private func numbered() -> [Word]? {
            guard whole, !isWeak, stop - e >= 2, stop - e <= 3, !Polish.isFunctionWord(b[e]), !Polish.isPlan(b[e]), b[(e + 1)..<stop].allSatisfy({ Polish.isNumber($0) }) || stop - e == 2 && letter(e + 1), let k = (start..<max(start, old - 1)).last(where: { b[$0] == b[e] && (letter(e + 1) ? letter($0 + 1) : Polish.isNumber(b[$0 + 1])) }), !b[start..<old].contains("and") else { return nil }
            var q = letter(k + 1) ? k + 2 : k + 1; while q < old, Polish.isNumber(b[q]) { q += 1 }
            return b[(k + 1)..<q].elementsEqual(b[(e + 1)..<stop]) ? nil : put(k, q)
        }
        /// "outside the station. Actually, inside the station", "with mushrooms, no, without mushrooms"
        private func flipped() -> [Word]? {
            let n = stop - e
            guard n >= 2, n <= 4, stop == full, !bareWait, !isWeak, old - n > start, b[(old - n + 1)..<old].elementsEqual(b[(e + 1)..<stop]), b[old - n] != b[e] else { return nil }
            let places: Set<String> = Self.where_.union(["with", "without", "before", "after", "from", "to"])
            return places.contains(b[old - n]) && places.contains(b[e]) ? put(old - n, old) : nil
        }
        /// "We need red paint, scratch that, white paint for the door", "I'll drive. No, actually, you drive."
        private func swapped() -> [Word]? {
            guard !bareWait, !isWeak else { return nil }
            if force != .hint, !ended, stop - e >= 3, old - 2 > start, b[e + 1] == b[old - 1], b[e] != b[old - 2], !Polish.isFunctionWord(b[e]), !Polish.isFunctionWord(b[old - 2]), !Polish.isFunctionWord(b[old - 1]), !Kinds.isDoing(b[e]) || Kinds.colours.contains(b[e]), Tidy.places.contains(b[e + 2]) { return put(old - 2, old) }
            // "I'd like the salmon, actually, I'll have the chicken."
            let orders: [[String]] = [["i'd", "like"], ["i'll", "have"], ["i'll", "take"], ["i'll", "get"], ["we'll", "have"], ["we'll", "take"], ["can", "i", "get"], ["can", "i", "have"], ["could", "i", "get"], ["could", "i", "have"], ["i", "want"]]
            func order(_ r: Range<Int>) -> Bool { let x = b[r].map { $0.replacingOccurrences(of: "’", with: "'") }; return orders.contains { x.starts(with: $0) && x.count > $0.count && x[$0.count] != "to" } }
            if stop == full, order(e..<stop), order(start..<old), old - start <= 9, stop - e >= old - start - 2, !b[start..<old].contains("and") { return put(start, old) }
            // "I have a meeting at 3, no, two meetings."
            if stop == full, stop - e == 2, Polish.isNumber(b[e]), let k = (start..<max(start, old - 1)).last(where: { ["a", "an"].contains(b[$0]) && b[$0 + 1] != b[stop - 1] && stem(b[$0 + 1]) == stem(b[stop - 1]) }), k > start, old - k <= 5 { return put(k, old) }
            // "We need a table for two, no, a booth."
            if stop == full, stop - e == 2, ["a", "an"].contains(b[e]), !Polish.isFunctionWord(b[stop - 1]), !Held.units.contains(b[stop - 1]), old - 4 > start, ["a", "an"].contains(b[old - 4]), b[old - 2] == "for", Polish.isNumber(b[old - 1]) { return put(old - 4, old) }
            // "The store is closed. Wait, no, it's open until nine."
            if ended || !isWeak, stop == full, ["it's", "it’s", "they're", "they’re"].contains(b[e]), stop - e >= 2, old - start >= 3, ["is", "are"].contains(b[old - 2]), small.contains(b[start]), Tidy.opposites.contains(where: { $0.contains(b[old - 1]) && $0.contains(b[e + 1]) && b[old - 1] != b[e + 1] }) { return put(old - 1, old, skip: 1) }
            // "Cancel the order. Actually, don't cancel it."
            if ended, stop == full, stop - e == 3, ["don't", "don’t"].contains(b[e]), b[e + 1] == b[start], ["it", "that", "them"].contains(b[e + 2]), old - start >= 2, old - start <= 8, Kinds.isDoing(b[start]) {
                var no = words[e], first = words[start]
                no.text = Polish.capitalised(no.text); first.text = first.text.prefix(1).lowercased() + first.text.dropFirst()
                return Array(words[..<start]) + [no, first] + words[(start + 1)..<old] + words[stop...]
            }
            let who = { (w: String) in String(w.prefix { !"'’".contains($0) }) }
            if stop == full, old - start == stop - e, old - start >= 2, old - start <= 5, subjects.contains(b[start]), ["i", "you", "we", "he", "she", "they"].contains(b[e]), who(b[start]) != b[e], b[(start + 1)..<old].elementsEqual(b[(e + 1)..<stop]), force != .hint || ended { return put(start, old) }
            return nil
        }
        /// Where a time at the end begins: "to Sara | by Friday", "the bedroom | this weekend".
        private func timeTail(_ from: Int, _ to: Int) -> Int? {
            let own = ["work", "lunch", "dinner", "breakfast", "school", "class"], lead: Set<String> = ["on", "at", "by", "in", "before", "after", "until", "till", "around", "this", "next", "every", "the", "for"]
            guard to - from >= 1 else { return nil }
            if to - from >= 2, own.contains(b[to - 1]), ["after", "before"].contains(b[to - 2]) { return to - 2 }
            var t = to
            while t > from, let k = Polish.kind(b[t - 1]), !(k == .number && isOrdinal(b[(t - 1)..<t]) == false && t < to && Polish.kind(b[t]) != .clock && Polish.kind(b[t]) != .number) { t -= 1 }
            // "Mondays", "the weekend"
            if t == to, ["weekend", "week", "month", "year"].contains(b[to - 1]), ["the", "this", "next", "every", "last"].contains(b[to - 2]) { t = to - 1 } else if t == to, b[to - 1].hasSuffix("s"), Polish.isMonthOrDay(String(b[to - 1].dropLast())) { t = to - 1 }
            guard t < to else { return nil }
            let days = b[t..<to].contains { ![.number, nil].contains(Polish.kind($0)) } || !Polish.isPlan(b[to - 1]) || isOrdinal(b[t..<to])
            let r = t
            while t > from, r - t < 2, lead.contains(b[t - 1]) { t -= 1 }
            // "10 by 12" is a size.
            if t > from, b[t] == "by" || b[t] == "over", Polish.isNumber(b[t - 1]) { return nil }
            guard days || t < r && ["at", "by", "until", "before", "after"].contains(b[t]) else { return nil }
            return t
        }
        /// "Email the report to Sara by Friday, no, to Ben": the time was right, so the words in front of it are put right.
        private func beforeTime() -> [Word]? {
            guard whole, !isWeak, !bareWait, stop == full || mark(words[stop - 1]) == ",", stop - e <= 5, !b[e..<stop].contains(where: { Polish.isPlan($0) && !Polish.isNumber($0) || ["week", "weekend", "month", "today", "tonight", "tomorrow", "now", "later", "work", "lunch", "dinner"].contains($0) }), let t = timeTail(start + 2, old), t > start + 1, mark(words[t - 1]) == nil, !(Polish.isNumber(b[e]) && !isOrdinal(b[e...e]) && b[start..<t].contains(where: { ["a", "an"].contains($0) })) else { return nil }
            // "We take the ferry at seven, sorry, quarter to seven"
            if stop - e >= 3, ["quarter", "half"].contains(b[e]) || Polish.isNumber(b[e]), ["to", "past"].contains(b[e + 1]) || b[e + 1] == "past", Polish.isNumber(b[e + 2]), b[t..<old].contains(where: Polish.isNumber) { return nil }
            // "at 3, no, 4" is about the time.
            if runs(b, e, stop).first?.from == e, stop - e == 1 || b[t..<old].contains(where: { Polish.kind($0) == .clock }) { return nil }
            if (e..<max(e, stop - 1)).contains(where: { ["at", "by", "around", "until"].contains(b[$0]) && Polish.isNumber(b[$0 + 1]) }) { return nil }
            if ["on", "in"].contains(b[e]), stop - e >= 3, isOrdinal(b[e..<stop]) { return nil }
            var front = Array(words[..<t]); let times = Array(words[t..<old])
            front[t - 1].text += String(words[old - 1].text.last.flatMap { ",.?!".contains($0) ? $0 : nil }.map(String.init) ?? "")
            let w = front + words[i...], moved = old - t
            guard var out = Try(w, w.map { Polish.bare($0.text) }, i - moved, Cue(end: cue.end - moved, force: force, words: cue.words)).made() else { return nil }
            let at = out.count - (words.count - stop)
            guard at > 0, at <= out.count, Polish.bare(out[at - 1].text) == b[stop - 1] else { return nil }
            var tail = times, end = ""
            while let l = out[at - 1].text.last, ",.?!;:".contains(l) { end = String(l) + end; out[at - 1].text.removeLast() }
            while let l = tail[tail.count - 1].text.last, ",.?!;:".contains(l) { tail[tail.count - 1].text.removeLast() }
            tail[tail.count - 1].text += end
            out.insert(contentsOf: tail, at: at)
            return out
        }
        private static let goes: Set<String> = ["works", "suits", "is", "was", "would", "will", "sounds", "seems", "looks", "fits", "might", "could", "can", "should", "may", "won't", "won’t", "isn't", "isn’t"]
        /// "Turn left at the bakery, sorry, turn right at the bakery and keep going", "Reply to Tom and say yes. No, say no."
        private func oneOff() -> [Word]? {
            guard force != .hint, !bareWait else { return nil }
            for p in part == start ? [start] : [part, start] {
                let n = old - p
                guard n >= 4, n <= 12, stop - e >= n, b[p] == b[e], !words[p..<(old - 1)].contains(where: { mark($0) != nil }) else { continue }
                let off = (0..<n).filter { b[p + $0] != b[e + $0] }
                guard off.count == 1, let d = off.first, d < n - 1 || stop - e == n, !subjects.contains(b[p + d]), !isNot(b[p + d]), !isNot(b[e + d]) else { continue }
                return put(p, old)
            }
            if stop - e == 2, stop == full, old - 2 > start, b[old - 2] == b[e], b[old - 1] != b[e + 1], !negative, !Polish.isFunctionWord(b[e]), Kinds.isDoing(b[e]), !Polish.isFunctionWord(b[old - 1]) || Tidy.opposites.contains(where: { $0.contains(b[old - 1]) }) || ["yes", "no"].contains(b[old - 1]) { return put(old - 2, old) }
            return nil
        }
        /// "Paint the kitchen yellow. Actually, paint it white.", "Add Kevin to the thread, scratch that, add Karen."
        private func inPlace() -> [Word]? {
            guard stop == full, !bareWait, !negative else { return nil }
            let m = zip(b[start..<old], b[e..<stop]).prefix { $0 == $1 }.count
            guard m >= 1, m <= 3 else { return nil }
            if stop - e == m + 2, ["it", "them"].contains(b[e + m]), old - start >= m + 2 {
                let x = b[old - 1], y = b[stop - 1], k = Kinds.of(["it", "is", x])[2], l = Kinds.of(["it", "is", y])[2]
                if x != y, Kinds.colours.contains(x) && Kinds.colours.contains(y) || Tidy.opposites.contains(where: { $0.contains(x) && $0.contains(y) }) || force != .hint && k == .adjective && l == .adjective { return put(old - 1, old, skip: m + 1) }
            }
            if stop - e == m + 1, force != .hint, old - start > m + 1, Polish.isNameLike(words[start + m].text), Polish.isNameLike(words[stop - 1].text), !Polish.isPlan(b[stop - 1]), ["to", "from", "in", "on", "about", "for", "at"].contains(b[start + m + 1]) { return put(start + m, start + m + 1, skip: m) }
            return nil
        }
        /// "Your order ships tomorrow. No, sorry, it ships on Friday."
        private func itDoes() -> [Word]? {
            guard force != .hint, !negative, !cue.words.contains("mean"), stop - e >= 3, stop - e <= 6, stop == full, ["it", "he", "she", "they"].contains(b[e]), !Polish.isFunctionWord(b[e + 1]), !b[e..<stop].contains(where: isNot) else { return nil }
            let at = (start..<old).filter { b[$0] == b[e + 1] }
            guard at.count == 1, let v = at.first, v > start, v < old - 1, old - v <= 5, !subjects.contains(b[v - 1]) || b[v - 1] == b[e], b[(v + 1)..<old].contains(where: Polish.isPlan) == b[(e + 2)..<stop].contains(where: Polish.isPlan), !b[start..<v].contains(where: { subjects.contains($0) && $0 != b[e] }) else { return nil }
            return put(v, old, skip: 1)
        }
        private static let where_: Set<String> = ["in", "on", "at", "under", "over", "near", "by", "behind", "above", "below", "beside", "inside", "outside", "next", "opposite", "into"]
        /// "under the mat, no, in the mailbox", "behind the church, I mean in front of the church"
        private func elsewhere() -> [Word]? {
            guard force != .hint, !ended, stop == full, Self.where_.contains(b[e]), stop - e >= 3, stop - e <= 6, !b[e..<stop].contains(where: Polish.isPlan),
                  let p = (start..<max(start, old - 2)).last(where: { Self.where_.contains(b[$0]) }), p > start, old - p <= 5, b[p] != b[e], !words[p..<(old - 1)].contains(where: { mark($0) != nil }), !b[p..<old].contains(where: Polish.isPlan),
                  small.contains(b[p + 1]) || b[p] == "next", b[(e + 1)..<stop].contains(where: small.contains), isPhrase((p + 1)..<old), isPhrase((e + 1)..<stop) else { return nil }
            return put(p, old)
        }
        private static let spots: Set<String> = ["left", "right", "top", "bottom", "back", "front", "side", "middle", "center", "centre", "end", "start"]
        private var bareWait: Bool { cue.words.filter { !sounds.contains($0) } == ["wait"] }
        private var isWeak: Bool { force == .hint && cue.words.contains { ["well", "instead", "rather", "or", "never", "nevermind"].contains($0) } && !cue.words.contains("actually") }
        private func isNot(_ s: String) -> Bool { ["not", "never", "no"].contains(s) || s.hasSuffix("n't") || s.hasSuffix("n’t") }
        private var negative: Bool { b[start..<old].contains(where: isNot) }
        /// A phrase, not a sentence of its own.
        private func isPhrase(_ r: Range<Int>) -> Bool {
            if b[r].contains(where: { subjects.contains($0) && $0 != "that" && $0 != "you" && $0 != "it" || helpers.contains($0) }) { return false }
            if b[r].dropFirst().contains(where: { $0 == "it" || $0 == "you" }) && !Tidy.places.contains(b[r.lowerBound]) { return false }
            let t = Kinds.of(words[r].map(\.text))
            let w = Array(b[r]), lastThing = w.count >= 2 && (small.contains(w[0]) || limits.contains(w[0]) || Tidy.places.contains(w[0])) && !w[w.count - 1].hasSuffix("ed") && Kinds.isThing(w[w.count - 1])      // "like a LinkedIn post"
            // "the car's broken" is a sentence, "the client's logo" is not.
            if w.count == 3, small.contains(w[0]), w[1].hasSuffix("'s") || w[1].hasSuffix("’s"), t[2] != .noun || w[2].hasSuffix("en") { return false }
            // "the server crashed" is a sentence, "the paid plan" is not.
            if w.count >= 3, small.contains(w[0]), t[w.count - 1] == .verb, w[w.count - 1].hasSuffix("ed") { return false }
            return !w.indices.dropFirst().contains { t[$0] == .verb && !($0 == w.count - 1 && lastThing) && !w[$0].hasSuffix("ing") && !w[$0].hasSuffix("ed") && !Polish.isPlan(w[$0]) && !($0 + 1 < w.count && (small.contains(w[$0 - 1]) || limits.contains(w[$0 - 1]))) }
        }
        /// After a full stop the new words have to be all there is: "The food was good. Actually, the best." has nothing to put right.
        private var whole: Bool { !ended || stop == full }

        /// "Step three, no, step three, add a card": the last words said again.
        private func same() -> [Word]? {
            guard !ended, !bareWait, !isWeak, !cue.words.contains("mean") || stop == full && stop - e <= 4 else { return nil }
            for n in (2...4).reversed() where old - n >= start && e + n < b.count && b[(old - n)..<old] == b[e..<(e + n)] && !words[(old - n)..<(old - 1)].contains(where: { mark($0) != nil }) && !words[e..<(e + n - 1)].contains(where: { mark($0) != nil }) { return drop(old - n) }
            return nil
        }
        /// Takes `p..<old` and the cue out and lets the new words follow just as they are.
        private func drop(_ p: Int) -> [Word]? {
            var new = Array(words[e...])
            if p == 0 || ends(words[p - 1]) { new[0].text = Polish.capitalised(new[0].text) }
            return Array(words[..<p]) + new
        }
        /// "Tell him we're out, let me rephrase that, tell him we're passing", "I need it, nope, we need it by Friday", "I think we lost the client, or rather, we lost the deal"
        private func again() -> [Word]? {
            let n = stop - e
            guard n >= 3, !bareWait, !isWeak || force == .firm, !(ended && cue.words.contains("mean")) else { return nil }
            let x = Array(b[start..<old]), y = Array(b[e..<stop])
            if x.count >= 3, n >= x.count, subjects.contains(x[0]), subjects.contains(y[0]), x[0] != y[0], !ended, x.dropFirst().elementsEqual(y[1..<x.count]) { return put(start, old) }
            guard let p = (start..<max(start, old - 2)).last(where: { b[$0] == b[e] && b[$0 + 1] == b[e + 1] }), old - p <= n + 3, n <= old - p + 4 else { return nil }
            let k = (0..<min(old - p, n)).prefix { b[p + $0] == b[e + $0] }.count
            guard p == start || p == part || Polish.isFunctionWord(b[p - 1]) || Tidy.telling.contains(b[p - 1]), !Polish.isFunctionWord(b[p]) || subjects.contains(b[p]) || p == start && k >= 3 && force != .hint && abs(n - old + p) <= 1 else { return nil }
            // "I have to go, sorry, I have a meeting", "I am not sure, I mean I am not against it": another thought that begins the same.
            if subjects.contains(b[p]), !(force == .firm && !ended), k < old - p - 1 || abs(n - old + p) > (cue.words.contains("mean") ? 0 : 1) { return nil }
            if cue.words == ["no"], b[e..<stop].contains(where: isNot) != b[p..<old].contains(where: isNot) { return nil }
            // "Order the blue lamp, actually no, order it in black"
            if ["it", "them", "him", "her"].contains(b[e + 1]), b[p + 1] != b[e + 1] { return nil }
            return k >= 2 && (force != .hint || p == start || p == part) ? put(p, old) : nil
        }
        /// "from two to four, make that two to five": both ends of it.
        private func ranged() -> [Word]? {
            guard whole, !bareWait, !isWeak else { return nil }
            func span(_ from: Int, _ to: Int) -> Range<Int>? {
                let r = runs(b, from, to); guard r.count >= 2 else { return nil }
                let x = r[r.count - 2], y = r[r.count - 1]
                return x.isDay == y.isDay && x.to + 1 == y.from && ["to", "till", "until", "through", "and"].contains(b[x.to]) ? x.from..<y.to : nil
            }
            guard let new = span(e, stop), new.lowerBound == e || new.lowerBound == e + 1 && ["from", "between"].contains(b[e]), new.upperBound == stop, let was = span(start, old), !b[was].elementsEqual(b[new]), b[was].contains(where: { b[new].contains($0) && ["to", "till", "until", "through", "and"].contains($0) }) else { return nil }
            let from = new.lowerBound > e && was.lowerBound > start && b[was.lowerBound - 1] == b[e]
            return new.lowerBound > e && !from ? nil : put(from ? was.lowerBound - 1 : was.lowerBound, was.upperBound)
        }

        /// "Don't send it, actually, send it.", "We are not hiring, sorry, we are hiring."
        private func turned() -> [Word]? {
            func core(_ r: Range<Int>) -> [String] { b[r].filter { !isNot($0) && !["do", "does", "did", "and", "mind"].contains($0) } }
            for p in part == start ? [start] : [part, start] where stop - e <= 8 {
                let x = core(p..<old), y = core(e..<stop)
                if x == y, !x.isEmpty, b[p..<old].contains(where: isNot) != b[e..<stop].contains(where: isNot), !bareWait, cue.words != ["no"] || !subjects.contains(b[e]) || !b[e..<stop].contains(where: isNot) { return put(p, old) }
            }
            return nil
        }
        /// "the pricing page needs work, scratch that, the checkout page needs work"
        private func parallel() -> [Word]? {
            guard !bareWait, whole, !isWeak else { return nil }
            let n = stop - e
            // "The movie was good, I mean the acting was good, the story was weak."
            guard n >= 3, stop == full || !cue.words.contains("mean") else { return nil }
            for p in (max(start, old - n - 2)...max(start, old - 3)).reversed() where b[p] == b[e] && b[old - 1] == b[stop - 1] && old - p >= 3 && abs(old - p - n) <= 1 {
                let same = Set(b[p..<old]).intersection(b[e..<stop]).count
                if same >= 3, same * 2 >= n, p == start || mark(words[p - 1]) != nil || Polish.isFunctionWord(b[p]) { return put(p, old) }
            }
            return nil
        }
        /// "milk, eggs, bread, actually no bread": taken off again.
        private func removed() -> [Word]? {
            guard ["not", "no"].contains(b[e]) || b[e] == "scratch" || cue.words.last == "no", force != .hint || cue.words.contains("actually"), part > start else { return nil }
            let s = ["not", "no"].contains(b[e]) ? e + 1 : e, x = Array(b[s..<stop])
            guard !x.isEmpty, x.count <= 3, stop == full || stop < b.count && ["and", "or"].contains(b[stop]) else { return nil }
            var p = start, items: [Range<Int>] = []
            for k in start..<old where mark(words[k]) != nil || k == old - 1 { items.append(p..<(k + 1)); p = k + 1 }
            guard items.count >= 3, let k = items.lastIndex(where: { let y = Array(b[$0]); return y == x || y.first == "and" && Array(y.dropFirst()) == x || y.count > x.count && Array(y.suffix(x.count)) == x && $0 == items[0] }) else { return nil }
            var out = words[..<old].map { $0 }, r = items[k]
            if k == 0 { r = (r.upperBound - x.count)..<r.upperBound }
            out.removeSubrange(r)
            let rest = Array(words[stop...])
            while let l = out.last?.text.last, ",;:".contains(l) { out[out.count - 1].text.removeLast() }
            if stop == full { out[out.count - 1].text += String(words[stop - 1].text.last.flatMap { ".?!".contains($0) ? $0 : nil } ?? ".") } else { out[out.count - 1].text += "," }
            if out[out.count - 1].text.hasSuffix(".."), !rest.isEmpty { out[out.count - 1].text.removeLast() }
            return out + rest
        }
        /// "to Priya. Sorry, to Anika.", "the salad, scratch that, the soup", "the main branch, no, a new branch"
        private func anchored() -> [Word]? {
            guard whole, stop - e >= 2, stop - e <= 7, !isWeak else { return nil }
            var s = e; while s < stop - 2, ["just", "only"].contains(b[s]) { s += 1 }
            let f = b[s], isPlace = Tidy.places.contains(f) || f == "like"
            if limits.contains(b[e]), ["just", "only"].contains(b[e]), b[start..<old].contains(where: { $0 == "and" || $0 == "or" }), !small.contains(f), !isPlace { return nil }
            if s > e, !small.contains(f), !isPlace {        // "the whole list, actually just paid users"
                // "Email the whole team about the outage, scratch that, just the engineers": which of the two?
                guard b[start..<old].filter({ small.contains($0) }).count == 1, force != .hint || cue.words.contains("actually"), let p = (start..<(old - 1)).last(where: { small.contains(b[$0]) }), p > start, isPhrase(e..<stop), isPhrase(p..<old), old - p <= 4 else { return nil }
                return put(p, old)
            }
            guard isPlace || small.contains(f), force != .hint || !b[e..<stop].contains(where: adding.contains), !(force == .plain && ended) || !b[e..<stop].contains(where: adding.contains) else { return nil }
            // "She starts in January as a manager, no, in March.", "The budget for Q3 is 40k, no, for Q4."
            if isPlace, stop == full, stop - s == 2, let p = (start..<max(start, old - 1)).last(where: { b[$0] == f }), p > start, p + 2 < old {
                if Polish.isMonthOrDay(b[p + 1]), Polish.isMonthOrDay(b[stop - 1]) || Polish.isNumber(b[p + 1]) && Polish.isNumber(b[stop - 1]) && !Polish.isPlan(b[p + 2]) { return put(p, p + 2) }
                if ["is", "was", "are", "were"].contains(b[p + 2]), !Polish.isFunctionWord(b[p + 1]) { return put(p, p + 2) }
            }
            // "Change the headline to Talk Faster, no, to Just Talk."
            if isPlace, !ended, stop == full, stop - s >= 2, let p = (start..<max(start, old - 1)).last(where: { b[$0] == f }), p > start, old - p <= 5, words[(p + 1)..<old].allSatisfy({ $0.text.first?.isUppercase == true }), words[(s + 1)..<stop].allSatisfy({ $0.text.first?.isUppercase == true }) { return put(p, old) }
            // "Call the dentist tomorrow morning, or actually this afternoon."
            if !isPlace, let r = runs(b, s, stop).first, r.isDay, r.from <= s + 1, r.to == stop, let o = runs(b, start, old).last, o.isDay, o.to == old { return nil }
            // "on WhatsApp when it's done"
            let upTo = s + 2 < stop ? ((s + 2)..<stop).first { ["when", "if", "after", "before", "once", "until"].contains(b[$0]) } ?? stop : stop
            guard isPhrase(s..<(ended && isPlace ? upTo : stop)) else { return nil }
            // "Make the logo bigger, I mean the one on the left", "Move it to the left, I mean the logo": says which one.
            if cue.words.contains("mean"), ["one", "ones"].contains(b[s + 1]) || Self.spots.contains(b[old - 1]) && !Self.spots.contains(b[stop - 1]) { return nil }
            if s > e, small.contains(f), b[start..<old].filter({ small.contains($0) }).count > 1, stem(b[stop - 1]) != stem(b[old - 1]) { return nil }
            if isPlace {
                // "at the gym at five, or rather at the cafe at six"
                if small.contains(b[s + 1]), stop - s >= 4, let p = (start..<max(start, old - 2)).last(where: { b[$0] == f && small.contains(b[$0 + 1]) }), p > start, old - p <= 7, isPhrase(p..<old) { return put(p, old) }
                // "in March with the old team, I mean in theory": not the same kind of thing.
                if let p = (start..<max(start, old - 1)).last(where: { b[$0] == f }), p > start, old - p <= 6, isPhrase(p..<old) || Polish.isPlan(b[p + 1]), p + 2 == old || Polish.isPlan(b[p + 1]) == Polish.isPlan(b[s + 1]) || small.contains(b[p + 1]) || small.contains(b[s + 1]) { return put(p, old) }
                // "Let's meet Tuesday. Actually, on Wednesday."
                let r = runs(b, s + 1, stop)
                if r.count == 1, r[0].from == s + 1, let o = runs(b, start, old).last(where: { $0.isDay == r[0].isDay }), o.to == old, o.from > start { return put(Tidy.places.contains(b[o.from - 1]) && o.from - 1 > start ? o.from - 1 : o.from, old) }
                return nil
            }
            // "smaller, I mean the text in the footer": says which one, takes nothing back.
            if cue.words.contains("mean"), stop - s >= 4, let p = (start..<max(start, old - 1)).last(where: { b[$0] == f && b[$0 + 1] == b[s + 1] }), p + 2 < old, !Tidy.places.contains(b[p + 2]), b[s + 2] != b[p + 2] { return nil }
            // "what this regex does? Sorry, this query."
            if stop == full, stop - s == 2, let p = (start..<max(start, old - 2)).last(where: { b[$0] == f }), p > start, old - p <= 4, old - p >= 3, !isPhrase(p..<old), !b[(p + 2)..<old].contains(where: { small.contains($0) }), force != .hint { return put(p, p + 2) }
            // The thing it stands for: with the same last word if there is one, else the last one.
            let head = stem(b[stop - 1])
            func detBefore(_ k: Int) -> Int? { (max(start, k - 4)..<k).last { small.contains(b[$0]) } }
            if let h = (start..<old).last(where: { stem(b[$0]) == head }), let p = detBefore(h), p >= start, isPhrase(p..<(h + 1)), h + 1 == old || stop == full || mark(words[stop - 1]) == "," {
                if p > start || h + 1 < old { return put(p, h + 1) }
            }
            if let p = detBefore(old), p > start, old - p >= 2, isPhrase(p..<old), !b[p..<old].contains(where: { Tidy.places.contains($0) }) || old - p <= 3 {
                // "The food was good. Actually, the best.": a thing for a thing.
                let day = runs(b, p, old).last, new = runs(b, s, stop).last
                if day?.isDay == true && day?.to == old && new == nil && !b[s..<stop].contains(where: { ["week", "month", "year", "weekend", "day"].contains($0) }) { return nil }
                return put(p, old)
            }
            // "Restart the server. Correction, the worker." is above; "Call Ben, no, my sister"
            if force != .hint, let l = words[old - 1].text.first, l.isUppercase, old - 1 > start, Polish.isNameLike(words[old - 1].text), ["my", "his", "her", "our", "their"].contains(f) {
                var p = old - 1; while p > start + 1, Polish.isNameLike(words[p - 1].text) { p -= 1 }
                return put(p, old)
            }
            return nil
        }
        /// "fifty dollars for the cab, no, sixty dollars", "ten chairs. Make that twelve."
        private func counted() -> [Word]? {
            var s = e; while s < stop - 1, limits.contains(b[s]) { s += 1 }
            guard whole, let new = runs(b, s, stop).first, new.from == s, !new.isDay else { return nil }
            let was = runs(b, start, old).filter { !$0.isDay && !($0.to - $0.from == 1 && b[$0.from] == "one" && !($0.to < old && !Polish.isFunctionWord(b[$0.to])) ) && isOrdinal(b[$0.from..<$0.to]) == isOrdinal(b[new.from..<new.to]) }
            guard !was.isEmpty else { return nil }
            // "more like two thousand"
            let skip = b[e..<s].contains("like") || b[e..<s].contains("more") ? s - e : 0
            let tail = b[new.to..<stop]
            func clock(_ r: Run) -> Bool { b[r.from..<r.to].contains { Polish.kind($0) == .clock } }
            func exact(_ r: Run) -> Run {      // "3 pm" → "4": the "pm" stays
                guard clock(r), !clock(new) else { return r }
                // "1 pm, no, 11" is no 11 pm: only when the two are close.
                func hour(_ r: Run) -> Int? { let w = b[r.from]; return Int(w.prefix { $0.isNumber }) ?? ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven"].firstIndex(of: w).map { $0 + 1 } }
                guard let x = hour(r), let y = hour(new), abs(x - y) <= 3, x < 12, y < 12 else { return r }
                var r = r; while r.to > r.from + 1, Polish.kind(b[r.to - 1]) == .clock { r.to -= 1 }; return r
            }
            func same(_ r: Run) -> Bool { b[r.from..<r.to].elementsEqual(b[new.from..<new.to]) }
            // "to nine thirty no make it ten because half the team is late"
            if let f = tail.first, let r = was.last, r.to == old, ["because", "since", "so", "and", "but", "if", "when", "while", "then", "until", "before", "after", "as", "it", "we", "you", "i", "they", "he", "she", "there", "there's", "it's"].contains(f), mark(words[new.to - 1]) == nil, !same(r) { return put(r.from, old, skip: skip) }
            if let u = tail.prefix(3).last(where: { !Polish.isFunctionWord($0) && !Polish.isPlan($0) }), tail.first.map({ !Polish.isFunctionWord($0) })! {
                // "twelve dollars, and raise the yearly price to ninety, no wait, ninety nine dollars": the number right in front, not one that was said before it.
                if let l = was.last, was.count > 1, l.to == old, Held.units.contains(u), !clock(l), ((was[was.count - 2].to - 1)..<l.from).contains(where: { mark(words[$0]) != nil || ["and", "but", "then"].contains(b[$0]) }), !["at", "by", "around"].contains(b[l.from - 1]) { return put(l.from, old, skip: skip) }
                // With what is counted: "two salads" for "one salad", "sixty dollars" for "fifty dollars".
                for r in was.reversed() {
                    guard let h = (r.to..<min(old, r.to + 3)).first(where: { stem(b[$0]) == stem(u) }), let hn = (new.to..<stop).first(where: { stem(b[$0]) == stem(u) }) else { continue }
                    if h + 1 < old, hn + 1 < stop { return nil }
                    return put(r.from, h + 1, skip: skip)
                }
                guard let r = was.last, isPhrase(new.from..<stop) else { return nil }
                if r.to == old { return put(r.from, old, skip: skip) }
                if old - r.to <= 2, !b[r.to..<old].contains(where: Polish.isFunctionWord), ended || force != .hint { return put(r.from, old, skip: skip) }
                return nil
            }
            if !tail.isEmpty {         // "five in the evening", "four at the office"
                guard let r = was.last, r.to == old, isPhrase(new.from..<stop) else { return nil }
                return put(r.from, old, skip: skip)
            }
            guard let r = was.count == 1 ? was[0] : old - was.last!.to <= 2 && !b[was.last!.to..<old].contains(where: Polish.isFunctionWord) ? was.last! : nil, !same(r) else { return nil }
            // "I have three kids, no, wait, two of them …" goes on; "Table six, wait, four": one number for another.
            if force == .hint, bareWait, r.to < old - 2 { return nil }
            return put(exact(r).from, exact(r).to, skip: skip)
        }
        /// "Let's meet Tuesday, no, Wednesday", "this evening, I mean tomorrow evening"
        private func dated() -> [Word]? {
            var s = e; while s < stop - 1, ["this", "next", "on", "the", "last", "a", "late", "early"].contains(b[s]) || limits.contains(b[s]) { s += 1 }
            guard whole, let new = runs(b, s, stop).first, new.from == s, new.isDay else { return nil }
            func has(_ r: Range<Int>, _ k: Polish.Kind) -> Bool { b[r].contains { Polish.kind($0) == k } }
            let k = [Polish.Kind.day, .month, .dayPart].first { has(new.from..<new.to, $0) }!
            guard let r = runs(b, start, old).last(where: { $0.isDay && has($0.from..<$0.to, k) || k == .dayPart && $0.isDay }) ?? (k == .day ? runs(b, start, old).last { $0.isDay && has($0.from..<$0.to, .dayPart) } : nil), !b[r.from..<r.to].elementsEqual(b[new.from..<new.to]) else { return nil }
            var p = r.from; let q = r.to
            if k == .dayPart, has(p..<q, .day), !has(new.from..<new.to, .day), !(s > e && b[s - 1] == "this") { p = b[p..<q].firstIndex { Polish.kind($0) == .dayPart } ?? p }
            else if p > start, ["this", "next", "last", "a", "the", "late", "early"].contains(b[p - 1]) { p -= 1 }
            if s > e, b[e] == "on", p > start, b[p - 1] == "on" { p -= 1 }
            guard p > start || q - p < old - start || !ended else { return nil }
            if new.to < stop, q < old || !isPhrase(new.from..<stop) && !(["if", "because", "since", "when", "unless", "as"].contains(b[new.to]) && mark(words[new.to - 1]) == nil) { return nil }
            // "I'll be in Berlin tomorrow, sorry, today is …"
            if b[p..<q].contains("now") || b[p..<q].contains("later") { return nil }
            return put(p, q)
        }
        /// "Send it to Bob, no, Alice", "Use React for this, I mean Svelte"
        private func named() -> [Word]? {
            func name(_ k: Int, _ from: Int) -> Bool { k > from && !(ended && k == e) ? Polish.isNameLike(words[k].text) : Polish.isName(words[k].text) }
            guard whole, name(e, e) || !ended && Polish.isNameLike(words[e].text) else { return nil }
            var n = e + 1; while n < stop, mark(words[n - 1]) == nil, name(n, e) { n += 1 }
            var r: [Range<Int>] = [], k = start
            while k < old {
                guard name(k, start) else { k += 1; continue }
                var q = k + 1; while q < old, mark(words[q - 1]) == nil, name(q, start) { q += 1 }
                r.append(k..<q); k = q
            }
            guard var was = r.last, !b[was].elementsEqual(b[e..<n]), was.lowerBound > start || old - was.upperBound > 0 else { return nil }
            // "Dr. Lindqvist, no, Lindholm" is still a doctor.
            if !b[e..<stop].contains(where: Repair.called.contains), was.count > 1, Repair.called.contains(b[was.lowerBound]) { was = (was.lowerBound + 1)..<was.upperBound }
            if n < stop {
                // "The Hilton. Sorry, the Marriott in town", "Priya. I mean, Anika today."
                guard isPhrase(e..<stop), was.upperBound == old else { return nil }
                return put(was.lowerBound, old)
            }
            guard was.upperBound == old || r.count == 1 && force != .hint else { return nil }
            return put(was.lowerBound, was.upperBound)
        }
        /// "oranges, I mean tangerines, and grapes"
        private func listed() -> [Word]? {
            guard !ended, !isWeak, part > start, old - part <= 3, stop - e <= 3, mark(words[old - 1]) == "," || force != .hint, !b[e..<stop].contains(where: { Polish.isFunctionWord($0) || adding.contains($0) }) else { return nil }
            let before = words[part - 1].text.last ?? " "
            var p = part; if ["and", "or"].contains(b[p]) { p += 1 }
            guard before == "," || before == ":", p < old, !b[p..<old].contains(where: Polish.isFunctionWord) else { return nil }
            // "Tasks: review Tom's code, sorry, Tim's code, …": it is still a review.
            if old - p >= 2, b[p] != b[e], Lists.isChore(b[p]) || Kinds.isDoing(b[p]) && b[old - 1] == b[stop - 1], !Kinds.isDoing(b[e]) || b[e].hasSuffix("'s") || b[e].hasSuffix("’s") || b[old - 1] == b[stop - 1] { p += 1 }
            let x = Kinds.of(words[start..<old].map(\.text)).suffix(old - p), y = Kinds.of(["the"] + words[e..<stop].map(\.text)).dropFirst()
            // "Pull, wait, push" are things to do, one after the other.
            if x.first == .verb || bareWait && !words[start..<part].contains(where: { mark($0) == ":" }) && part == start { return nil }
            guard y.last != .verb || Kinds.isThing(b[stop - 1]), y.last != .adverb else { return nil }
            return put(p, old)
        }
        /// "Buy oat milk. Actually, soy milk.", "We target founders, I mean solo founders."
        private func sameThing() -> [Word]? {
            guard whole, !isWeak, !bareWait || !ended, stop - e >= 2, stop - e <= 4, isPhrase(e..<stop) else { return nil }
            var n = stop; let last = b[stop - 1]
            guard let h = (start..<old).last(where: { stem(b[$0]) == stem(last) }), !Polish.isFunctionWord(last), !Polish.isPlan(last), h > start else {
                // "the blue folder, no, red folder please"
                n = 0; return nil
            }
            guard h == old - 1 || force != .hint && stop == full else { return nil }
            _ = n
            if ["just", "only"].contains(b[e]), b[start..<old].contains(where: { $0 == "and" || $0 == "or" }) { return nil }      // "Anna and Ben, no, just Ben"
            if b[e..<stop].contains(where: adding.contains) || b[e..<(stop - 1)].contains(where: { Polish.isFunctionWord($0) && !limits.contains($0) }) { return nil }
            let t = Kinds.of(words[start..<old].map(\.text))
            var p = h
            while p - 1 > start, h - p < stop - e - 1, !Polish.isFunctionWord(b[p - 1]), !Polish.isPlan(b[p - 1]), mark(words[p - 1]) == nil, [.noun, .adjective].contains(t[p - 1 - start]) || (p - 1 > start && small.contains(b[max(start, p - 2)])) { p -= 1 }
            if p - 1 >= start, subjects.contains(b[p - 1]), p < h { p += 1 }
            return put(p, h + 1)
        }
        /// "Make the button blue, sorry, green", "Fix the header. Hold on, footer on mobile."
        private func likeForLike() -> [Word]? {
            // "Turn the volume up. Sorry, down.", "Can they do it cheaper? Sorry, faster."
            if whole, !isWeak, !bareWait, old - start >= 2, stop - e == 1, stop == full {
                let x = b[old - 1], y = b[e], more = { (w: String) in w.count > 4 && w.hasSuffix("er") && [.adjective, .adverb].contains(Kinds.of(["it", "is", w])[2]) }
                if x != y, Tidy.opposites.contains(where: { $0.contains(x) && $0.contains(y) }) || force != .hint && more(x) && more(y) { return put(old - 1, old) }
            }
            guard whole, !isWeak, !bareWait, !limits.contains(b[e]), !negative || force == .firm, old - start >= 2, !Polish.isFunctionWord(b[old - 1]), !Polish.isPlan(b[old - 1]), !Polish.isPlan(b[e]), !adding.contains(b[e]) else { return nil }
            // The new words up to where something else goes on: "footer | on mobile".
            var n = e; while n < stop, !Polish.isFunctionWord(b[n]) { n += 1 }
            guard n - e >= 1, n - e <= 2 else {
                // "I'll be late, scratch that, on time"
                if force == .firm, Tidy.places.contains(b[e]), stop - e <= 3, stop == full, ["be", "is", "are", "was", "were", "i'm", "i’m", "it's", "it’s", "we're", "we’re"].contains(b[old - 2]) { return put(old - 1, old) }
                return nil
            }
            if n < stop, !Tidy.places.contains(b[n]) && !Tidy.goesOn.contains(b[n]) || n < stop && !isPhrase(e..<stop) { return nil }
            let x = Kinds.of(words[start..<old].map(\.text)), before = b[old - 2]
            let xk = x[x.count - 1], context = words[start..<(old - 1)].map(\.text), y = Kinds.of(context + words[e..<n].map(\.text)).suffix(n - e)
            guard let yk = y.last else { return nil }
            // One opposite or colour for another is always a correction; one adjective for another may only add to it ("cheap, actually great").
            let pair = Tidy.opposites.contains { $0.contains(b[old - 1]) && $0.contains(b[e]) } || Kinds.colours.contains(b[old - 1]) && Kinds.colours.contains(b[n - 1])
            if pair { return put(old - 1, old) }
            if Kinds.colours.contains(b[old - 1]) != Kinds.colours.contains(b[n - 1]) { return nil }
            guard force != .hint else { return nil }
            // "a hot latte, no, iced", "an aisle seat, actually window": it may as well be the word in front that is wrong.
            if n - e == 1, xk == .noun, !Polish.isFunctionWord(before), x.count > 1, [.adjective, .noun].contains(x[x.count - 2]), old - 2 > start || yk == .adjective { return nil }
            // "I'm thinking pasta for dinner, scratch that, sushi": which of the two?
            if xk == .noun, Tidy.places.contains(before), old - 3 > start, x[x.count - 3] == .noun, !small.contains(b[old - 4]) { return nil }
            if xk == .noun || Kinds.isThing(b[old - 1]) && small.contains(before), yk == .noun || Kinds.isThing(b[n - 1]) && yk != .adverb && yk != .verb { return xk == .verb ? nil : put(old - 1, old) }
            if xk == .adjective, yk == .adjective, force == .firm || cue.words.contains("sorry") || cue.words.contains("no") { return put(old - 1, old) }
            return nil
        }
        /// "Can you delete, I mean, archive the old file", "I'll call the bank. Or actually, email the bank tomorrow."
        private func otherDoing() -> [Word]? {
            guard whole, !isWeak, !bareWait, !Polish.isFunctionWord(b[e]), !Polish.isPlan(b[e]) else { return nil }
            let does = Kinds.of(["you", "should"] + words[e..<stop].map(\.text))[2] == .verb && !b[e].hasSuffix("ing")
            // The same thing, something else to do with it.
            for v in (start..<max(start, old - 1)).reversed() where (!Polish.isFunctionWord(b[v]) || ["get", "make", "take", "put"].contains(b[v])) && old - v >= 2 && old - v <= 6 {
                let rest = b[(v + 1)..<old]
                if e + 1 + rest.count <= stop, b[(e + 1)..<(e + 1 + rest.count)].elementsEqual(rest), b[v] != b[e] {
                    // "We target founders, I mean solo founders": which founders, not something else to do with them.
                    if rest.count == 1, !does || v > start && subjects.contains(b[v - 1]) && Kinds.of([b[e]])[0] == .noun { continue }
                    let tag = Kinds.of(words[start..<old].map(\.text))[v - start]
                    guard tag == .verb || v == start || Polish.isFunctionWord(b[v - 1]) && Kinds.isDoing(b[v]) else { continue }
                    return put(v, old)
                }
            }
            return nil
        }
        /// "Can you delete, I mean, archive the old file": the verb alone, the thing had not been said yet.
        private func doing() -> [Word]? {
            guard whole, !isWeak, !bareWait, !Polish.isFunctionWord(b[e]), !Polish.isPlan(b[e]) else { return nil }
            guard !ended || old - start >= 3 else { return nil }
            let v = old - 1
            guard !Polish.isNameLike(words[v].text) || v == start, stop == full || b[stop] != b[max(start, v - 1)] || v == start else { return nil }
            guard v == start || v == part && Tidy.links.contains(b[v - 1]) || ["to", "you", "please", "can", "could", "should", "will", "would", "i'll", "i’ll", "we'll", "we’ll", "and", "then", "let's", "let’s", "don't", "don’t"].contains(b[v - 1]) else { return nil }
            guard b[v] != b[e], stop - e == 1 && stop < full || v > start, Kinds.isDoing(b[v]), Kinds.isDoing(b[e]), stop - e > 1 || stop < full || v > start else { return nil }
            if force == .hint, stop - e == 1 { return nil }
            return put(v, old)
        }
    }
}

/// What kind of word something is.
enum Kinds {
    static let colours: Set<String> = ["red", "blue", "green", "yellow", "orange", "purple", "pink", "black", "white", "grey", "gray", "brown", "beige", "navy", "teal", "gold", "silver"]
    private static let lock = NSLock()
    nonisolated(unsafe) private static var last: (words: [String], tags: [NLTag]) = ([], [])
    /// The kind of every word, read in its sentence.
    private static let tagger = NLTagger(tagSchemes: [.lexicalClass])
    nonisolated(unsafe) private static var known: [String: Bool] = [:]
    static func of(_ words: [String]) -> [NLTag] {
        lock.lock(); defer { lock.unlock() }
        if last.words == words { return last.tags }
        var text = "", at: [String.Index: Int] = [:], from: [Int] = []
        for w in words { if !text.isEmpty { text += " " }; from.append(text.count); text += w.trimmingCharacters(in: .punctuationCharacters) }
        for (k, n) in from.enumerated() { at[text.index(text.startIndex, offsetBy: n)] = k }
        var out = [NLTag](repeating: .otherWord, count: words.count)
        let t = tagger; t.string = text
        guard !text.isEmpty else { return out }
        t.setLanguage(.english, range: text.startIndex..<text.endIndex)
        t.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
            if let k = at[r.lowerBound], let tag { out[k] = tag }
            return true
        }
        last = (words, out)
        return out
    }
    /// Asked again and again while somebody is speaking, so the answers are kept.
    private static func keep(_ key: String, _ ask: () -> Bool) -> Bool {
        lock.lock(); let k = known[key]; lock.unlock()
        if let k { return k }
        let new = ask()
        lock.lock(); if known.count > 4000 { known = [:] }; known[key] = new; lock.unlock()
        return new
    }
    static func isThing(_ w: String) -> Bool { keep("the " + w) { of(["the", w, "is", "here"])[1] == .noun } }
    static func isDoing(_ w: String) -> Bool { keep(w) { of(["you", "should", w, "the", "file"])[2] == .verb } }
}
