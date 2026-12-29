import Foundation

/// More that is meant as it was said: "We need more chairs. No, we need more tables too.", "In 2019, no two people agreed.", "Nadia, Omar, and I, will take the early shift.",
/// "She is a doctor, or was, before the bakery.", "Pay the driver the driver's fee." English only.
extension Stays {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let dets = set("the a an my our your his her their this that these those")
    private static let people = set("i you he she we they it")
    private static let giving = set("give gives gave given send sends sent pay paid offer offered show showed tell told read bring brought buy bought lend lent hand handed get got teach taught")
    static let replying = set("say says said reply replies replied tell tells told goes answer answers answered")
    private static let places = set("in on at of by after before from out on to under over between")
    /// What makes a second sentence stronger, not different.
    private static let stronger = set("too also either even every whole all really so very much ever actually possibly could would should anyone everyone anybody entire")

    static func more(_ words: [Word], _ b: [String], pauses: [Character?], ends: [Bool]) -> [ClosedRange<Int>] {
        let n = b.count
        guard n >= 4 else { return [] }
        var out: [ClosedRange<Int>] = []
        func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
        func pause(_ k: Int) -> Character? { k >= 0 && k < n ? pauses[k] : "." }
        func start(_ k: Int) -> Int { var s = k; while s > 0, k - s < 60, !ends[s - 1] { s -= 1 }; return s }
        func full(_ w: String) -> Bool { !w.isEmpty && !Polish.isFunctionWord(w) }
        func figure(_ k: Int) -> Bool { k >= 0 && k < n && (Polish.isNumber(b[k]) || words[k].text.first?.isNumber == true) }
        func hold(_ a: Int, _ z: Int) { if a <= z { out.append(max(0, a)...min(n - 1, z)) } }
        func piece(_ k: Int) -> Int { var z = k; while z < n - 1, pause(z) == nil { z += 1 }; return z }

        for i in 0..<n where !b[i].isEmpty {
            let next = at(i + 1)
            // Two sentences, the second with "No," or "I mean," in front.
            if i > 1, ends[i - 1], b[i] == "no" || b[i] == "i" && next == "mean" || b[i] == "actually" {
                var e = i + (b[i] == "i" ? 2 : 1); while e < n, ["no", "actually", "wait"].contains(b[e]) { e += 1 }
                let s = start(i - 1), z = (i..<n).first { ends[$0] } ?? n - 1
                if e < z, z - e < 16, i - s < 16, pause(e - 1) == "," {
                    let old = Array(b[s..<i]), new = Array(b[e...z])
                    let fresh = new.filter { !old.contains($0) }, gone = old.filter { !new.contains($0) }
                    // "He started it. No, she started it.": who is it?
                    if old.count == new.count, old.count > 1, old.dropFirst() == new.dropFirst(), people.contains(old[0]), people.contains(new[0]), old[0] != new[0] { hold(s, z) }
                    if new.count > 2, old.first == new.first || old.count > 1 && new.count > 1 && old[1] == new[1], fresh.contains(where: { stronger.contains($0) || $0 == "well" }) {
                        if ["too", "also", "either", "well"].contains(b[z]) || fresh.contains(where: { ["even", "every", "whole", "entire"].contains($0) }) || b[i] == "i" && fresh.allSatisfy({ stronger.contains($0) || !full($0) }) { hold(s, z) }
                    }
                    if b[i] == "i", words[i - 1].text.last == "?", words[z].text.last == "?", !fresh.isEmpty, fresh.allSatisfy({ stronger.contains($0) }), !gone.contains(where: full) { hold(s, z) }
                    // "… that noise again. No, not that noise, the other one.", "No, not the report to finance, just the board one."
                    if new[0] == "not" {
                        let q = piece(e), said = Array(b[(e + 1)..<(q + 1)])
                        if q > e + 1, ["that", "this", "those", "these"].contains(at(e + 1)) || q < z && said.count > 2 && !(0...max(0, old.count - said.count)).contains(where: { Array(old[$0..<min(old.count, $0 + said.count)]) == said }) { hold(s, z) }
                    }
                    // "the blue paint for the hall and the white for the ceiling. No, the blue for the bedroom."
                    if new.count == 5, new[0] == "the", new[3] == "the", places.contains(new[2]) || new[2] == "for", old.contains(new[1]), old.filter({ $0 == new[2] }).count > 1 { hold(s, z) }
                }
            }
            if pause(i) == ",", next == "no", pause(i + 1) == nil, figure(i + 2) || Swaps.ordinals.contains(at(i + 2)) {
                let s = start(i), noun = at(i + 3)
                // "In 2019, no two people agreed", "Of the five, no two are the same": not "At five, no, six"
                if places.contains(b[s]), i - s < 6, figure(i), pauses[s..<i].allSatisfy({ $0 == nil }), pause(i + 2) == nil, !Held.units.contains(noun), !["o'clock", "am", "pm", "or", "at", "in", "on", "and"].contains(noun), piece(i + 2) - i > 4 || ["are", "is"].contains(noun) || Kinds.isThing(at(i + 3)) && i + 4 < n { hold(s, i + 3) }
                if figure(i), b[i] == at(i + 2) && full(noun) && !Polish.isNumber(noun) && (!Held.units.contains(noun) || pause(i + 3) == nil && full(at(i + 4))) || at(i + 2) == "two" && noun == "ways" || b[i] == "one" && (!figure(i + 2) || Swaps.ordinals.contains(at(i + 2))) { hold(s, i + 3) }
            }
            // "I heard it on the second, make that what you will."
            if b[i] == "make", ["that", "it"].contains(next), ["what", "as", "clear", "easy", "count"].contains(at(i + 2)), i > 0, pause(i - 1) == "," { hold(i - 1, i + 2) }
            // "Nadia, Omar, and I, will take …", "Tom and I, I think, can manage."
            if b[i] == "and", next == "i", i > 0, pause(i + 1) == ",", !ends[i - 1], at(i + 2) != "i" || !["we", "i"].contains(at(i + 3)) {
                let one = pause(i - 1) == "," && i > 1
                if words[i - 1].text.first?.isUppercase == true || dets.contains(at(i - 2)) { hold(one ? i - 2 : i - 1, i + 2); if one { var k = i - 2; while k > 0, i - k < 7, pause(k - 1) != ",", !ends[k - 1] { k -= 1 }; hold(k, i + 1) } }
            }
            // "She is a doctor, or was, before the bakery."
            if b[i] == "or", i > 1, pause(i - 1) == ",", ["was", "were", "had", "could", "did", "used", "will", "would", "might"].contains(next), pause(i + 1) == "," { hold(i - 1, i + 1) }
            // "at nine or at nine thirty", "Friday or Friday week"
            if b[i] == "or", i > 0, pause(i - 1) == nil, pause(i) == nil {
                if next == b[i - 1], figure(i + 1) || Polish.isMonthOrDay(next), pause(i + 1) == nil, figure(i + 2) || ["week", "morning", "evening", "afternoon", "night", "to"].contains(at(i + 2)) { hold(i - 1, i + 2) }
                if i > 1, next == b[i - 2], places.contains(next), at(i + 2) == b[i - 1], pause(i + 2) == nil, figure(i + 3) || ["week", "morning", "evening"].contains(at(i + 3)) { hold(i - 2, i + 3) }
            }
            // "He was, how shall I put it, not a morning person."
            if b[i] == "how", i > 1, pause(i - 1) == ",", ["shall", "should", "do", "can"].contains(next), at(i + 2) == "i", ["put", "say"].contains(at(i + 3)) { hold(start(i), piece(i)) }
            // "Pass the salt, would you, and the pepper."
            if ["would", "will", "could", "can", "won't"].contains(b[i]), next == "you", i > 1, pause(i - 1) == ",", pause(i) == nil, pause(i + 1) == ",", at(i + 2) != b[i], at(i + 2) != "you", Lists.isChore(b[start(i)]) || Kinds.isDoing(b[start(i)]) { hold(start(i), i + 2) }
            // "We open on Sunday, sorry Sunday haters.", "at seven, actually seven minutes past"
            if ["sorry", "actually"].contains(b[i]), i > 0, pause(i - 1) == ",", pause(i) == nil, next == b[i - 1], pause(i + 1) == nil, full(next), full(at(i + 2)) { hold(i - 1, i + 2) }
            // "We want growth, and by growth I mean revenue."
            if ["by", "at"].contains(b[i]), at(i + 2) == "i", at(i + 3) == "mean", pause(i) == nil, pause(i + 1) == nil, pause(i + 2) == nil, i > 1, !at(i + 4).isEmpty, !["sorry", "no", "um", "uh", "wait", "actually"].contains(at(i + 4)) { hold(max(start(i), i - 4), i + 5) }
            // "So what, you're leaving?"
            if b[i] == "so", next == "what", pause(i) == nil, pause(i + 1) == ",", i == 0 || ends[i - 1], at(i + 2) != "what" { hold(i, i + 3) }
            // "We saw The Who, and who else was there?"
            if ["who", "what"].contains(b[i]), at(i - 1) == "the", pause(i) == ",", next == "and" { hold(max(start(i), i - 3), i + 3) }
            // "Please reply all, or rather, please don't."
            if b[i] == "or", next == "rather", ["please", "don't", "do"].contains(at(i + 2)), pause(i + 1) == "," { hold(start(i), piece(i + 2)) }
            // "If you want the window seat, take it, if you want the aisle, take that."
            if b[i] == "if", i == 0 || ends[i - 1], let z = (i..<n).first(where: { ends[$0] }), z < i + 24, let y = (i + 3..<max(i + 3, z)).first(where: { b[$0] == "if" && pause($0 - 1) == "," }), at(y + 1) == next, (i..<y).filter({ pause($0) == "," }).count == 2, (y..<z).contains(where: { pause($0) == "," }) { hold(i, z) }
            // "I told him, no, thanks.", "he goes, uh, sorry, wrong number"
            if replying.contains(b[i]), i > 0, ["i", "you", "he", "she", "we", "they", "to", "just"].contains(b[i - 1]) {
                let v = pause(i) == nil && ["him", "her", "them", "me", "us"].contains(next) ? i + 1 : i
                var k = v + 1; while k < n, ["um", "uh", "er"].contains(b[k]) { k += 1 }
                if pause(v) == ",", ["no", "sorry"].contains(at(k)), pause(k) == ",", at(k + 2) != b[i], at(k + 1) != b[i], !Tidy.pasts.contains(at(k + 2)) { hold(i, v); hold(k, k + 2) }
            }
            // "Don't use tabs, tabs break the parser."
            if pause(i) == ",", next == b[i], next.hasSuffix("s"), full(next), i > 1, pause(i - 1) == nil, pause(i + 1) == nil, i + 3 < n, full(at(i + 2)), Kinds.isDoing(at(i + 2)), !Kinds.isThing(at(i + 2)) || ["break", "kill", "slow", "cost", "ruin", "help", "scare", "make", "need", "take"].contains(at(i + 2)) { hold(i, i + 2) }
            // "I knocked and nobody came, I knocked harder and nobody came."
            if pause(i) == ",", i > 3 {
                let s = start(i), z = piece(i + 1)
                if let x = (s..<i).last(where: { b[$0] == "and" }), let y = (i + 1..<max(i + 1, z)).last(where: { b[$0] == "and" }), i - x > 1 {
                    let more: Set<String> = ["again", "back", "harder", "twice", "later", "still", "too"], one = b[s...i].filter { !more.contains($0) }, two = b[(i + 1)...z].filter { !more.contains($0) }
                    if one == two, z - i != i - s + 1 { hold(s, z) }
                }
            }
            // "How do you spell um?", "Replace the phrase you know with the word clearly."
            if ["um", "uh"].contains(b[i]), ["spell", "word", "saying"].contains(at(i - 1)), pause(i - 1) == nil { hold(i - 1, i) }
            if b[i] == "you", next == "know", ["phrase", "words", "expression"].contains(at(i - 1)), ["with", "from", "in"].contains(at(i + 2)) { hold(i - 1, i + 2) }
            // "You, you and you, come with me."
            if b[i] == "you", next == "you", pause(i) == ",", at(i + 2) == "and", at(i + 3) == "you" { hold(i, i + 3) }
            // "We can't, sorry, the kitchen closes at nine."
            if b[i] == "sorry", i > 1, pause(i - 1) == ",", pause(i) == ",", ["can't", "won't", "don't", "couldn't"].contains(b[i - 1]), people.contains(b[i - 2]), i == 2 || ends[i - 3] { hold(i - 1, i + 1) }
            // "The problem is, um, it's too expensive."
            if ["is", "was"].contains(b[i]), pause(i) == ",", b[start(i)..<i].contains(where: { ["thing", "problem", "issue", "point", "trouble", "truth", "question", "reason", "catch", "fact"].contains($0) }) {
                var k = i + 1; while k < n, ["um", "uh", "er"].contains(b[k]) { k += 1 }
                if k > i + 1, ["it's", "it’s", "he's", "he’s", "she's", "she’s", "they're", "they’re"].contains(at(k)) { hold(i, i); hold(k, k + 1) }
            }
            // "the difference between like and love", "Change the label from like to love.", "You use like when you compare things."
            if b[i] == "like", ["between", "from"].contains(at(i - 1)) && ["and", "to", "or"].contains(next) || ["word", "words", "use", "using", "say", "saying"].contains(at(i - 1)) && ["when", "instead", "too", "as", "every", "so"].contains(next) || at(i - 1) == "more" && next == "and" { hold(max(0, i - 1), i + 1) }
            // "The dog has eaten, like, half a shoe."
            if b[i] == "like", i > 0, pause(i - 1) == ",", pause(i) == ",", next == "half" { hold(i, i) }
            // "Not Friday, sorry, Saturday." with no Friday before it
            if b[i] == "not", i > 0, ends[i - 1], !next.isEmpty { let q = piece(i + 1); if pause(q) == ",", q - i < 5, at(q + 1) == "sorry", pause(q + 1) == "," { hold(i, piece(min(n - 1, q + 2))) } }
            // "at three and at five, and at five I just gave up", "not 15, 15 belongs to the dentist"
            if pause(i) == ",", next == "and", i > 1, places.contains(b[i - 1]), at(i + 2) == b[i - 1], at(i + 3) == b[i], pause(i + 3) == nil, people.contains(at(i + 4)) || dets.contains(at(i + 4)) || pause(i + 2) == nil && Polish.isNameLike(words[min(n - 1, i + 4)].text) && words[min(n - 1, i + 4)].text.first?.isUppercase == true { hold(i - 1, i + 4) }
            if pause(i) == ",", next == b[i], figure(i), pause(i + 1) == nil, at(i - 1) == "not" || pause(i - 1) == nil && at(i - 2) == "not", full(at(i + 2)) || ["is", "was"].contains(at(i + 2)) { hold(i - 1, i + 2) }
            // "kiss kiss", "love you, love you"
            if b[i] == "kiss", next == "kiss", ends[min(n - 1, i + 1)] { hold(i, i + 1) }
            if b[i] == "love", next == "you", pause(i + 1) == ",", at(i + 2) == "love", at(i + 3) == "you" { hold(i, i + 3) }
            // "I know, you know, everybody knows."
            if b[i] == "you", next == "know", i > 1, at(i - 1) == "know", at(i - 2) == "i", pause(i - 1) == ",", pause(i + 1) == "," { hold(i - 2, i + 1) }
            // "Pay the driver the driver's fee.", "I gave the cat the cat food."
            if giving.contains(b[i]), pause(i) == nil, dets.contains(next), full(at(i + 2)), at(i + 3) == next, pause(i + 2) == nil, at(i + 4) == at(i + 2) && pause(i + 4) == nil && full(at(i + 5)) || at(i + 4) == at(i + 2) + "'s" { hold(i, i + 5) }
            // "Add 2 and 2", "10 and 10"
            if next == "and", figure(i), at(i + 2) == b[i], pause(i) == nil, pause(i + 1) == nil, i == 0 || !figure(i - 1), !["hundred", "thousand"].contains(at(i + 3)) { hold(i, i + 2) }
            // "between one hundred and one hundred and ten"
            if b[i] == "and", i > 1, figure(i - 2), ["hundred", "thousand"].contains(b[i - 1]), next == b[i - 2], at(i + 2) == b[i - 1], (max(0, i - 2)...i).allSatisfy({ pause($0) == nil }) { hold(i - 2, i + 2) }
            // "I did them last week, I mean the week before."
            if ["last", "this"].contains(b[i]), Held.units.contains(next) || ["week", "month", "year", "night", "day"].contains(next), pause(i + 1) == ",", let k = (i + 2..<min(n, i + 6)).first(where: { b[$0] == "the" }), at(k + 1) == next, ["before", "after"].contains(at(k + 2)), b[(i + 2)..<k].contains(where: { ["mean", "sorry", "no"].contains($0) }) { hold(start(i), k + 2) }
            // "Add eggs and butter. No, scratch that last bit.": how much of it?
            if ["scratch", "delete", "strike", "remove"].contains(b[i]), next == "that", at(i + 2) == "last", i > 1 { let q = start(i) > 0 ? start(start(i) - 1) : 0; if b[q] != "and", b[q..<start(i)].contains("and") { hold(q, i + 3) } }
            // "The hmm in his voice worried me."
            if ["hmm", "um", "uh"].contains(b[i]), i > 0, dets.contains(b[i - 1]), pause(i - 1) == nil, pause(i) == nil && ["in", "on", "from", "at"].contains(next) && next != at(i - 2) || ends[i] { hold(i - 1, i) }
            // "…, we stay in; if it snows, we stay in bed."
            if pause(i) == ";" { var k = i; while k > 0, pause(k - 1) == nil { k -= 1 }; hold(k, i + 1) }
        }
        return out
    }
}
