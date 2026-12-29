import Foundation

/// The last look at what the clean-up took out. "Book a table for Friday, actually book it under my name." takes no Friday back, and
/// "Invite Priya, sorry, and also Marco." takes nobody back. Where a day, a time, a number or a name would be gone with nothing of its
/// kind in its place, or half a sentence would be left behind, the words are said to stay and the text is cleaned up once more. English only.
enum Unsure {
    typealias Word = LiveTranscript.Word
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    private static let cues = set("no nope wait sorry actually oops rather mean meant hold hang")
    private static let around = set("oh or i well um uh er ah hmm on that no nope wait sorry actually oops rather mean meant hold hang")
    private static let sounds = set("um uh ah er erm hmm uhm like you know well so")
    /// Said out loud that what came before is not wanted at all.
    private static let gone = set("scratch scrap strike delete forget cancel ignore undo nevermind correction")
    private static let days = set("today tomorrow yesterday tonight weekend weekends week month year")
    private static let hours = set("morning afternoon evening night noon midnight lunchtime lunch dinner breakfast dawn dusk sunrise sunset")
    private static let amounts = set("none no any all both few several couple dozen more less half another every")
    private static let people = set("him her them he she they")
    private static let subjects = set("i we you he she they it that")
    private static let meals = set("lunch dinner breakfast")
    private static let clock = set("at by until till before after on")
    private static let whose = set("him her them")
    private static let leading = set("at on in from to for with by before after until till during since within under over near into about")
    private static let leaving = set("keep leave cancel skip forget drop don't never stay stop make just only")
    private static let joins = set("and also plus or")

    /// The places of the words that have to stay after all, or none.
    static func held(_ said: [Word], _ made: [Word]) -> [Int] {
        guard made.count < said.count else { return [] }
        let b = said.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }
        guard b.contains(where: cues.contains) else { return [] }
        let n = b.count, new = made.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }
        func ends(_ k: Int) -> Bool { k < 0 || k >= n || Repair.ends(said[k]) }
        var out: [Int] = [], c = 0, after = 0
        while c < n {
            guard cues.contains(b[c]), !(["mean", "meant"].contains(b[c]) && (c == 0 || b[c - 1] != "i")), !(["hold", "hang"].contains(b[c]) && (c + 1 == n || b[c + 1] != "on")), !(b[c] == "rather" && (c == 0 || !["or", "no"].contains(b[c - 1]))) else { c += 1; continue }
            var from = c, e = c + 1
            while from > 0, around.contains(b[from - 1]), !ends(from - 1) || from - 1 > 0 && ends(from - 2) { from -= 1 }
            while e < n, around.contains(b[e]), !(b[e] == "i" && (e + 1 == n || !["mean", "meant"].contains(b[e + 1]))), !(b[e] == "that" && !gone.contains(b[e - 1])) { e += 1 }
            // "Ask Leo, sorry, or Mark."
            while e > c + 1, b[e - 1] == "or" || b[e - 1] == "well" && Repair.mark(said[e - 1]) == nil { e -= 1 }
            let first = after
            defer { c = e; after = e }
            // "somewhere we can actually hear each other" and "there's no sign" take nothing back.
            if from > 0, Repair.mark(said[from - 1]) == nil, !b[from..<e].contains("or"), b[from..<e].contains("actually") || Repair.mark(said[e - 1]) == nil { continue }
            // "Add salt, wait, did I say salt, I meant sugar."
            if e < n, from > 2, b[..<from].suffix(8).joined(separator: " ").contains("did i say"), new.joined(separator: " ").contains("did i say") { out += Array((0..<n).filter { !sounds.contains(b[$0]) }); continue }
            // "I want pickles, actually no."
            if e == n, from > 1, from < n - 1, b[from] != "no", b[n - 1] == "no", new.last == "no", new.count < (0..<n).count(where: { !sounds.contains(b[$0]) }) { out += (max(0, (0..<from).last { $0 < from - 1 && ends($0) }.map { $0 + 1 } ?? 0)..<n).filter { !sounds.contains(b[$0]) }; continue }
            guard from > 0, e < n else { continue }
            var s = from - 1; while s > 0, !ends(s - 1) { s -= 1 }
            var z = e; while z < n - 1, !ends(z) { z += 1 }
            // "Send it to Mark. Actually, scrap that idea.", "Send the invoice to [accounting. Actually,] don't send it yet.": two things said, and no word of them took the other's place.
            if (e..<z).contains(where: { gone.contains(b[$0]) && $0 < e + 2 && ["that", "this", "the", "my"].contains(b[$0 + 1]) && $0 + 2 <= z && ["idea", "plan", "thought"].contains(b[$0 + 2]) }) || spliced(said, b, s, from, e, z, new, made) || which(said, b, s, from, e, z, new) || clashes(said, b, s, from, e, z, made) {
                out += (s...z).filter { !sounds.contains(b[$0]) }; continue
            }
            // "some onions, actually no onions": that is none at all, not "onions" said again.
            if b[e - 1] == "no", Repair.mark(said[e - 1]) == nil, e == z || Repair.mark(said[e]) != nil || Polish.isFunctionWord(b[e + 1]) || ["please", "today", "tonight", "either", "thanks"].contains(b[e + 1]), !Polish.isNumber(b[e]), !Polish.isPlan(b[e]), !Polish.isNameLike(said[e].text), !Polish.isFunctionWord(b[e]), b[max(s, from - 5)..<from].contains(where: { Repair.stem($0) == Repair.stem(b[e]) }), new.indices.contains(where: { Repair.stem(new[$0]) == Repair.stem(b[e]) && ($0 == 0 || new[$0 - 1] != "no") }), !new.contains("no") { out += (s...z).filter { !sounds.contains(b[$0]) }; continue }
            guard !b[max(0, from - 1)...min(n - 1, e + 1)].contains(where: gone.contains) else { continue }
            // What came of these two halves.
            let made = zip(new, made).filter { $0.1.start >= said[s].start && $0.1.start <= said[z].start }.map(\.0)
            func count(_ w: String, _ all: some Sequence<String>) -> Int { all.reduce(0) { $0 + ($1 == w ? 1 : 0) } }
            let old = b[s..<from], next = b[e...z]
            // What an earlier "no" took back is no business of this one.
            let less = (max(s, first)..<from).filter { !sounds.contains(b[$0]) && count(b[$0], made) < count(b[$0], old) + count(b[$0], next) }
            guard !less.isEmpty else { continue }
            let lost = less.filter { !made.contains(b[$0]) }
            if stays(said, b, s, from, e, z, made, less, lost, cue: Array(b[from..<e]), all: b[from..<e].allSatisfy { !cues.contains($0) || made.contains($0) } && b[s...z].count { cues.contains($0) } == made.count { cues.contains($0) }) { out += less + (e...z).filter { !sounds.contains(b[$0]) && count(b[$0], made) < count(b[$0], old) + count(b[$0], next) } }
        }
        // "We should, um, we should cancel it, no, change it.": a start said twice was a slip all the same.
        let left = Set(made.map(\.start)), at = b.indices.filter { !["um", "uh", "er", "erm", "uhm", "umm", "hmm", "ah"].contains(b[$0]) }
        var twice: Set<Int> = []
        for m in 2...4 where at.count >= 2 * m {
            for i in 0...(at.count - 2 * m) where !left.contains(said[at[i]].start) && (0..<m).allSatisfy({ b[at[i + $0]] == b[at[i + m + $0]] && !left.contains(said[at[i + $0]].start) && left.contains(said[at[i + m + $0]].start) }) { twice.formUnion(at[i..<(i + m)]) }
        }
        return out.filter { !twice.contains($0) }
    }

    private static let telling = set("leave keep hold ignore wait forget scrap cancel skip stop nevermind"), objects = set("some it me him her them us this that these those the a an my your our his their off out up on for with if until till first everyone everybody anyone anybody someone nobody i i'm i'll we we're they they're he he's she she's there there's")
    private static let infinitive = set("want wants wanted need needs needed going have has had like love hate try trying tried plan planning plans hope hoping about decided able ready remember forget forgot tell told ask asked how when where time supposed prefer start started him her them us you me")
    private static let moving = set("move change changed moved send forward push shift switch postpone bring take add put mail email post submit ship pushed sent go went drive walk back")
    /// Whether an order of its own begins here: "don't send it yet", "leave it", "hold off", "ask Dad first".
    private static func orders(_ said: [Word], _ b: [String], _ e: Int, _ z: Int) -> Bool {
        let y = b[e], next = e < z ? b[e + 1] : ""
        if ["don't", "never", "let's", "let"].contains(y) || y == "do" && next == "not" { return true }
        if telling.contains(y) { return e == z || Repair.mark(said[e]) != nil || objects.contains(next) || y == "keep" && next.hasSuffix("ing") }
        return e < z && Repair.mark(said[e]) == nil && (objects.contains(next) || Polish.isNameLike(said[e + 1].text) && !Polish.isPlan(next) && !Polish.isNameLike(said[e].text)) && !Polish.isFunctionWord(y) && !Polish.isPlan(y) && !Polish.isName(said[e].text) && Kinds.isDoing(y)
    }
    /// Behind these an order can stand: "please call me", "you should ask her".
    private static let before = set("please and or but then just also so i you we they he she who can could will would shall should may might must do does did not never always still now first maybe help helps let make makes made go come him her them us me it everyone everybody people if when okay ok yes no well")
    /// "Send the invoice to don't send it yet": the order stands where a person, a place or a day was.
    private static func spliced(_ said: [Word], _ b: [String], _ s: Int, _ c: Int, _ e: Int, _ z: Int, _ made: [String], _ words: [Word]) -> Bool {
        var v = e; while v < z, ["please", "just", "maybe", "then", "you", "know", "what"].contains(b[v]) { v += 1 }
        // "Actually, hold off.", "no, wait for me": here "hold" and "wait" are the order.
        let waits = ["hold", "wait"].contains(b[e - 1]) && Repair.mark(said[e - 1]) == nil && ["off", "for", "until", "till", "here", "there"].contains(b[e])
        if waits { v = e - 1 }
        guard waits || orders(said, b, v, z) else { return false }
        for j in made.indices.dropFirst() where (min(e, v)...max(e, v)).contains(where: { b[$0] == made[j] }) {
            let x = made[j - 1]; guard Repair.mark(words[j - 1]) == nil, !x.hasSuffix("ly"), !x.contains("'") else { continue }
            if !(x == "to" || leading.contains(x) || ["the", "a", "an", "my", "your", "our", "his", "her", "their", "want", "wanted", "need", "like", "love", "have", "got", "get", "take", "buy", "order", "use"].contains(x)) {
                // "We want coffee, no, get some tea."
                if before.contains(x), !(["i", "we", "they", "you"].contains(x) && zip(b[s..<c], b[s..<c].dropFirst()).contains { $0 == x && ["want", "need", "like", "love", "have"].contains($1) }) { continue }
                let y = b[v], next = v < z ? b[v + 1] : ""
                guard ["don't", "let's"].contains(y) || !y.hasSuffix("ed"), !y.hasSuffix("s") || y.hasSuffix("ss") || y == "let's", !Kinds.colours.contains(y), telling.contains(y) || ["don't", "never", "let's", "let"].contains(y) || !objects.contains(next) || objects.contains(next) && !Tidy.places.contains(next) && !["off", "out", "up", "till", "until", "first", "if", "for", "with", "on"].contains(next) else { continue }
            }
            guard let k = (s..<(c - 1)).last(where: { b[$0] == x }), !zip(b[s...z], b[s...z].dropFirst()).contains(where: { $0 == x && $1 == made[j] }) else { continue }
            // "I want to call Anna, no, text her."
            if x == "to", Kinds.isDoing(b[k + 1]), !Polish.isPlan(b[k + 1]), !Polish.isNameLike(said[k + 1].text), k > s, infinitive.contains(b[k - 1]) || !b[s..<k].contains(where: moving.contains) { continue }
            return true
        }
        return false
    }
    /// "Cancel [the flight to Rome. Actually, no, keep] it.": "Keep the flight" would no longer say which.
    private static func which(_ said: [Word], _ b: [String], _ s: Int, _ c: Int, _ e: Int, _ z: Int, _ made: [String]) -> Bool {
        var v = e; while v < z, ["please", "just", "then", "maybe"].contains(b[v]) { v += 1 }
        // "Make the header smaller, no, remove it.": not "remove the header smaller".
        if ["make", "get", "keep", "turn", "paint", "leave", "set", "cut", "color", "colour"].contains(b[s]), c - s > 3, v < z, ["it", "them"].contains(b[v + 1]), b[s] != b[v], made.contains(b[v]), made.contains(b[c - 1]), !made.contains(b[v + 1]), !Polish.isFunctionWord(b[c - 2]), !Polish.isFunctionWord(b[c - 1]) { return true }
        guard v < z, ["it", "them", "him", "her", "that", "those"].contains(b[v + 1]), !Polish.isFunctionWord(b[v]), b[(v + 2)..<max(v + 2, z + 1)].allSatisfy({ ["instead", "please", "too", "now", "on", "off", "up", "out", "down", "back", "away", "in", "for", "then", "okay", "thanks"].contains($0) }) else { return false }
        guard let j = made.firstIndex(of: b[v]), j + 1 < made.count, made[j + 1] != b[v + 1] else { return false }
        // "Put Karen on the list, no, take her off.": a name says who.
        if ["him", "her"].contains(b[v + 1]), let k = (s..<c).first(where: { b[$0] == made[j + 1] }), Polish.isName(said[k].text) || k > s && Polish.isNameLike(said[k].text) { return false }
        return (s + 1..<c).contains { !Polish.isFunctionWord(b[$0]) && !made.contains(b[$0]) && !b[(s + 1)..<$0].allSatisfy(Polish.isFunctionWord) }
    }

    private static let dets = set("the a an my our your his her their some"), preps = set("to at on in with for from by"), begun = set("i'm we're he's she's they're you're it's that's there's i'll we'll i've let's because")
    private static let untold = set("yesterday tomorrow today tonight every each both very before after until during"), units = set("minutes hours days weeks months years seconds")
    /// The two halves were put together, but the words where they meet cannot stand next to each other. Then what was said is better than what came of it.
    private static func clashes(_ said: [Word], _ b: [String], _ s: Int, _ c: Int, _ e: Int, _ z: Int, _ made: [Word]) -> Bool {
        var place: [Double: Int] = [:]; for k in s...z { place[Double(said[k].start)] = k }
        let w = made.compactMap { m in place[Double(m.start)].map { (at: $0, word: Polish.bare(m.text).replacingOccurrences(of: "’", with: "'"), mark: Repair.mark(m)) } }
        guard w.count > 1, w.contains(where: { $0.at < c }), w.contains(where: { $0.at >= e }), Set(w.map(\.at)).count == w.count, !w.contains(where: { $0.at >= c && $0.at < e && !preps.contains($0.word) }) else { return false }
        // The "on" of "no, on Monday" belongs to the day, not to "hold on".
        let e = e > c + 1 && preps.contains(b[e - 1]) && !["hold", "hang"].contains(b[e - 2]) && Repair.mark(said[e - 1]) == nil ? e - 1 : e
        let left = Set(w.map(\.at)), y = b[e], gone = (s..<c).filter { !left.contains($0) && !sounds.contains(b[$0]) }
        func prep(_ k: Int) -> Bool { (preps.contains(b[k]) || Tidy.places.contains(b[k]) || ["above", "below", "under", "over", "behind", "near", "beside", "inside", "outside", "around", "against", "between"].contains(b[k])) && !(b[k] == "to" && y != "to" && k + 1 < c && !Polish.isPlan(b[k + 1]) && !Polish.isNameLike(said[k + 1].text) && Kinds.isDoing(b[k + 1])) }
        func content(_ k: Int) -> Bool { !Polish.isFunctionWord(b[k]) && !sounds.contains(b[k]) }
        for i in 1..<w.count where w[i].at != w[i - 1].at + 1 {
            let x = w[i - 1], n = w[i], next = i + 1 < w.count ? w[i + 1].word : "", was = x.at + 1 < c ? b[x.at + 1] : ""
            if x.at < c, n.at >= e {
                // "Send the soup, two."
                if x.mark == ",", Polish.isNumber(n.word), i == w.count - 1, b[e] == "make", x.at == c - 1 { return true }
                guard x.mark == nil else { continue }
                // "the some bread", "the that's wrong", "more the blue one"
                if dets.contains(x.word) && x.word != "her" || x.word == "more", dets.contains(n.word) || preps.contains(n.word) || begun.contains(n.word) || ["just", "because", "only"].contains(n.word) || x.word == "more" && Polish.isNumber(n.word) { return true }
                // "Meet me at the five."
                if dets.contains(x.word), Polish.isNumber(n.word), i == w.count - 1, was != "", !Polish.isNumber(was), !Polish.isPlan(was), n.word.allSatisfy(\.isLetter), !["first", "second", "third", "fourth", "fifth"].contains(n.word), !n.word.hasSuffix("th") { return true }
                // "Remind me to let's wait", "She lives in because it's late"
                if begun.contains(n.word), n.word != "i'll", preps.contains(x.word) || begun.contains(x.word) { return true }
                // "I'm the green door", "I'm take the bus"
                if begun.contains(x.word), x.word != "let's", !x.word.hasSuffix("'ll"), x.word != "because", was.hasSuffix("ing"), dets.contains(n.word) || n.word == "to" || objects.contains(next) && Kinds.isDoing(n.word) && !n.word.hasSuffix("ing") { return true }
                // "I think it's use the old one", "We're call Sam first"
                if begun.contains(x.word), x.word != "let's", !x.word.hasSuffix("'ll"), x.word != "because", !["i've", "that's"].contains(x.word), !n.word.hasSuffix("ing"), !n.word.hasSuffix("ed"), !Polish.isFunctionWord(n.word), !Polish.isNameLike(said[n.at].text), Kinds.isDoing(n.word), n.word == "stop" || dets.contains(next) || ["it", "me", "him", "them", "us"].contains(next) || i + 1 < w.count && Polish.isNameLike(said[w[i + 1].at].text) { return true }
                // "the red just water", "the two of them"
                if x.at > s, dets.contains(b[x.at - 1]), content(x.at), was != "", !Polish.isFunctionWord(was), ["just", "only"].contains(n.word) || Polish.isNumber(n.word) && next == "of" { return true }
                if dets.contains(x.word), Polish.isNumber(n.word), next == "of", n.word.allSatisfy(\.isLetter), !Repair.isOrdinal([n.word]) { return true }
                // "My flight that's wrong at noon"
                if begun.contains(n.word), n.word != "because", content(x.at), w[w.count - 1].at < c { return true }
                // "Buy milk and [eggs, no,] use the old one"
                if x.word == "and", was != "", !Kinds.isDoing(was), !Polish.isFunctionWord(was), dets.contains(next), !Polish.isFunctionWord(n.word), Kinds.isDoing(n.word) { return true }
                // "I'll show me the map"
                if ["me", "us"].contains(next), ["i'll", "let's", "we'll", "to"].contains(x.word), x.word != "to" || i > 1 && b[s..<c].contains(next) { return true }
                // "in the kitchen and [, no,] just the hallway"
                if x.word == "and", ["just", "only"].contains(n.word), dets.contains(next) { return true }
                // "Can you some bread", "Can you just water"
                if x.word == "you", Kinds.isDoing(was), dets.contains(n.word) || n.word == "just" && (!Kinds.isDoing(next) || i + 2 >= w.count) { return true }
                // "Buy milk [and] the green door"
                if was == "and", content(x.at), dets.contains(n.word) { return true }
                let named = Polish.isNameLike(said[n.at].text) && !Polish.isPlan(n.word) && (was == "" || !Polish.isNameLike(said[x.at + 1].text)), last = i == w.count - 1, later = i + 2 < w.count ? w[i + 2] : nil
                if was != "", dets.contains(x.word), x.word != "her" {
                    // "to the Kevin", "a tomorrow morning", "the before lunch", "a outside", "the every day"
                    if named && (last || w[i + 1].at >= e || Polish.isFunctionWord(next)) || untold.contains(n.word) || ["outside", "inside", "upstairs", "downstairs"].contains(n.word) && (last || Polish.isFunctionWord(next)) { return true }
                    // "to the two hours", "to the eight thirty"
                    if Polish.isNumber(n.word), !Polish.isNumber(was), units.contains(next) || Polish.isNumber(next) && i == w.count - 2 && !Polish.isPlan(was) { return true }
                    // "We should paint the green."
                    if last, Kinds.colours.contains(n.word), !b[s..<c].contains(where: Kinds.colours.contains) { return true }
                }
                // "about by Thursday", "for before lunch", "to every day", "at very slowly"
                if preps.contains(x.word) || ["about", "above", "than"].contains(x.word) {
                    if ["by", "before", "after", "at", "on", "in", "for", "to", "with", "until", "till", "during"].contains(n.word), !preps.contains(was) { return true }
                    if n.word == "under", !Polish.isNumber(next), x.word != "from" { return true }
                    if n.word == "very" && next.hasSuffix("ly") || n.word == "every" && units.contains(next + "s") && !["for", "in", "from", "by"].contains(x.word) { return true }
                    if w[w.count - 1].word == "later", units.contains(w[w.count - 2].word) || units.contains(w[w.count - 2].word + "s"), w[w.count - 2].at >= e, !["for", "until"].contains(x.word) { return true }
                }
                // "Pick up every day at three", "We should paint a week later"
                if x.at > s || content(x.at), !preps.contains(x.word), dets.contains(was), x.at + 2 < c, !units.contains(b[x.at + 2]), !units.contains(b[x.at + 2] + "s"), !Polish.isPlan(b[x.at + 2]), !hours.contains(b[x.at + 2]), n.word == "every" && units.contains(next + "s") || n.word == "a" && units.contains(next + "s") && w[w.count - 1].word == "later" { return true }
                // "in eight thirty minutes"
                if Polish.isNumber(n.word), Polish.isNumber(next), let later, later.at < c, ["minutes", "hours", "days", "weeks", "copies", "people", "times", "pages"].contains(later.word), ["three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"].contains(n.word) { return true }
                // "wait the second one", "twice the front door", "twice two hours"
                if x.word == "twice" && (dets.contains(n.word) && n.word != "a" || Polish.isNumber(n.word)) || x.word == "wait" && dets.contains(n.word) && n.word != "a" { return true }
                // "Let me know if Kevin.", "if it tomorrow"
                if x.word == "if", last || Kinds.isDoing(n.word) && dets.contains(next) { return true }
                if x.word == "it", x.at > s, b[x.at - 1] == "if", named || untold.contains(n.word) || leading.contains(n.word) || Kinds.isDoing(n.word) && dets.contains(next) { return true }
                // "My sister by Thursday"
                if ["is", "are", "was", "were"].contains(was), untold.contains(n.word) || leading.contains(n.word) { return true }
                // "in 10 Kevin", "in ten before lunch", "in ten outside"
                if Polish.isNumber(x.word), was != "", !Polish.isFunctionWord(was), !Polish.isPlan(was), !Polish.isNumber(was), named || leading.contains(n.word) && !Polish.isPlan(x.word) || last && ["outside", "inside"].contains(n.word) { return true }
                // "We should Mark and Lisa."
                if named, Kinds.isDoing(was), !Polish.isNameLike(said[x.at + 1].text), !Polish.isName(was), ["should", "could", "would", "can", "will", "must", "you", "to", "i'll", "let's"].contains(x.word), !["to"].contains(x.word) || x.at > s && Kinds.isDoing(b[x.at - 1]) { return true }
                // "Take the first open the door."
                if Repair.isOrdinal([x.word]), x.at > s, dets.contains(b[x.at - 1]), was != "", !Polish.isFunctionWord(was), untold.contains(n.word) || Kinds.isDoing(n.word) && dets.contains(next) { return true }
                // "It costs at seven dollars"
                if preps.contains(n.word), Polish.isNumber(next), i + 2 < w.count, w[i + 2].at < c, !preps.contains(was), Polish.isNumber(was) { return true }
            }
            // "Move the green door [to] Friday"
            if x.at >= e, n.at < c, n.at > s, preps.contains(b[n.at - 1]), !left.contains(n.at - 1), !preps.contains(x.word), !dets.contains(x.word) { return true }
        }
        // "The password is blue horse, all lower [case, no,] blue house."
        if e < z, content(e), !Polish.isNumber(y), left.contains(e), !left.contains(c - 1), let k = (s + 1..<c).first(where: { b[$0] == y }), k + 1 < c, left.contains(k), left.contains(k + 1), content(k + 1), b[k + 1] != b[e + 1], said[k..<c].dropLast().contains(where: { Repair.mark($0) != nil }) { return true }
        // "The code is A four, all [caps, no,] B four."
        if e + 1 == z, !dets.contains(y), !preps.contains(y), !(Polish.isNumber(b[c - 1]) && Polish.isNumber(y)), !Polish.isFunctionWord(b[z]), left.contains(e), left.contains(z), !left.contains(c - 1), let k = (s + 2..<max(s + 2, c - 1)).first(where: { b[$0] == b[z] }), left.contains(k), left.contains(k - 1), !preps.contains(b[k - 1]), said[k..<c].dropLast().contains(where: { Repair.mark($0) != nil }) { return true }
        // "one with both with mushrooms and one with"
        if let l = w.last, l.at < c, preps.contains(l.word) || dets.contains(l.word) && l.word != "her", w.contains(where: { $0.at >= e }), !preps.contains(b[z]) { return true }
        guard e < z || preps.contains(y) else { return false }
        // "Remind me to call [Dad, no,] on Monday": whom?
        var run = c; while run > s, !left.contains(run - 1) { run -= 1 }
        let kept = Set(w.map(\.word))
        if preps.contains(y), !b[run..<c].contains(where: { Polish.isNumber($0) || ["week", "month", "year", "weekend", "day", "days", "weeks", "months", "morning", "afternoon", "evening", "night", "soon", "later"].contains($0) }), let k = (run..<c).first(where: { content($0) && $0 > s && !prep($0) && !kept.contains(b[$0]) && !Polish.isPlan(b[$0]) && !days.contains(b[$0]) && !hours.contains(b[$0]) }), !b[max(s, k - 3)..<k].contains(where: { !preps.contains($0) && leading.contains($0) || ["is", "are", "was", "were", "be", "go", "going", "come", "coming", "went"].contains($0) || begun.contains($0) }), !(max(s, k - 3)..<k).contains(where: prep), !b[k].hasSuffix("ly"), !leaving.contains(b[k]) { return true }
        // "Move the meeting on Monday"
        if ["on", "at"].contains(y), c - s > 3, b[c - 2] == "to", Polish.isPlan(b[c - 1]), !left.contains(c - 2), ["move", "moved", "push", "pushed", "shift", "change", "changed", "reschedule", "rescheduled", "postpone", "postponed", "moving"].contains(where: b[s..<c].contains) { return true }
        // "Tell Ben [I'm coming, no,] the blue one"
        if dets.contains(y), let k = (run..<c).first(where: { begun.contains(b[$0]) || subjects.contains(b[$0]) }), !kept.contains(b[k]), k > s, k + 1 < c, !b[e...z].contains(where: { begun.contains($0) || subjects.contains($0) }) { return true }
        // "Write a note about the [noise, no,] a letter."
        if ["a", "an"].contains(y), e + 1 == z, c - s > 5, ["the", "my", "our", "your"].contains(b[c - 2]), prep(c - 3), left.contains(c - 3), !left.contains(c - 1), (s..<(c - 4)).contains(where: { ["a", "an"].contains(b[$0]) && left.contains($0) && content($0 + 1) }) { return true }
        // "Paint the [wall] green, no, the blue one."
        if ["one", "ones"].contains(b[z]), z - e == 2, ["make", "paint", "keep", "turn", "color", "colour", "leave"].contains(b[s]), c - s > 3, dets.contains(b[c - 3]), gone.contains(c - 2), Kinds.colours.contains(b[c - 1]) || b[c - 1].hasSuffix("er") || !Kinds.isThing(b[c - 1]) { return true }
        return false
    }
    private static let rides = set("bus train car taxi cab plane ferry boat bike scooter subway metro tram van truck motorbike")
    private static let sites = set("office gym home school bank airport station store shop kitchen bedroom bathroom garage garden park zoo library hospital clinic hotel restaurant cafe church beach pool museum theater cinema mall market pharmacy warehouse basement attic lobby yard studio factory farm fridge freezer oven")
    private static func stays(_ said: [Word], _ b: [String], _ s: Int, _ c: Int, _ e: Int, _ z: Int, _ made: [String], _ less: [Int], _ lost: [Int], cue: [String], all: Bool) -> Bool {
        // "[Pick] up the kids at three, actually pick them up from the library": the word that takes it back is still there.
        if all, less.contains(where: { k in b[s..<c].count { $0 == b[k] } == 1 && !b[(k + 1)..<max(k + 1, min(c, k + 5))].contains { b[s...k].contains($0) } }) { return true }
        let whomGone = e < z && b[e] != "make" && Repair.mark(said[e]) == nil && whose.union(["it"]).contains(b[e + 1]) && !made.contains(b[e + 1])
        // "Pay Rick fifty dollars, [actually pay him] sixty": both sums would stand side by side.
        if whomGone, lost.isEmpty, less.isEmpty || less.allSatisfy({ b[$0] == b[e] }), b[s..<c].contains(b[e]), said[c - 1].text.last == ",", z - e > 1 { return true }
        // "Invite Jo to [dinner, actually] invite her sister": two ends that never belonged together.
        if b[s] == b[e] || Kinds.isDoing(b[e]) && !Polish.isNameLike(said[e].text) && b[s..<c].contains(b[e]), !Polish.isPlan(b[e]), zip(made, made.dropFirst()).contains(where: { x, y in y == b[e] && (leading.contains(x) || ["the", "a", "an", "my", "your", "our"].contains(x)) && !(s..<z).contains { b[$0] == x && b[$0 + 1] == y } }) { return true }
        // "Give me two of the apples, the green ones, no, three of the red ones": what is left of the apples, nobody knows.
        if ["one", "ones"].contains(b[c - 1]), e + 2 < z, b[e + 1] == "of", b[s..<c].contains("of") { return true }
        // "Reserve a table for four at seven. Actually, make it five people.": nobody comes at five people.
        if made.count > 2, let j = made.indices.dropLast(2).first(where: { made[$0] == "at" && Polish.isNumber(made[$0 + 1]) && !Polish.isNumber(made[$0 + 2]) && (made[$0 + 2] == "people" || made[$0 + 2].count > 3 && made[$0 + 2].hasSuffix("s") && !Polish.isFunctionWord(made[$0 + 2]) && !Polish.isPlan(made[$0 + 2])) }), (e..<z).contains(where: { b[$0] == made[j + 1] && b[$0 + 1] == made[j + 2] && Repair.mark(said[$0]) == nil }), !b[s..<c].contains(made[j + 2]) { return true }
        // "Send the draft [to Anna], no, the final version.": it still goes to Anna.
        if e < z, ["the", "a", "an", "my", "our", "your", "his", "her", "their", "some"].contains(b[e]), c - s > 3, ["to", "for", "with"].contains(b[c - 2]), Polish.isNameLike(said[c - 1].text), !Polish.isPlan(b[c - 1]), !made.contains(b[c - 1]), !made.contains(b[c - 2]), b[s..<(c - 2)].contains(where: { !Polish.isFunctionWord($0) && !made.contains($0) }) { return true }
        // "Send a gift to Omar, no, some flowers."
        if e < z, ["a", "an", "some"].contains(b[e]), c - s > 4, ["to", "for", "with"].contains(b[c - 2]), Polish.isNameLike(said[c - 1].text), !Polish.isPlan(b[c - 1]), !made.contains(b[c - 1]), ["a", "an", "some"].contains(b[c - 4]), made.contains(b[c - 3]) { return true }
        // "Order pizza for the team, no, sushi.": not "for the sushi".
        if e == z, c - s > 4, ["the", "my", "our", "your", "his", "her", "their", "a", "an"].contains(b[c - 2]), leading.contains(b[c - 3]) || b[c - 3] == "to", made.contains(b[c - 2]), !made.contains(b[c - 1]), !Polish.isFunctionWord(b[c - 4]), !Polish.isPlan(b[c - 4]), !Polish.isNumber(b[c - 4]), !Polish.isNameLike(said[c - 4].text), ["some", "and", "or", "more"].contains(b[c - 5]) || !Polish.isFunctionWord(b[c - 5]) && Kinds.isDoing(b[c - 5]), !sites.contains(b[e]), !Polish.isPlan(b[e]), !Polish.isNameLike(said[e].text), !days.contains(b[e]), !hours.contains(b[e]) { return true }
        if e + 1 == z || e + 2 < z && b[e + 2] == "of", c - s > 4, ["the", "my", "our", "your", "his", "her", "their", "a", "an"].contains(b[c - 2]), leading.contains(b[c - 3]) || b[c - 3] == "to", !Polish.isFunctionWord(b[c - 4]), !Polish.isPlan(b[c - 4]), !Polish.isPlan(b[z]), !sites.contains(b[z]) {
            // "Order a pizza for the team, no, a cake.", "Order pizza for the team, no, some sushi."
            if ["a", "an", "some"].contains(b[e]), !["a", "an", "some"].contains(b[c - 2]), ["a", "an", "some"].contains(b[c - 5]) || b[e] == "some" && Kinds.isDoing(b[c - 5]), made.contains(b[c - 4]), !made.contains(b[c - 1]) { return true }
            // "Take the train to the city, no, the bus."
            if rides.contains(b[z]), rides.contains(b[c - 4]), !rides.contains(b[c - 1]), made.contains(b[c - 4]) { return true }
            // "Order the pizza [for the team], no, the pasta."
            if ["the", "my", "our"].contains(b[e]), ["for", "to", "with"].contains(b[c - 3]), ["the", "my", "our"].contains(b[c - 5]), Kinds.isDoing(b[s]), !made.contains(b[c - 4]), !made.contains(b[c - 1]), !made.contains(b[c - 3]) { return true }
        }
        // "Start with the intro, then the demo, sorry, the demo first, then the intro."
        if b[e...z].contains("first"), b[e...z].contains("then"), b[s..<c].contains("then") { return true }
        // "Set an alarm for [six], sorry, two alarms": the number says how many, not when.
        if e < z, Polish.isNumber(b[e]), let k = less.first(where: { $0 > s && Polish.isNumber(b[$0]) && clock.union(["for"]).contains(b[$0 - 1]) }), b[s..<k].contains(where: { $0.count > 3 && $0 != b[e + 1] && made.contains($0) && Repair.stem($0) == Repair.stem(b[e + 1]) }) { return true }
        guard let cut = lost.first else { return false }
        // "Read the kids a story [at eight], actually read them two": two stories, not two o'clock.
        if whomGone, e + 2 <= z, Polish.isNumber(b[e + 2]), less.contains(where: { $0 > s && clock.contains(b[$0 - 1]) && Polish.isPlan(b[$0]) }) { return true }
        // "Cut the cake [at three], sorry, cut it into eight pieces"
        if whomGone, lost.contains(where: { $0 > s && b[$0 - 1] == "at" && Polish.isPlan(b[$0]) }), !(e...z).contains(where: { Polish.isPlan(b[$0]) && ($0 == z || !Polish.isNumber(b[$0]) || Repair.mark(said[$0]) != nil || Polish.isPlan(b[$0 + 1]) || Polish.isFunctionWord(b[$0 + 1])) }) { return true }
        if whomGone, z > e + 1 {
            let tail = b[(e + 2)...z], plain = lost.filter { !Polish.isFunctionWord(b[$0]) }, timed = plain.contains { Polish.isPlan(b[$0]) || days.contains(b[$0]) || hours.contains(b[$0]) }
            // "Leave the package [with Tina], actually leave it at six", "Get gas on the way [home], actually get it tomorrow": when is not where.
            if !plain.isEmpty, !timed, tail.allSatisfy({ Polish.isPlan($0) || days.contains($0) || hours.contains($0) || Polish.isFunctionWord($0) }), tail.contains(where: { $0 != "now" && (Polish.isPlan($0) || days.contains($0) || hours.contains($0)) }), !Polish.isNumber(b[e + 2]), !["for", "to"].contains(tail.first!) || Polish.isMonthOrDay(tail.last!) { return true }
            // "Paint the door [green], actually paint it before Sunday"
            if let k = lost.first, k > s, leading.contains(tail.first!), !leading.contains(b[k]), !Polish.isFunctionWord(b[k - 1]), !Polish.isPlan(b[k]), !days.contains(b[k]), !["the", "a", "an", "my", "your", "our", "home", "here", "there"].contains(b[k]) { return true }
        }
        // "Send Amir [the invoice, actually send it] to Lucy": nobody would know what.
        if whomGone, b[e + 1] == "it", let k = lost.last(where: { !name($0) && $0 > s && ["the", "my", "our", "your", "a", "an", "his", "her", "their", "this", "that"].contains(b[$0 - 1]) }), !b[s..<k].enumerated().contains(where: { $0.offset > 0 && !Polish.isFunctionWord($0.element) && !name(s + $0.offset) && made.contains($0.element) && $0.element != b[e] }) { return true }
        // "Tell Mom I'll be [late, actually tell her] not to wait"
        if b[s..<cut].contains(b[e]), !made.contains(b[e + 1 > z ? e : e + 1]), people.contains(b[min(z, e + 1)]), let p = b[s..<cut].lastIndex(of: b[e]), b[(p + 1)..<cut].contains(where: { subjects.contains($0.prefix { $0 != "'" }.description) }) { return true }
        // "Invite [Priya,] sorry, and also Marco"
        if joins.contains(b[e]), lost.contains(where: { !Polish.isFunctionWord(b[$0]) }) { return true }
        // "Give the keys to [Omar, actually give him] the spare ones"
        if ["him", "her"].contains(b[min(z, e + 1)]), !made.contains(b[min(z, e + 1)]), lost.contains(where: name), !(e...z).contains(where: { name($0) && !b[s..<c].contains(b[$0]) }) { return true }
        func name(_ k: Int) -> Bool { !Polish.isPlan(b[k]) && (k > s && Polish.isNameLike(said[k].text) || Polish.isName(said[k].text)) }
        // Who is meant: "actually I'll see her sooner", but not "I mean almond milk, if they have it".
        let near = e..<((e...z).first { Repair.mark(said[$0]) != nil || $0 > e && ["if", "when", "because", "and", "that", "so"].contains(b[$0]) }.map { $0 + 1 } ?? z + 1)
        let whom = near.contains { k in (people.contains(b[k]) && k < e + 2 || whose.contains(b[k])) && !b[s..<c].contains { $0 == b[k] || $0.hasPrefix(b[k] + "'") } }
        // "for two hours, I mean overnight", "on the weekend, no, after work", "Move it to Tuesday, actually keep it where it is": one for the other, or nothing at all.
        let like = near.count == 1 || leading.contains(b[e]) || leaving.contains(b[e]) || ["a", "an", "the"].contains(b[e]) && !b[near].contains { ["is", "are", "was", "were", "has", "have", "will", "can"].contains($0) } || b[e] == "let's" && e < z && leaving.contains(b[e + 1])
        for k in lost {
            let w = b[k], kind = Polish.kind(w)
            // "Pay Rick fifty dollars, actually pay him next week": that is no other sum.
            let counts = k > s && k + 1 < c && !clock.contains(b[k - 1]) && Repair.mark(said[k]) == nil && !Polish.isFunctionWord(b[k + 1]) && !Polish.isPlan(b[k + 1])
            // "for three, for four, sorry": what takes its place may stand in front of the "sorry".
            func has(_ fits: (Int) -> Bool) -> Bool { like || (e...z).contains { !(meals.contains(b[$0]) && b[s..<c].contains(b[$0])) && fits($0) } || (k + 1..<c).contains { b[$0] != w && made.contains(b[$0]) && fits($0) } }
            if ["now", "later", "first", "second", "third"].contains(w) || w == "one" && !(k > s && clock.contains(b[k - 1])) { continue }
            if days.contains(w) || kind == .day || kind == .month { if !has({ days.contains(b[$0]) || hours.contains(b[$0]) || [.day, .month].contains(Polish.kind(b[$0])) || Polish.kind(b[$0]) == .dayPart || Polish.kind(b[$0]) == .number && !($0 > e && ["at", "by"].contains(b[$0 - 1]) && whomGone) }) { return true } }
            else if (kind == .dayPart || kind == .clock || hours.contains(w)) && !(meals.contains(w) && k > s && b[k - 1] == "to") { if !has({ Polish.isPlan(b[$0]) || days.contains(b[$0]) }) { return true } }
            else if kind == .number { if k == s || counts && (name(k - 1) || (e...z).contains { whose.contains(b[$0]) }) || Polish.isFunctionWord(b[k - 1]) || Polish.isPlan(b[k - 1]), !has({ (counts ? Polish.isNumber(b[$0]) : Polish.isPlan(b[$0])) || k > s && !clock.contains(b[k - 1]) && b[k - 1] != "the" && (amounts.contains(b[$0]) || !leading.contains(b[k - 1]) && ["a", "an"].contains(b[$0])) }) { return true } }
            // "I'll see [Maria] on Friday, actually I'll see her sooner": nobody would know who.
            else if name(k) || k > s && near.count < 5 && ["the", "my", "our", "your", "his", "her"].contains(b[k - 1]) && Kinds.isThing(w) {
                if whom, !(s..<c).contains(where: { name($0) && made.contains(b[$0]) }), made.contains(where: people.contains), !(e...z).contains(where: { name($0) && !b[s..<c].contains(b[$0]) }) { return true }
            }
        }
        return false
    }

    /// "Pay Rick fifty dollars, actually pay him sixty.", "Show Ken the blue version, I mean show him the green one.": where the new thing takes the old one's place.
    private static func whatFor(_ words: [Word], _ b: [String], _ v: Int, _ from: Int, _ r: Int, _ z: Int) -> Int? {
        let det = set("the a an my our your his her their this that these those some")
        // Whom: a name, or "the kids".
        let q = det.contains(b[v + 1]) ? v + 3 : v + 2
        guard q < from, q == v + 3 ? !Polish.isFunctionWord(b[v + 2]) : Polish.isNameLike(words[v + 1].text), !words[v..<(from - 1)].contains(where: { Repair.mark($0) != nil }) else { return nil }
        let old = b[q..<from], new = b[r...z]
        guard old.count <= 4, new.count <= 4, !(old + new).contains(where: { leading.contains($0) || ["and", "or", "that", "about", "not", "i'm", "of", "it"].contains($0) || Polish.isFunctionWord($0) && !det.contains($0) && !Polish.isNumber($0) && $0 != "one" }) else { return nil }
        let x = old.first!, y = new.first!
        // "Text Mia the address, actually text her the address and …": the same thing said twice is something else.
        guard !old.elementsEqual(new) else { return nil }
        return Polish.isNumber(x) && Polish.isNumber(y) || det.contains(x) && det.contains(y) && old.count > 1 && new.count > 1 || old.count == 1 && new.count == 1 && Kinds.isThing(x) && Kinds.isThing(y) && !Polish.isPlan(x) && !Polish.isPlan(y) ? q : nil
    }

    /// "to the lawyer, no, Kevin": nobody says "to the Kevin".
    static func bareName(_ said: [Word], _ made: [Word]) -> [Word] {
        guard made.count < said.count, made.count > 2 else { return made }
        // "against the wall, no, under the window": not "against under the window".
        for i in 1..<(made.count - 1) where wheres.contains(Polish.bare(made[i].text)) && wheres.contains(Polish.bare(made[i + 1].text)) && Repair.mark(made[i]) == nil {
            guard let x = said.firstIndex(where: { $0.start == made[i].start }), let n = said.firstIndex(where: { $0.start == made[i + 1].start }), n > x + 3, dets.contains(Polish.bare(said[x + 1].text)), said[(x + 1)..<n].contains(where: { cues.contains(Polish.bare($0.text)) }) else { continue }
            var out = made; out.remove(at: i); return out
        }
        for i in 1..<(made.count - 1) where ["the", "a", "an", "my", "our", "your", "his", "their"].contains(Polish.bare(made[i].text)) && Repair.mark(made[i]) == nil {
            guard whom.contains(Polish.bare(made[i - 1].text)), Polish.isNameLike(made[i + 1].text), !Polish.isPlan(Polish.bare(made[i + 1].text)),
                  let x = said.firstIndex(where: { $0.start == made[i].start }), let n = said.firstIndex(where: { $0.start == made[i + 1].start }), n > x + 2, !Polish.isNameLike(said[x + 1].text), !Polish.isFunctionWord(Polish.bare(said[x + 1].text)), said[(x + 1)..<n].contains(where: { cues.contains(Polish.bare($0.text)) }) else { continue }
            // "to the Manchester office", but not "to the Kevin".
            if i + 2 < made.count, Repair.mark(made[i + 1]) == nil, !Polish.isFunctionWord(Polish.bare(made[i + 2].text)), !Polish.isPlan(Polish.bare(made[i + 2].text)), !days.contains(Polish.bare(made[i + 2].text)) { continue }
            var out = made; out.remove(at: i); return out
        }
        return made
    }
    private static let wheres = set("against onto off towards toward across along past into under behind beside between below above around through inside outside beneath underneath opposite over near on in at by next"), whom = set("to with for from by tell ask call text email invite remind give pay thank meet send show see visit message phone")
    /// "about the game on Friday, actually tonight": nobody says "on tonight".
    static func bareDay(_ said: [Word], _ made: [Word]) -> [Word] {
        guard made.count < said.count else { return made }
        func pair(_ w: [Word], _ k: Int) -> Bool { ["on", "at", "in"].contains(Polish.bare(w[k].text)) && ["today", "tonight", "tomorrow", "yesterday", "now", "next", "every"].contains(Polish.bare(w[k + 1].text)) && Repair.mark(w[k]) == nil }
        func many(_ w: [Word]) -> [Int] { w.indices.dropLast().filter { pair(w, $0) } }
        let new = many(made); guard !new.isEmpty, new.count > many(said).count else { return made }
        let old = many(said).map { Polish.bare(said[$0 + 1].text) }
        var out = made
        for k in new.reversed() where k > 0 && !old.contains(Polish.bare(made[k + 1].text)) { out.remove(at: k) }
        return out
    }

    private static let thinks = set("think thinking thought hope hoping hoped guess guessed believe believed feel felt say says said saying suppose mean meant figure figured assume assumed bet wish sure told")
    private static let does = set("is are was were isn't aren't wasn't weren't has have had hasn't haven't hadn't will would can could should might may must won't wouldn't can't cannot couldn't shouldn't does do did doesn't don't didn't say want look need love know take cost work agree seem feel think keep make come go help sound start open close sell run smell taste quit quits keeps became stopped passed ended moved happens works moves lives thinks goes does matters belongs depends reminds makes keeps covers includes leaks dies misses comes helps hurts starts finishes ends expires arrives leaves drives lets gets gives takes tells asks uses plays reads shows fits holds feels changes calls wakes sits stands stays speaks teaches brings hates enjoys always usually often")
    private static let between = set("really just still also never always already actually probably even now only")
    /// "I like the design, the design is clean.", "I spoke to Kim, Kim said it's fine.": one sentence ends on what the next one is about.
    /// Not "I think the design, the design is clean.", which was only begun twice.
    static func bothStand(_ said: [Word]) -> [Int] {
        let at = said.indices.filter { !["um", "uh", "er", "erm", "uhm", "umm", "hmm"].contains(Polish.bare(said[$0].text)) }, words = at.map { said[$0] }
        let b = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }, n = b.count, dets = set("the a an my our your his her their this that these those")
        var out: [Int] = [], s = 0
        for e in 2..<max(2, n - 1) {
            if Repair.ends(words[e - 2]) { s = e - 1 }
            guard words[e - 1].text.last == ",", !Polish.isFunctionWord(b[e - 1]) || ["one", "ones"].contains(b[e - 1]), !subjects.contains(String(b[e - 1].prefix { $0 != "'" })) else { continue }
            for m in 1...4 where e - m - s >= 2 && e + m < n && b[(e - m)..<e].elementsEqual(b[e..<(e + m)]) {
                let i = e - m
                guard m == 1 || dets.contains(b[i]), !words[i..<(e - 1)].contains(where: { Repair.mark($0) != nil }), Repair.mark(words[i - 1]) == nil, Repair.mark(words[e + m - 1]) == nil else { continue }
                // Whoever, and what they do: "I like", "we talked to", "I'm at".
                var q = i; while q > s, i - q < 7, Repair.mark(words[q - 1]) == nil { q -= 1 }
                while q < i, ["and", "but", "so", "because", "well", "yeah", "then"].contains(b[q]) { q += 1 }
                let front = b[q..<i], of = leading.contains(b[i - 1]) || ["of", "than"].contains(b[i - 1])
                guard front.count >= 2, subjects.contains(String(front.first!.prefix { $0 != "'" })), !front.contains(where: thinks.contains), !["because", "cause", "cuz", "since", "that", "if", "when", "while", "where", "before", "after", "until", "once", "and", "but", "so", "or", "as", "how", "why", "what", "whether", "though", "although", "unless"].contains(b[i - 1]), !Polish.isFunctionWord(b[i - 1]) || of || front.contains("have") || ["is", "are", "was", "were", "got", "had"].contains(b[i - 1]) else { continue }
                var v = e + m; if between.contains(b[v]), v + 1 < n { v += 1 }
                guard does.contains(b[v]) || does.contains(String(b[v].dropLast())) && b[v].hasSuffix("s") || Tidy.pasts.contains(b[v]) || b[v].hasSuffix("ed"), v + 1 < n || !does.contains(b[v]) else { continue }
                out += at[i..<(e + m)]; break
            }
        }
        return out
    }

    private static let parts = set("up off out down back in over away on")
    /// "Pick up the kids at three, sorry, pick them up at four.", "Tell the team we ship on Friday, wait, tell them we ship on Monday.":
    /// the same thing to do with the same person or thing, and only a day, a time or a number is new.
    static func otherTime(_ words: [Word]) -> [Word] {
        let b = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }, n = b.count
        guard n > 6 else { return words }
        func ends(_ k: Int) -> Bool { Repair.ends(words[k]) }
        for e in 4..<(n - 2) where ["it", "them", "him", "her"].contains(b[e + 1]) && cues.contains(b[e - 1]) && !Polish.isFunctionWord(b[e]) {
            var from = e - 1; while from > 0, around.contains(b[from - 1]), !ends(from - 1) { from -= 1 }
            guard from > 2, Repair.mark(words[from - 1]) != nil, !words[from..<e].contains(where: \.kept) else { continue }
            var s = from - 1; while s > 0, !ends(s - 1) { s -= 1 }
            guard let v = (s..<from).last(where: { b[$0] == b[e] }) else { continue }
            let part = e + 2 < n && Repair.mark(words[e + 1]) == nil && parts.contains(b[e + 2]) && b[v..<from].contains(b[e + 2]) ? b[e + 2] : nil
            let r = e + 2 + (part == nil ? 0 : 1)
            guard r < n, Repair.mark(words[r - 1]) == nil, let z = (r..<min(n, r + 7)).first(where: { Repair.mark(words[$0]) != nil }) else { continue }
            if part == nil, b[e + 1] != "it", let q = whatFor(words, b, v, from, r, z) { return otherTime(Array(words[..<q]) + words[r...]) }
            func time(_ all: Range<Int>) -> Bool { !all.isEmpty && all.allSatisfy { Polish.isPlan(b[$0]) || days.contains(b[$0]) || hours.contains(b[$0]) || ["past", "to", "half", "quarter", "o'clock", "am", "pm"].contains(b[$0]) } }
            // "at nine, no, call him at ten thirty": a time may be said in more words than the one before it.
            let q = (v + 2 < from ? (v + 2)..<from : from..<from).first { b[$0] == b[r] && clock.contains(b[r]) && time($0 + 1..<from) && time(r + 1..<z + 1) } ?? from - (z - r + 1), timed = clock.contains(b[r]) && b[q < 0 ? 0 : q] == b[r] && time(q + 1..<max(from, q + 1)) && time(r + 1..<z + 1)
            // Between the verb and the new time there has to be somebody or something.
            guard q > v + 1, b[(v + 1)..<q].contains(where: { !Polish.isFunctionWord($0) && !Polish.isPlan($0) && $0 != part }), !words[v..<(from - 1)].contains(where: { Repair.mark($0) != nil }) else { continue }
            var new = 0, right = true
            for (x, y) in zip(b[q..<from], b[r...z]) where x != y { if let k = Polish.kind(x), k == Polish.kind(y) { new += 1 } else { right = false } }
            guard timed && Polish.kind(b[q + 1]) == Polish.kind(b[r + 1]) || right && (1...2).contains(new) else { continue }
            var out = Array(words[..<q]) + words[r...]
            // "Can you pick Sam up at five? No, pick him up at six." is still a question.
            if words[from - 1].text.last == "?", words[z].text.last == "." { out[q + z - r].text = out[q + z - r].text.dropLast() + "?" }
            return otherTime(out)
        }
        return words
    }

    /// "Bring wine to the party, actually bring beer.": the beer goes to the party as well.
    static func newThing(_ words: [Word]) -> [Word] {
        let b = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }, n = b.count, dets = set("the a an some my our your more")
        guard n > 6 else { return words }
        /// Where the thing that begins at `k` ends: "wine", "a card", "the red card".
        func thing(_ k: Int, _ end: Int) -> Int? {
            var z = k; if z < end, dets.contains(b[z]) { z += 1 }
            while z < end, z - k < 3, !Polish.isFunctionWord(b[z]), !leading.contains(b[z]), Repair.mark(words[z]) == nil { z += 1 }
            if z < end, z - k < 4, !Polish.isFunctionWord(b[z]), !leading.contains(b[z]) { z += 1 }
            guard z > k, !dets.contains(b[z - 1]), Kinds.isThing(b[z - 1]), !words[k..<z].contains(where: { $0.kept || Polish.isNameLike($0.text) }), !b[k..<z].contains(where: { Polish.isPlan($0) || days.contains($0) || hours.contains($0) || Polish.isNumber($0) || $0.hasSuffix("ly") }) else { return nil }
            return z
        }
        for cue in 5..<(n - 1) where cues.contains(b[cue - 1]) {
            // "I'll bring cookies to the office, no, I'll bring cake."
            let who = cue + 2 < n && (b[cue] == "let's" || subjects.contains(String(b[cue].prefix { $0 != "'" }))) && Repair.mark(words[cue]) == nil ? b[cue] : nil, e = who == nil ? cue : cue + 1
            guard Kinds.isDoing(b[e]) && !Polish.isFunctionWord(b[e]) || b[e] == "have", !b[e].contains("'"), !["go", "going"].contains(b[e]), Repair.mark(words[e]) == nil else { continue }
            var from = cue - 1; while from > 0, around.contains(b[from - 1]), !Repair.ends(words[from - 1]) { from -= 1 }
            guard from > 3, Repair.mark(words[from - 1]) != nil, !words[from..<e].contains(where: \.kept), let r = thing(e + 1, n), Repair.ends(words[r - 1]) || r == n else { continue }
            var s = from - 1; while s > 0, !Repair.ends(words[s - 1]) { s -= 1 }
            guard let v = (s..<from).first(where: { b[$0] == b[e] }), who != nil ? v > s && b[v - 1] == who : v == s || ["please", "to", "you", "i'll", "we'll", "and", "then", "should", "let's"].contains(b[v - 1]), let q = thing(v + 1, from), q + 1 < from,
                  ["to", "for", "in", "at", "from", "into", "on"].contains(b[q]) || b[q] == "of" && b[e] == "take", !words[v..<(from - 1)].contains(where: { Repair.mark($0) != nil || $0.kept }), !b[(v + 1)..<q].elementsEqual(b[(e + 1)..<r]), !b[q..<from].contains(b[r - 1]) else { continue }
            var out = Array(words[..<(v + 1)]) + words[(e + 1)..<r] + words[q..<from] + words[r...]
            let k = v + r - e - 1 + 1, end = k - 1 + from - q
            let mark = out[k - 1].text.last { !$0.isLetter && !$0.isNumber }
            if Repair.mark(out[k - 1]) != nil { out[k - 1].text.removeLast() }
            if Repair.mark(out[end]) != nil { out[end].text.removeLast() }
            if let mark, Repair.mark(words[r - 1]) != nil { out[end].text += words[from - 1].text.last == "?" ? "?" : String(mark) }
            return newThing(out)
        }
        return words
    }

    /// "I was like, we should, we should just ship it.": the words told begin twice.
    static func toldTwice(_ words: [Word]) -> [Word] {
        let b = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }, n = b.count
        for i in 1..<max(1, n - 5) where b[i] == "like" && words[i].text.last == "," && ["was", "were", "is", "i'm", "he's", "she's", "all", "just"].contains(b[i - 1]) && subjects.contains(String(b[i + 1].prefix { $0 != "'" })) {
            guard let k = (2...4).first(where: { i + 2 * $0 + 1 < n && words[i + $0].text.last == "," && b[(i + 1)...(i + $0)].elementsEqual(b[(i + $0 + 1)...(i + 2 * $0)]) }),
                  !words[(i + 1)...(i + 2 * k)].contains(where: \.kept), !words[(i + 1)..<(i + k)].contains(where: { Repair.mark($0) != nil }), Repair.mark(words[i + 2 * k]) == nil else { continue }
            return Array(words[...i]) + words[(i + k + 1)...]
        }
        // "So [what do you,] what do you think?"
        if n > 7 { for i in 1..<(n - 6) where b[i] == "what" && ["do", "did", "does", "are", "is", "should", "would", "can", "could"].contains(b[i + 1]) && subjects.contains(b[i + 2]) && words[i + 2].text.last == "," && ["so", "and", "but", "okay", "ok", "well", "yeah", "then"].contains(b[i - 1]) && b[i..<(i + 3)].elementsEqual(b[(i + 3)..<(i + 6)]) && !words[i..<(i + 6)].contains(where: \.kept) && Repair.mark(words[i + 5]) == nil {
            return toldTwice(Array(words[..<i]) + words[(i + 3)...])
        } }
        // "I was thinking [we could, you know,] maybe we could go."
        if n > 6 { for i in 0..<(n - 6) where subjects.contains(b[i]) && ["could", "can", "should", "might", "would", "will", "may"].contains(b[i + 1]) && Repair.mark(words[i]) == nil {
            var m = i + 2; while m < n, ["um", "uh", "er", "erm", "hmm", "like", "you", "know"].contains(b[m]) { m += 1 }
            guard m + 3 < n, m > i + 2 || words[i + 1].text.last == ",", ["maybe", "perhaps"].contains(b[m]), b[m + 1] == b[i], b[m + 2] == b[i + 1], !words[i...(m + 2)].contains(where: \.kept), !words[i..<m].contains(where: { Repair.ends($0) }), Repair.mark(words[m]) == nil, Repair.mark(words[m + 2]) == nil else { continue }
            var out = Array(words[..<i]) + words[m...]; if words[i].text.first?.isUppercase == true, b[i] != "i" || i == 0 { out[i].text = out[i].text.prefix(1).uppercased() + out[i].text.dropFirst() }
            return toldTwice(out)
        } }
        // "[What I mean is,] what I mean is we should wait."
        if n > 9 { for i in 0..<(n - 8) where b[i] == "what" && b[i + 3] == "is" && words[i + 3].text.last == "," && subjects.contains(b[i + 1]) && b[i..<(i + 4)].elementsEqual(b[(i + 4)..<(i + 8)]) && !words[i..<(i + 8)].contains(where: \.kept) && Repair.mark(words[i + 7]) == nil {
            var out = Array(words[..<i]) + words[(i + 4)...]; if words[i].text.first?.isUppercase == true { out[i].text = out[i].text.prefix(1).uppercased() + out[i].text.dropFirst() }
            return toldTwice(out)
        } }
        // "It's clear that [the server,] the server keeps restarting.": behind "that" or "if" nothing was finished yet.
        for i in 1..<max(1, n - 3) where ["that", "because", "if", "when", "while", "where", "whether", "unless", "although", "though"].contains(b[i - 1]) && Repair.mark(words[i - 1]) == nil && small.contains(b[i]) {
            guard let k = (2...4).first(where: { i + 2 * $0 < n && words[i + $0 - 1].text.last == "," && b[i..<(i + $0)].elementsEqual(b[(i + $0)..<(i + 2 * $0)]) }), !Polish.isFunctionWord(b[i + k - 1]),
                  !words[i..<(i + 2 * k)].contains(where: \.kept), !words[i..<(i + k - 1)].contains(where: { Repair.mark($0) != nil }), Repair.mark(words[i + 2 * k - 1]) == nil, acts(b, i + 2 * k) else { continue }
            return toldTwice(Array(words[..<i]) + words[(i + k)...])
        }
        return words
    }
    private static let small = set("the a an my our your his her their this that these those")
    private static func acts(_ b: [String], _ k: Int) -> Bool {
        var v = k; if v < b.count, between.contains(b[v]), v + 1 < b.count { v += 1 }
        return v < b.count && (does.contains(b[v]) || does.contains(String(b[v].dropLast())) && b[v].hasSuffix("s") || Tidy.pasts.contains(b[v]) || b[v].hasSuffix("ed"))
    }
}
