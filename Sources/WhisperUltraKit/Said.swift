import Foundation

/// What is said twice, or next to a "no", a "sorry" or a "wait", and is meant all the same: "If I'm late I'm late", "an eye for an eye",
/// "a friend of a friend", "two plus two plus two", "Dad, wait, your keys!", "Room five is taken, sorry, room six is free". English only.
enum Said {
    typealias Word = LiveTranscript.Word
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    private static let whens = set("if when whenever once where wherever unless")
    private static let subjects = set("i you he she we they it")
    private static let near = set("friend friends mother mom mum father dad brother sister wife husband son daughter cousin boss uncle aunt neighbor neighbour child enemy partner roommate teacher")
    private static let shown = set("picture photo copy video painting drawing screenshot recording map list dream story")
    private static let showing = set("return show say print use do write set send type display give put play call make pick choose log output render select enter")
    private static let literally = set("print echo type write say string output")
    private static let watching = set("watch watched watching seen saw read play played song movie film band book called named titled musical")
    private static let family = set("dad mom mum mommy daddy mama papa grandma grandpa honey babe baby sweetie darling guys kids boys girls ladies gentlemen folks sir madam ma'am dude bro man")
    private static let sums = set("plus minus times")
    private static let about = set("about around roughly maybe approximately like say")
    private static let behind = set("behind near under beside inside outside in at on")
    private static let telling = set("think thought know knew say said says guess hope believe mean feel so that because if when and but um uh like is was are were do did have has had")
    /// Kept as they are, with or without a pause in them.
    private static let fixed: [[String]] = [
        "first in first out", "last in first out", "garbage in garbage out", "win some lose some", "easy come easy go", "all in all", "such and such", "on and on", "so and so", "by and by", "mano a mano", "like for like", "tit for tat",
        "let it go let it go", "let it be let it be", "let it snow let it snow let it snow", "jingle bells jingle bells", "falling down falling down falling down", "half a league half a league half a league onward", "o captain my captain", "water water everywhere",
        "all you need is love love is all you need", "love is all you need love is all you need", "yes sir yes sir", "going going gone", "going once going twice", "hip hip hooray", "hear hear", "yum yum", "tum tum", "liar liar", "bang bang", "neville neville",
        "row row row your boat", "twinkle twinkle", "knock knock", "duck duck goose", "wait your turn", "location location location", "this one that one", "dust to dust", "ashes to ashes", "one by one", "less is more", "yeah right", "no pain no gain",
        "no shoes no shirt no service", "no means no", "ready set go", "again and again", "now or never", "out of sight out of mind", "what's done is done", "what is done is done", "boys will be boys", "business is business", "a deal is a deal", "enough is enough", "it is what it is", "rules are rules",
    ].map { $0.split(separator: " ").map(String.init) }

    static func meant(_ words: [Word], _ b: [String], pauses: [Character?], ends: [Bool]) -> [ClosedRange<Int>] {
        let n = b.count
        var out: [ClosedRange<Int>] = []
        guard n >= 2 else { return out }
        func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
        func mark(_ k: Int) -> Character? { k >= 0 && k < n ? pauses[k] : nil }
        func open(_ r: Range<Int>) -> Bool { !r.contains { mark($0) != nil } }         // no pause after any of these
        func over(_ k: Int) -> Bool { k < n && (k == n - 1 || ends[k]) }
        func full(_ w: String) -> Bool { !w.isEmpty && (!Polish.isFunctionWord(w) || Tidy.closing.contains(w)) }
        func capital(_ k: Int) -> Bool { k >= 0 && k < n && words[k].text.first?.isUppercase == true }
        func hold(_ from: Int, _ to: Int) { if from >= 0, to < n, from <= to { out.append(from...to) } }
        func who(_ w: String) -> String { String(w.prefix { $0 != "'" }) }
        // What a thing can come after when it ends a sentence: "touch [the oven]", "the meeting with [the bank]".
        func leads(_ w: String, _ place: Bool) -> Bool { !telling.contains(w) && (Tidy.places.contains(w) && !place || behind.contains(w) && !place || w == "need" || w == "like" || !Polish.isFunctionWord(w) && (Kinds.isDoing(w) || Tidy.pasts.contains(w))) }
        // What the next sentence goes on with: "is hot", "has the tickets", "picks up", "there are".
        func begins(_ w: String, _ then: String, _ place: Bool) -> Bool {
            if place { return w == "there" || subjects.contains(who(w)) }
            if Tidy.helpers.contains(w) || w.hasSuffix("n't") || ["is", "are", "was", "were", "has", "had"].contains(w) { return true }
            if Tidy.pasts.contains(w) || w.hasSuffix("ed") && w.count > 4 { return true }
            return w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") && !Polish.isFunctionWord(w) && Kinds.isDoing(String(w.dropLast()))
        }
        var start = 0
        for i in 0..<n {
            if i > 0, ends[i - 1] { start = i }
            let w = b[i]; if w.isEmpty { continue }
            let first = i == start, before = mark(i - 1) == nil ? at(i - 1) : "", next = at(i + 1), third = at(i + 2), fourth = at(i + 3)
            for f in fixed where f[0] == w && i + f.count <= n && b[i..<(i + f.count)].elementsEqual(f) {
                if (i..<(i + f.count - 1)).contains(where: { ends[$0] }) || f.count == 2 && (mark(i) != nil || ["hear", "going"].contains(w) && !first) { continue }
                hold(i, i + f.count - 1)
            }
            // "Don't touch the oven the oven is hot", "call my sister my sister has the tickets": the next sentence begins with the thing.
            if Repair.small.contains(w) || behind.contains(w), i > start, mark(i - 1) == nil, leads(at(i - 1), behind.contains(w)) {
                for k in 2...4 where i + 2 * k < n && b[i..<(i + k)].elementsEqual(b[(i + k)..<(i + 2 * k)]) && open(i..<(i + 2 * k)) && (full(b[i + k - 1]) || ["one", "ones"].contains(b[i + k - 1])) && begins(at(i + 2 * k), at(i + 2 * k + 1), behind.contains(w)) { hold(i, i + 2 * k) }
            }
            // "don't delete that delete the other one"
            if ["don't", "never"].contains(w), mark(i) == nil, ["that", "this", "it", "there", "here"].contains(third), mark(i + 1) == nil, fourth == next, Repair.small.contains(at(i + 4)) || behind.contains(at(i + 4)) { hold(i, i + 4) }
            // "foo with bar and bar with baz", "left to right and right to center"
            if w == "and", i >= 3, next == at(i - 1), third == at(i - 2), Tidy.places.contains(third) || third == "as", mark(i - 1) == nil, mark(i) == nil, mark(i + 1) == nil, i + 3 < n { hold(i - 3, i + 3) }
            // "I would like to like it", "I want to want more", but not "I want to want to go"
            if ["like", "love", "want", "need", "hate", "hope", "learn", "try"].contains(w), next == "to", third == w, !fourth.isEmpty, fourth != "to", mark(i) == nil, mark(i + 1) == nil { hold(i, i + 2) }
            // "slow, slow but friendly", "everything, everything at once", "nothing nothing at all"
            if next == w, !Polish.isFunctionWord(w) && third == "but" && Kinds.of(["it", "is", w])[2] == .adjective || ["everything", "nothing"].contains(w) && third == "at" && ["once", "all"].contains(fourth), mark(i + 1) == nil { hold(i, i + 1) }
            // "If you go you go.", "When it rains it rains hard.", "Once it's gone it's gone."
            if whens.contains(w), first || mark(i - 1) != nil || ["and", "but", "so", "because", "that"].contains(at(i - 1)) || i - start <= 1 {
                for k in 1...6 where i + 2 * k < n && b[(i + 1)...(i + k)].elementsEqual(b[(i + 1 + k)...(i + 2 * k)]) && open((i + 1)..<(i + k)) && !(i + 1...i + k).contains(where: { whens.contains(b[$0]) }) {
                    let last = b[i + k], own = subjects.contains(who(next)) || ["there's", "that's"].contains(next) || Repair.small.contains(next)
                    if own, k >= 2 || next.contains("'"), !next.contains("'") || i + 2 * k + 1 == n || mark(i + 2 * k) != nil, full(last) || ["it", "that", "them", "do", "can", "will", "have"].contains(last) && k >= 2 && over(i + 2 * k) { hold(i, i + 2 * k) }
                }
                // "If you can can you help me?", "If you do it do it well."
                if subjects.contains(next), Tidy.helpers.contains(third) || ["can", "could", "will", "would"].contains(third), mark(i + 2) == nil, fourth == third, at(i + 4) == next { hold(i, i + 4) }
                if subjects.contains(next), third == "do", let o = Optional(fourth), ["it", "this", "that"].contains(o), at(i + 4) == "do", at(i + 5) == o { hold(i, i + 5) }
                // "Where there's a will there's a way"
                if ["there's", "there"].contains(next), let j = (i + 3..<max(i + 3, min(n, i + 7))).first(where: { b[$0] == next }), j > i + 3, at(i + 2) == at(j + 1), at(j - 1) != at(j + 2) { hold(i, min(n - 1, j + 2)) }
            }
            // "I want to know if you want to know", "I'll go when you go"
            if whens.contains(w) || ["because", "until"].contains(w), subjects.contains(next), mark(i) == nil {
                for k in 1...4 where i - k > start && over(i + 1 + k) && b[(i - k)..<i].elementsEqual(b[(i + 2)..<(i + 2 + k)]) && open((i - k)..<(i + 1 + k)) { hold(i - k - 1, i + 1 + k) }
            }
            // "If it is empty return empty", "if it's Monday say Monday"
            if ["is", "are", "it's", "he's", "she's", "equals", "was"].contains(w), next != "", showing.contains(third), fourth == next, open(i..<(i + 1)), b[start..<i].contains(where: { whens.contains($0) }) { hold(max(start, i - 2), i + 3) }

            // "An eye for an eye", "two on two", "a friend of a friend of mine"
            if open(i..<(i + 2)), third == w {
                let pair = i > 0 && at(i - 1) == next || fourth == next && mark(i + 2) == nil
                if ["for", "on", "by", "to", "in", "after"].contains(next), !pair, Polish.isNumber(w) || !Polish.isFunctionWord(w) && capital(i) == capital(i + 2) && !["here", "there", "time"].contains(w) && (mark(i + 2) != nil || i + 3 >= n || !Polish.isFunctionWord(fourth) && !Polish.isPlan(fourth)) { hold(i, i + 2) }
                if next == "and", !pair, Polish.isPlural(w) || w == "thanks", at(i - 1) != "of" { hold(i, i + 2) }
            }
            if ["a", "an", "the", "my", "his", "her", "our", "your", "their"].contains(next) == false, ["for", "of"].contains(next), let d = Optional(third), Repair.small.contains(d), fourth == w, open(i..<(i + 3)) {
                if next == "for" ? before == d && at(i + 4) != "for" && at(i - 2) != "for" : near.contains(w) || shown.contains(w) && at(i + 4) == "of" { hold(Repair.small.contains(before) ? i - 1 : i, at(i + 4) == "of" ? min(n - 1, i + 6) : i + 3) }
            }
            if w.hasSuffix("'s"), next == w, near.contains(String(w.dropLast(2))), mark(i) == nil { hold(i, i + 1) }
            // "Two plus two plus two", "three times three times three"
            if sums.contains(w), Polish.isNumber(at(i - 1)), Polish.isNumber(next), open((i - 1)..<(i + 1)) {
                var e = i + 1; while e + 1 < n, mark(e) == nil, Polish.isNumber(b[e + 1]) || sums.contains(b[e + 1]) { e += 1 }
                hold(i - 1, e)
            }
            // "This one then another one then another one"
            if ["another", "one"].contains(w), ["then", "and"].contains(at(i - 1)), let k = Optional(w == "another" ? 2 : 0), k == 2, next == "one", third == at(i - 1), fourth == w { hold(max(start, i - 2), i + 4) }

            // "At five at Five Guys", "about forty, forty five", "around six, six thirty"
            if Polish.isNumber(w), let p = Optional(next), Tidy.places.contains(p), third == w, capital(i + 2), !capital(i), capital(i + 3), open(i..<(i + 3)) { hold(i - 1, i + 3) }
            if w == "seven", next == "at", third == "seven", fourth == "eleven" { hold(i - 1, i + 3) }
            if Polish.isNumber(w), mark(i) == ",", next == w, Polish.isNumber(third), about.contains(before), mark(i + 1) == nil { hold(i, i + 2) }

            // "He loves me he loves me not"
            for k in 3...5 where i + 2 * k < n && b[i + 2 * k] == "not" && over(i + 2 * k) && b[i..<(i + k)].elementsEqual(b[(i + k)..<(i + 2 * k)]) && open(i..<(i + k - 1)) && subjects.contains(w) { hold(i, i + 2 * k) }
            // "I know I know nothing", "I think I think too much"
            if w == "i", third == "i", fourth == next, ["know", "think"].contains(next), ["nothing", "too", "everything", "less", "better", "something"].contains(at(i + 4)), open(i..<(i + 4)) { hold(i, i + 4) }
            if first, w == "had", third == "had", subjects.contains(next), open(i..<(i + 2)) { hold(i, i + 2) }
            // "Turn left, left again"
            if mark(i) == ",", next == w, third == "again" { hold(i, i + 2) }

            // Words said twice in a row.
            if next == w, mark(i) == nil {
                let after = mark(i + 1) == nil ? third : "", said = b[start..<i]
                if full(w) || ["now", "here", "home"].contains(w), !Polish.isNumber(w), w.count > 2, mark(i + 1) == nil && third == "or" && ["a", "the", "want", "mean", "like", "prefer", "it", "or"].contains(before) || mark(i + 1) == "," && ["just", "not", "more"].contains(third) && said.contains("not") { hold(i, i + 1) }
                if w == "so", mark(i + 1) != nil, first || ["was", "is", "it's", "feeling", "just", "only"].contains(before) { hold(i, i + 1) }
                if literally.contains(before) || before == "called", full(w) { hold(i, i + 1) }
                // "The log says error error error"
                if third == w, mark(i + 1) == nil, full(w), !["need", "want", "very", "really", "think", "make", "get"].contains(w), i + 3 >= n || mark(i + 2) != nil { hold(i, i + 2) }
                // "Which one are you waiting for for the birthday?", "The bill you paid for for me"
                if w == "for", before.hasSuffix("ing") || before.hasSuffix("ed") || ["paid", "looked", "went", "left"].contains(before) {
                    if i - start >= 4, said.contains(where: { ["which", "who", "what", "whom"].contains($0) }) || subjects.contains(at(i - 2)) && i - 3 > start && full(at(i - 3)) { hold(i, i + 1) }
                }
                // "The things you do do matter"
                if w == "do", subjects.contains(before), said.contains(where: { ["things", "ones", "what", "those", "thing"].contains($0) }), full(after) || after == "not" { hold(i, i + 1) }
            }
            if capital(i), capital(i + 1), next.hasPrefix(w + "-"), w.count > 2 { hold(i, i + 1) }
            if mark(i) == ",", next == w, capital(i), capital(i + 1), w.count > 2, watching.contains(before) { hold(i, i + 1) }

            // "Hi Tom, just checking in, …"
            if first, ["hi", "hey", "hello", "dear"].contains(w), mark(i) == nil, mark(i + 1) == ",", i + 1 < n, capital(i + 1), !subjects.contains(next) { hold(i, i + 1) }
            // "Like, share, and subscribe."
            if first, w == "like", mark(i) == ",", ["share", "comment", "subscribe", "follow", "save", "repost"].contains(next) { hold(i, i + 1) }
            // "The shop I mean is on Elm Street.", "All I mean is be careful."
            if w == "i", next == "mean", before != "", ["is", "was", "are", "were", "isn't", "wasn't"].contains(third), mark(i + 1) == nil, full(before) || ["one", "ones", "all", "what", "that"].contains(before) { hold(i - 1, i + 2) }
            // "Now you know", "The guy you know from work called."
            if w == "you", next == "know", mark(i) == nil {
                if before == "now", over(i + 1) { hold(i - 1, i + 1) }
                if full(before) || before == "one", mark(i + 1) == nil, ["from", "is", "was", "as", "who"].contains(third), i >= 2, Repair.small.contains(at(i - 2)), i - 2 == start || Tidy.places.contains(at(i - 3)) || Kinds.isDoing(at(i - 3)) { hold(i - 1, i + 2) }
            }

            // "Dad, wait, your keys!", "Max, no, bad dog!", "Anna wait Tom is here"
            if i == start + 1, ["wait", "no", "stop", "sorry"].contains(w), full(at(i - 1)), !at(i - 1).contains("'"), !Polish.isPlan(at(i - 1)) {
                let called = ["wait", "no", "sorry", "actually", "stop", "okay", "well"].contains(at(i - 1)) ? "" : at(i - 1), name = capital(i - 1) && !EnglishWords.contains(called), e = i + 1
                if mark(i - 1) == ",", mark(i) == ",", i + 1 < n, called != "", (family.contains(called) || name) && (!Polish.isNameLike(words[e].text) || Kinds.isDoing(b[e])) || ["your", "bad", "good", "don't", "look", "come", "it's", "that's", "i'm"].contains(b[e]) { hold(i - 1, i) }
                if mark(i - 1) == nil, mark(i) == nil, w == "wait", next != "", family.contains(called) || ["is", "has", "was", "will", "can"].contains(third) && !["is", "has", "was"].contains(next), !Tidy.places.contains(next) { hold(i - 1, i) }
            }
            // "Rename no to nope", "Change no to yes"
            if ["no", "sorry", "wait", "actually"].contains(w), next == "to", ["rename", "change", "replace", "convert", "turn", "switch", "set", "from"].contains(before) { hold(i - 1, i + 1) }
            // "Play Sorry by Justin Bieber"
            if w == "sorry", next == "by", mark(i) == nil, ["play", "song", "called", "to", "sing", "singing", "track", "love", "of", "is", "put"].contains(before) { hold(i - 1, i + 1) }
            // "I'm actually from Leeds"
            if w == "actually", mark(i) == nil, ["from", "in", "at"].contains(next), before.contains("'") || ["am", "is", "are", "was", "were"].contains(before) { hold(i - 1, i) }
            // "We don't take cards sorry cash only", "We can't do ten percent sorry five is the maximum"
            if w == "sorry", before != "", mark(i) == nil, b[start..<i].contains(where: { $0.hasSuffix("n't") || $0 == "no" || $0 == "not" }), third == "only" || Polish.isNumber(next) && ["is", "are"].contains(third) { hold(i - 1, i + 1) }
            if w == "no", before == "but", subjects.contains(who(next)) || next == "there" { hold(i - 1, i + 1) }
            // "Did it rain no it snowed", "Is the store open no it closes at six"
            if w == "no", before != "", mark(i) == nil, i - start >= 3, Tidy.helpers.contains(at(start)), subjects.contains(at(start + 1)) || Repair.small.contains(at(start + 1)), subjects.contains(who(next)), !Tidy.helpers.contains(third) || Tidy.helpers.contains(at(start)) && !["you", "i", "we"].contains(at(start + 1)) { hold(start, i + 2) }
        }
        return out
    }

    /// The words after the cue are a sentence of their own, about something else: "The slot is gone, sorry, four is still free".
    /// A sentence that puts right differs in one place: "Room five is free, sorry, room six is free".
    static func stands(_ words: [Word], _ b: [String], _ i: Int, _ e: Int, start s: Int, close c: Int, stop: Int) -> Bool {
        let old = Array(b[s..<i]), new = Array(b[e..<c]), next = b[e], cue = b[i..<e]
        guard !old.isEmpty, !new.isEmpty else { return false }
        let no = cue.contains("no") || cue.contains("nope"), sorry = cue.contains("sorry") && !cue.contains("mean"), firm = cue.contains("mean") || cue.contains("meant") || cue.contains("rather") || cue.contains("scratch")
        // "Can I bring my dog? No, sorry, no pets."
        if next == "no", new.count >= 2, !Polish.isPlan(new[1]), !cue.contains("scratch") { return true }
        if e - i >= 2, b[e - 1] == "no", words[e - 1].text.last?.isLetter == true, i > 0, words[i - 1].text.last == "?", !Polish.isPlan(next) { return true }
        // "We met at school, I mean way back."
        if cue.contains("mean"), ["way", "back"].contains(next) { return true }
        // "The bus at seven, no, that's fine, I'll take it."
        if ["that's", "it's"].contains(next), new.count <= 3, old.count >= 3, !old.contains(next), ["fine", "okay", "ok", "good", "great", "right", "perfect", "alright", "cool", "true", "all"].contains(new.dropFirst().first ?? "") { return true }
        // "Yes, I did, no, I didn't tell her."
        if no, ["yes", "yeah"].contains(old[0]), subjects.contains(who(next)) { return true }
        // "You leave on Monday, wait, this Monday?"
        if cue.first == "wait", next == "this", new.last == old.last, new.count == 2, words[c - 1].text.last == "?" { return true }
        if cue.first == "actually", cue.count == 1 {
            // "She's at the gym, actually, with my sister.", "… for parking too."
            if ["with", "without", "for", "after", "before", "because", "about"].contains(next), !old.contains(next) { return true }
            if ["too", "also", "aswell"].contains(new.last!) { return true }
            if next == "at", new.count >= 3, ["a", "an"].contains(new[1]), !old.contains("at") { return true }
            // "I work until six, actually, seven on Fridays."
            if Polish.isNumber(next), let o = new.firstIndex(of: "on"), o + 1 < new.count, Polish.isPlural(new[o + 1]) { return true }
        }
        guard sorry, !no || e - i == 1, !firm, new.count >= 3 || next.contains("'") else { return false }
        // Does the new part say something of its own?
        let tags = Kinds.of(words[e..<c].map(\.text))
        let finite: Set<String> = ["is", "are", "was", "were", "am", "has", "have", "had", "will", "won't", "can", "can't", "do", "does", "don't", "doesn't", "didn't", "isn't", "aren't", "would", "still"]
        var v: Int?
        for k in new.indices.dropFirst() where k <= 6 {
            if finite.contains(new[k]) || subjects.contains(new[k - 1]) && tags[k] == .verb || tags[k] == .verb && !Polish.isFunctionWord(new[k]) && Polish.isPlural(new[k]) && !Polish.isPlan(new[k]) && !Tidy.places.contains(new[k - 1]) { v = k; break }
        }
        if next.contains("'"), subjects.contains(who(next)) { v = 0 }
        guard let v, old.count >= 4, old.contains(where: { Tidy.helpers.contains($0) || $0.contains("'") }) || Kinds.of(words[s..<i].map(\.text)).contains(.verb) else { return false }
        if v > 0, new[..<v].contains(where: { ["that", "who", "which", "if", "when"].contains($0) }) { return false }
        // How many separate places differ from what was said before?
        var runs = 0, inside = false
        for w in new { if old.contains(w) { inside = false } else { if !inside { runs += 1 }; inside = true } }
        let shared = new.filter { old.contains($0) && !Repair.small.contains($0) }.count
        if subjects.contains(next), old[0] == next { return false }
        if v == 0 { return !old.contains(next) && shared == 0 }
        // "Sorry, I have to go": it begins the way the old one did.
        if new.count >= 2, old.count >= 2, (0..<(old.count - 1)).contains(where: { old[$0] == new[0] && old[$0 + 1] == new[1] }), runs <= 1 || Array(old.prefix(2)) == Array(new.prefix(2)) { return false }
        return runs >= 2 || shared == 0 || !old.contains(new[v]) && !subjects.contains(next)
    }
    private static func who(_ w: String) -> String { String(w.prefix { $0 != "'" }) }
}
