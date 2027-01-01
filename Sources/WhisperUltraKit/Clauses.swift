import Foundation

/// What comes after "sorry", "actually" or a pause and is a sentence of its own: "We only have size 8, sorry, size 10 sold out.", "The jury is in, the verdict is guilty.",
/// "We can't, we won't and we shouldn't.", "The problem with the problem is that nobody owns it." English only.
extension Stays {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let owners = set("the a an my our your his her their this that these those")
    private static let people = set("i you he she we they it")
    private static let modals = set("can can't could couldn't will won't would wouldn't should shouldn't must mustn't may might do don't did didn't")
    private static let states = set("is are was were has have need needs want had will would can can't could won't isn't aren't wasn't suits works looks sounds fits needs says stays comes goes gets seems means")
    private static let telling = set("think thinks thought know knows knew say says said hope guess believe heard told mean means sure if that because when while")
    private static let goodbyes: [String: Set<String>] = {
        let you = set("you ya"), when = set("soon later tomorrow tonight then")
        return ["see": you.union(when), "call": you, "text": you, "catch": you, "love": you, "miss": you, "thank": you, "talk": when, "speak": when, "chat": when, "have": set("fun a"), "take": ["care"], "good": set("luck night")]
    }()
    private static let named = set("called named based used marked signed labelled labeled dated")

    static func clauses(_ words: [Word], _ b: [String], pauses: [Character?], ends: [Bool]) -> [ClosedRange<Int>] {
        let n = b.count
        guard n >= 4 else { return [] }
        var out: [ClosedRange<Int>] = []
        func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
        func pause(_ k: Int) -> Character? { k >= 0 && k < n ? pauses[k] : "." }
        func start(_ k: Int) -> Int { var s = k; while s > 0, k - s < 60, !ends[s - 1] { s -= 1 }; return s }
        func full(_ w: String) -> Bool { !w.isEmpty && !Polish.isFunctionWord(w) }
        func hold(_ a: Int, _ z: Int) { if a <= z { out.append(max(0, a)...min(n - 1, z)) } }
        /// The end of the piece that `k` is in.
        func piece(_ k: Int) -> Int { var z = k; while z < n - 1, pause(z) == nil { z += 1 }; return z }
        func verb(_ w: String) -> Bool { states.contains(w) || Tidy.pasts.contains(w) && !["need", "want", "like", "love", "set", "cut", "put", "led", "read", "left", "work", "show", "help", "use", "stop", "start", "run", "look"].contains(w) || w.count > 4 && w.hasSuffix("ed") && !named.contains(w) && w != "hundred" || ["sold", "won", "lost"].contains(w) }

        for i in 0..<n where !b[i].isEmpty {
            let next = at(i + 1)
            // Where a cue begins: "…, sorry, size 10 sold out", "…, actually, twelve showed up"
            if i > 1, pause(i - 1) == ",", ["sorry", "actually", "wait", "no"].contains(b[i]) || b[i] == "i" && next == "mean" {
                let mean = b[i] == "i", e = i + (mean ? 2 : 1), s = start(i), said = b[s..<i]
                guard e < n else { continue }
                let r = piece(e), first = at(e)
                let telling = said.contains(where: Self.telling.contains) || pauses[s..<max(s, i - 1)].contains(",")
                // Someone or something, and what it did, with nothing of it said before.
                if !mean || Polish.isNumber(first), pause(e - 1) == "," || b[i] != "no", !telling, said.contains(where: verb), !people.contains(first), !verb(first), let v = (e + 1..<max(e + 1, min(r + 1, e + 4))).first(where: { verb(b[$0]) }), !said.contains(b[v]), !owners.contains(b[v - 1]), !(["and", "that", "think"].contains(at(i - 2)) && words[i - 1].text.first?.isUppercase == true && words[e].text.first?.isUppercase == true), !b[e..<v].contains(where: { Tidy.places.contains($0) || ["that", "who", "which", "not", "one", "ones", "and", "to"].contains($0) || modals.contains($0) }),
                   v < r || ["won", "left", "died", "moved", "changed"].contains(b[v]), !["sorry", "wait"].contains(b[i]) || full(first) || owners.contains(first) { hold(s, v) }
                // "I'm running late, sorry, see you at six.", "I missed your call, sorry, speak soon.", but "I'll call you, sorry, text you tonight."
                if b[i] == "sorry", goodbyes[first]?.contains(at(e + 1)) == true, pause(e) == nil, !said.contains(at(e + 1)), !said.contains(first) { hold(s, e + 1) }
                // "He isn't Tom, sorry, Tom left an hour ago.", "They voted for Ann, actually, Ann won easily."
                if first == at(i - 1), full(first), verb(at(e + 1)) || at(e + 1) == "left", r > e { hold(s, e + 1) }
                // "wait, one second", "wait, second thoughts"
                if b[i] == "wait", ["second", "sec", "moment", "minute"].contains(at(e + 1)) && ["one", "a", "just"].contains(first) || first == "second" && at(e + 1) == "thoughts" { hold(i - 1, e + 1) }
                // "We have one dog, actually, two cats as well."
                if r > e + 1, at(r) == "well", at(r - 1) == "as" { if !said.contains(at(r - 2)) { hold(s, r) } } else if r > e, ends[r], ["too", "also", "either"].contains(at(r)), !said.contains(at(r)) { hold(s, r) }
                if mean {
                    // "I can do Monday, I mean I can try."
                    if people.contains(String(first.prefix { $0 != "'" })), at(r) == "try", r - e < 4 { hold(s, r) }
                    // "Cheap, fast and good, I mean pick two.", "Tom, Dick and Harry, I mean everybody."
                    if pause(e - 1) == nil, ["pick", "choose", "look", "come", "think", "imagine", "listen", "everybody", "everyone", "everything", "all", "whatever"].contains(first) { hold(i - 1, e) }
                }
            }
            // "Type no wait into the search box", "If a user types scratch that, the bot should undo the last message."
            if ["type", "types", "typed", "write", "writes", "wrote", "enter", "enters", "print", "prints", "shout", "shouts", "says", "texts", "types", "contains", "displays", "reads"].contains(b[i]), pause(i) == nil, let l = [["scratch", "that"], ["no", "wait"], ["wait", "no"], ["never", "mind"], ["strike", "that"], ["delete", "that"], ["sorry"], ["i", "mean"], ["actually"], ["no", "sorry"]].first(where: { i + $0.count < n && b[(i + 1)...(i + $0.count)].elementsEqual($0) })?.count, pauses[(i + 1)..<(i + l)].allSatisfy({ $0 == nil }),
               pause(i + l) == nil ? ["in", "into", "on", "to", "as", "and", "when", "at", "twice", "or"].contains(at(i + l + 1)) : ["if", "when", "whenever", "once", "every"].contains(b[start(i)]) || ends[i + l] && b[i] != "says" { hold(start(i), i + l) }
            // "words like um, uh, and you know"
            if ["like", "as", "say", "are"].contains(b[i]) || pause(i) == ":", b[start(i)...i].contains(where: { ["words", "fillers", "filler", "sounds", "noises", "phrases"].contains($0) }) {
                var z = i; while z + 1 < n, ["um", "uh", "er", "erm", "hmm", "like", "you", "know", "and", "or", "actually", "basically", "well", "so", "right", "i", "mean"].contains(b[z + 1]), z == i || !ends[z] { z += 1 }
                if z > i + 1, b[(i + 1)...z].contains(where: { ["um", "uh", "er", "erm", "hmm"].contains($0) }) { hold(i, z) }
            }
            // "…, or rather, can I have both?"
            if b[i] == "or", next == "rather", i > 0, pause(i - 1) == ",", let z = (i..<n).first(where: { ends[$0] }), b[i...z].contains("both") { hold(start(i), z) }
            // "Olga next to Ben, Ben next to Ida"
            if pause(i) == ",", next == b[i], i > 1, full(next), pause(i - 1) == nil, pause(i + 1) == nil, at(i + 2) == b[i - 1] && i > 1 && (Tidy.places.contains(b[i - 1]) || Kinds.isDoing(b[i - 1])) || at(i + 2) == b[i - 2] && at(i + 3) == b[i - 1] && i > 2 { hold(i - 2, i + 2) }
            // "he's my friend friend", "did he leave leave?", "not free free either"
            if next == b[i], pause(i) == nil, full(next), b[i].count > 3 || ["home", "free", "like"].contains(b[i]), pause(i + 1) != nil || ["or", "either"].contains(at(i + 2)) {
                let s = start(i), z = (i..<n).first { ends[$0] } ?? n - 1, all = Array(b[s..<i]) + Array(b[min(n, i + 2)..<max(min(n, i + 2), z + 1)])
                if all.contains(b[i]) || at(i + 2) == "or" || at(i + 2) == "either" || b[s..<i].contains(where: { $0 == "not" || $0.hasSuffix("n't") }) && pauses[s..<i].contains(",") { hold(i, i + 1) }
            }
            // "This is what I mean, three failures in a week."
            if b[i] == "i", next == "mean", ["what", "how"].contains(at(i - 1)), pause(i + 1) == "," { hold(i - 1, i + 2) }
            if pause(i) == ",", i > 0, i + 2 < n {
                let s = start(i), z = piece(i + 1)
                // "The jury is in, the verdict is guilty.", "The last one in, the door gets locked.", "The film we went to, the ending was awful."
                if ["in", "out", "on", "off", "up", "down", "over", "back", "to", "about", "for", "with", "at"].contains(b[i]), owners.contains(next), pauses[s..<i].allSatisfy({ $0 == nil }), i - s >= 2, i - s < 8, z > i + 2,
                   !b[s..<i].contains(at(i + 2)), let v = (i + 3...min(z, i + 5)).first(where: { verb(b[$0]) || $0 < z && b[$0].hasSuffix("s") && !b[$0].hasSuffix("ss") && Kinds.isDoing(String(b[$0].dropLast())) || ["look", "are", "stay", "feel", "need", "want"].contains(b[$0]) }), !b[(i + 2)..<v].contains(where: { ["that", "who", "which", "we", "i", "you", "they", "he", "she", "it"].contains($0) }),
                   owners.contains(b[s]) || people.contains(b[s]) && at(s + 1).hasSuffix("'s") { hold(s, v) }
                // "We can't, we won't and we shouldn't.", "You can, you should and you will."
                if modals.contains(b[i]), next == at(i - 1), people.contains(next), modals.contains(at(i + 2)), at(i + 2) != b[i], pause(i + 2) == "," || at(i + 3) == "and", b[(i + 3)..<min(n, i + 8)].contains(where: modals.contains) { hold(i - 1, i + 2) }
                // "We're not lost, we're not even slightly lost.", "Is it far, no, is it even open?", but "Did she, did she really say that?"
                let f = next == "no" && pause(i + 1) == "," ? i + 2 : i + 1
                if f + 2 < n, let even = (f + 1..<min(n, f + 5)).first(where: { ["even", "really", "already"].contains(b[$0]) }), !b[s...i].contains(b[even]), b[s] == b[f], f + i - s >= n || !b[s...i].elementsEqual(b[f...(f + i - s)]), b[s + 1] == at(f + 1), !(f..<even).contains(where: { pauses[$0] != nil }), at(even + 1) != at(s + even - f), ["is", "are", "was", "were", "do", "does", "did"].contains(b[f]) || at(f + 1) == "not" { hold(s, even) }
                // "It's me, me who did it."
                if b[i] == "me", next == "me", at(i + 2) == "who" { hold(i - 1, i + 2) }
                // "Amir, Chloe, Chloe's boyfriend and the twins"
                if next == b[i] + "'s", pause(i - 1) == "," || pause(i - 1) == ":" || at(i - 1) == "and", words[i].text.first?.isUppercase == true { hold(i, i + 1) }
                // "The report is, it is late."
                if ["is", "was"].contains(b[i]), people.contains(next), at(i + 2) == b[i], !b[s..<i].contains(next) { hold(i - 1, i + 2) }
            }
            // "The problem with the problem is", "the end of the end of the queue"
            if b[i] == "the", pause(i) == nil, pause(i + 1) == nil, ["with", "of", "about", "behind"].contains(at(i + 2)), at(i + 3) == "the", at(i + 4) == next, full(next), pause(i + 2) == nil, pause(i + 3) == nil, pause(i + 4) == nil,
               ["is", "was", "isn't"].contains(at(i + 5)) || at(i + 5) == at(i + 2) && !["day", "week", "month", "year"].contains(at(i + 7)) { hold(i, i + 5) }
            if next == b[i], pause(i) == nil {
                // "a nil nil draw", "the max max setting"
                if ["nil", "max", "bye", "chop", "knock", "tut", "ha", "blah", "hush"].contains(b[i]) { hold(i, i + 1) }
                if ["hot", "cold"].contains(b[i]), pause(i + 1) != nil { hold(i, i + 1) }
                // "She let the cat in in the middle of the night."
                if b[i] == "in", at(i + 2) == "the", ["middle", "morning", "evening", "afternoon", "end", "summer", "winter", "spring", "autumn", "rain", "dark", "night"].contains(at(i + 3)), b[max(0, i - 4)..<i].contains(where: { ["let", "moved", "move", "came", "come", "went", "go", "brought", "bring", "carried", "got", "get", "took", "take", "walked", "logged", "checked", "broke", "moving", "coming"].contains($0) }) { hold(i, i + 1) }
                // "We can can fruit all summer."
                if b[i] == "can", at(i + 2) == "them" || Lists.food.contains(at(i + 2)) || ["fruit", "food", "fish", "vegetables"].contains(at(i + 2)) { hold(i, i + 1) }
            }
            // "new line, dash, order the banners, new line, dash, confirm the caterer"
            if b[i] == "new", ["line", "paragraph", "bullet"].contains(next), pause(i) == nil, ["dash", "bullet", "hyphen", "asterisk"].contains(at(i + 2)) { hold(i, i + 2) }
            if b[i] == "you", next == "and", at(i + 2) == "you", pause(i) == nil, pause(i + 1) == nil, pause(i + 2) == "," { hold(i, i + 2) }
            if i > 0, pause(i - 1) == ",", b[i] == "and", next == "you", pause(i) == nil, pause(i + 1) == ",", Kinds.isDoing(at(i + 2)) { hold(i, i + 2) }
            // The sound itself: "She typed um and then deleted it.", "5 um across", "Er Wang will join", "We drove to Uh in the morning."
            if ["um", "uh", "er", "erm", "ah"].contains(b[i]), pause(i) == nil, pause(i - 1) == nil || i == 0 || ends[i - 1] || next == "is" {
                if ["typed", "abbreviation", "acronym", "word", "letters", "spelled", "wrote", "typing", "called"].contains(at(i - 1)), pause(i - 1) == nil { hold(i - 1, i) }
                if next == "is", ["what", "a", "the", "not", "short"].contains(at(i + 2)), i == 0 || pause(i - 1) != nil { hold(i, i + 1) }
                if i > 0, pause(i - 1) == nil, words[i - 1].text.last?.isNumber == true, ["across", "wide", "thick", "long", "deep", "apart", "thin", "in"].contains(next) { hold(i - 1, i + 1) }
                if words[i].text.first?.isUppercase == true, i > 0, !ends[i - 1], pause(i - 1) == nil || b[i - 1] == "er" { hold(i - 1, i) }
                if words[i].text.first?.isUppercase == true, i == 0 || ends[i - 1], i + 2 < n, words[i + 1].text.first?.isUppercase == true, Polish.isNameLike(words[i + 1].text), next != "i", !next.hasPrefix("i'"), pause(i + 1) == nil, verb(at(i + 2)) { hold(i, i + 1) }
            }
        }
        return out
    }
}
