import Foundation

/// More that was said on purpose: "the login works, the login page works", "if you want to try it, try it for a week", "moved it and moved it and then",
/// "it goes up, up, up", "highlight each um", "don't let the cat scratch that sofa". English only.
extension Stays {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let sounds = set("um uh ah er erm hmm")
    private static let owners = set("the a an my our your his her their this that these those")
    private static let people = set("i you he she we they it")
    private static let letting = set("let lets letting don't doesn't didn't won't can't cannot never to will would could should might may can must did does do")
    private static let speaking = set("are is am do does did what why how who when where can could will would no yes yeah oh okay wait whatever seriously really i you we he she they it's i'm you're that's hello excuse sorry please come stop dude man guys")
    private static let ways = set("up down on off in out more less far further long never always very really please go run push knock bigger smaller higher lower faster slower louder")

    static func meant(_ words: [Word], _ b: [String], pauses: [Character?], ends: [Bool]) -> [ClosedRange<Int>] {
        let n = b.count
        guard n >= 3 else { return [] }
        var out: [ClosedRange<Int>] = []
        func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
        func pause(_ k: Int) -> Character? { k >= 0 && k < n ? pauses[k] : "." }
        func over(_ k: Int) -> Bool { k < 0 || k >= n || ends[k] }
        func start(_ k: Int) -> Int { var s = k; while s > 0, k - s < 60, !ends[s - 1] { s -= 1 }; return s }
        func full(_ w: String) -> Bool { !w.isEmpty && !Polish.isFunctionWord(w) && !Polish.isPlan(w) && !sounds.contains(w) }
        func hold(_ a: Int, _ z: Int) { if a <= z { out.append(max(0, a)...min(n - 1, z)) } }

        for i in 0..<n where !b[i].isEmpty {
            let next = at(i + 1)
            if pause(i) == ",", i > 1, i + 3 < n {
                // The clause before this comma, and the one behind it.
                var p = i; while p > 0, i - p < 9, pause(p - 1) == nil { p -= 1 }
                while p < i, ["and", "so", "but", "well", "okay", "ok", "because", "now"].contains(b[p]) { p += 1 }
                var q = i + 1; while q < n - 1, q - i < 11, pause(q) == nil { q += 1 }
                let old = Array(b[p...i]), new = Array(b[(i + 1)...q])
                func same(_ x: String, _ y: String) -> Bool { x == y || y == x + "'s" }
                let k = zip(old, new).prefix { same($0, $1) }.count
                let tail = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count
                // "The password reset works, the password reset email works": two things. "The report is, the report is late" is one, begun twice.
                if old.count >= 3, new.count > old.count, new.count - old.count <= 3, k >= 1, owners.contains(old[0]), k + tail >= old.count, tail > 0, pause(q) != nil, !Polish.isFunctionWord(old[old.count - 1]), !["wants", "needs", "says", "thinks", "has"].contains(old[old.count - 1]) { hold(p, q) }
                // "They bought bread, and they bought more bread than they could eat"
                if next == "and", old.count >= 3, people.contains(old[0]), full(old[old.count - 1]) {
                    let x = Array(new.dropFirst()), y = zip(old, x).prefix { $0 == $1 }.count
                    if y >= 2, y < old.count, let g = (1...2).first(where: { y + $0 + (old.count - y) <= x.count && x[(y + $0)..<(y + $0 + old.count - y)].elementsEqual(old[y...]) }) { hold(p, i + 1 + y + g + old.count - y) }
                }
                // "I called the bank, I called the bank manager, and nobody could tell me"
                if old.count >= 4, new.count > old.count, new.count - old.count <= 2, k == old.count, people.contains(old[0]), full(old[old.count - 1]), pause(q) == ",", ["and", "but", "so"].contains(at(q + 1)) { hold(p, q) }
                // "If you want to try it, try it for a week", "If you need to call him, call him after lunch"
                let s = start(i), first = b[s..<max(s + 1, min(i, s + 3))].contains(where: { ["if", "when", "whenever", "once", "before", "unless"].contains($0) })
                if first, !b[s..<i].contains(where: { $0 == "," }), let m = (1...4).last(where: { m in i - m > s && i + m < n && b[(i - m + 1)...i].elementsEqual(b[(i + 1)...(i + m)]) }), Kinds.isDoing(b[i + 1]) && !Tidy.helpers.contains(b[i + 1]) || b[i + 1] == "like", people.contains(at(i - m)) || at(i - m) == "to" || at(i - m + 1) == "like" { hold(i - m + 1, i + m) }
                // "Tomatoes in, beans in, a splash of the water"
                if ["in", "out", "off", "on", "done", "up", "down"].contains(b[i]), old.count <= 3, old.count > 1, let j = (i + 2..<max(i + 2, min(n, i + 5))).first(where: { b[$0] == b[i] }), pause(j) != nil, !(i + 1..<j).contains(where: { pause($0) != nil }), full(at(j - 1)), full(at(i - 1)), at(i - 1) != at(j - 1) { hold(p, j) }
                // "Take the second left, then left again, then left again"
                if next == "then", let j = (i + 2..<max(i + 2, min(n, i + 6))).first(where: { b[$0] == "again" }), !(i + 1..<j).contains(where: { pause($0) != nil }) { hold(max(p, i - 1), j) }
            }
            // "I moved it and moved it and then", "they kept talking and talking and"
            if b[i] == "and", pause(i) == nil, i > 0, pause(i - 1) == nil, let m = (1...3).last(where: { m in i - m >= 0 && i + m < n && b[(i - m)..<i].elementsEqual(b[(i + 1)...(i + m)]) }) {
                let v = b[i + 1]
                if m == 1, ["more", "less", "again", "over", "on", "up", "down", "round", "around", "through", "better", "worse", "years", "hours", "days", "weeks", "miles", "never"].contains(v) || m == 1 && v.hasSuffix("er") && v.count > 4 { hold(i - 1, i + 1) }
                if v.hasSuffix("ed") || v.hasSuffix("ing") || Tidy.pasts.contains(v), full(v), pause(i + m) != "…" { hold(i - m, i + m) }
            }
            // "it goes up, up, up until it stops"
            if next == b[i], at(i + 2) == b[i], pause(i) == ",", pause(i + 1) == ",", ways.contains(b[i]) { hold(i - 1, i + 2) }
            // "highlight each um in yellow", "remove every actually", "it shows er instead of the word error", "spelled U M, Um"
            if sounds.contains(b[i]) || ["actually", "basically", "like", "so", "literally", "well", "sorry"].contains(b[i]) {
                if ["each", "every"].contains(at(i - 1)), pause(i - 1) == nil, sounds.contains(b[i]) || ["actually", "basically", "literally", "sorry"].contains(b[i]) || !full(next) || pause(i) != nil { hold(i - 1, i) }
                if sounds.contains(b[i]), pause(i - 1) == nil, next == "instead", at(i + 2) == "of" { hold(i, i) }
            }
            if sounds.contains(b[i]), let l = (2...3).first(where: { l in i - l >= 0 && b[(i - l)..<i].allSatisfy({ $0.count == 1 }) && b[(i - l)..<i].joined() == b[i] }) { hold(i - l, i) }
            // "Don't let the cat scratch that sofa", "you make that rice everyone likes", "make that clear to her"
            if ["scratch", "make", "scrap"].contains(b[i]), next == "that", pause(i) == nil, pause(i + 1) == nil, i + 2 < n {
                let after = at(i + 2), before = b[max(start(i), i - 5)..<i]
                let thing = full(after) && !Polish.isNameLike(words[i + 2].text) && (Kinds.isThing(after) && !Kinds.isDoing(after) || ["clear", "happen", "work", "sure", "easy", "right", "public", "bigger", "smaller", "faster", "possible", "simple", "simpler", "look", "sound", "go"].contains(after))
                if pause(i - 1) == nil, i > 0, thing && (before.contains(where: letting.contains) || people.contains(at(i - 1)) || b[i] == "make") || before.contains(where: { $0 == "let" }) { hold(i, i + 2) }
                else if b[i] == "make", ["clear", "happen", "work", "easy", "public", "possible"].contains(after) { hold(i, i + 2) }
            }
            // "I can't make it, actually, I have a shift", "how they make that, actually, it's lovely": nothing is put right here.
            if b[i] == "make", ["it", "that"].contains(next), i > 0, pause(i - 1) == nil, pause(i) == nil, pause(i + 1) == ",", letting.contains(at(i - 1)) || people.contains(at(i - 1)) || at(i - 1) == "almost" {
                var e = i + 2; while e < n - 1, sounds.contains(b[e]) || ["actually", "well", "sorry", "no", "wait", "i", "mean"].contains(b[e]) && !(b[e] == "i" && at(e + 1) != "mean") { e += 1 }
                if !Polish.isPlan(at(e)) || at(i - 1).hasSuffix("n't") { hold(start(i), min(e, i + 4)) }
            }
            // "The kettle is on, I made tea", "Game on, I'm ready"
            if ["on", "off", "up", "over", "in", "out", "back", "done", "down"].contains(b[i]), pause(i) == ",", pause(i - 1) == nil, ["is", "are", "was", "were"].contains(at(i - 1)) || over(i - 2) && full(at(i - 1)), people.contains(String(next.prefix { $0 != "'" })) { hold(start(i), i + 1) }
            // "We took the car to the carwash", "The pilot from Pilot Mountain"
            if full(b[i]), pause(i) == nil, b[i].count > 2, ["to", "from", "in", "on", "of", "at", "for", "with", "by", "near"].contains(next), pause(i + 1) == nil {
                let j = owners.contains(at(i + 2)) && pause(i + 2) == nil ? i + 3 : i + 2, y = at(j)
                if y.hasPrefix(b[i]), y.count > b[i].count + 2 || y == b[i] && words[j].text.first?.isUppercase == true && words[i].text.first?.isLowercase == true { hold(i - 1, j) }
            }
            // "Meet me at gate 3 at 3", "Page 6 of 6", "on the 5th on the 5th floor"
            if Polish.isNumber(b[i]) || b[i].first?.isNumber == true, pause(i) == nil, ["at", "of", "on"].contains(next), pause(i + 1) == nil {
                let j = at(i + 2) == "the" ? i + 3 : i + 2
                if at(j) == b[i], j == i + 2 ? full(at(i - 1)) : at(i - 2) == next && at(j + 1) == "floor" { hold(i - 1, j) }
            }
            // "I have one sister, actually a twin", "a hobby, actually a small business now", "the red shirt, actually the whole outfit"
            if b[i] == "actually", pause(i) == nil, pause(i - 1) == ",", ["a", "an", "the"].contains(next), i > 2, i + 2 < n {
                let s = start(i), z = (i + 2..<max(i + 2, min(n, i + 7))).first { pause($0) != nil } ?? i + 2
                if next != "the" && at(i - 2) == "one" || b[z] == "now" && at(i - 1) != "now" || ["whole", "entire"].contains(at(i + 2)) && !b[s..<i].contains(where: { ["whole", "entire", "half"].contains($0) }) { hold(s, z) }
            }
            // "Taste it, taste it again", "Stir it, stir it until it thickens"
            if pause(i) == ",", i > 0, over(i - 2) || over(i - 3), let m = over(i - 2) ? 2 : 3 as Int?, i + m < n, b[(i - m + 1)...i].elementsEqual(b[(i + 1)...(i + m)]), pause(i + m) == nil {
                let after = at(i + m + 1)
                if m == 2, Kinds.isDoing(b[i - 1]), ["again", "until", "till", "twice", "once", "slowly", "well", "carefully", "properly"].contains(after) { hold(i - 1, i + 3) }
            }
            // "We don't want a discount, no, we want a refund.": the one against the other.
            if ["no", "actually"].contains(b[i]), pause(i) == ",", pause(i - 1) == ",", i > 3, people.contains(next), pause(i + 1) == nil {
                let s = start(i), z = (i + 1..<n).first { pause($0) != nil } ?? n - 1
                if b[s] == next, at(s + 1).hasSuffix("n't") && at(s + 1) != "can't" || at(s + 1) == "never", !(s..<(i - 1)).contains(where: { pause($0) != nil }), !b[(i + 1)...z].contains(where: { $0.hasSuffix("n't") || ["not", "never"].contains($0) }) { hold(s, z) }
            }
            // "The trouble with Janet is, she means it"
            if b[i] == "is", pause(i) == ",", people.contains(String(next.prefix { $0 != "'" })), b[start(i)..<i].contains(where: { ["thing", "problem", "trouble", "point", "truth", "issue", "question", "catch", "reality", "idea", "difference", "deal", "downside", "fact"].contains($0) }) { hold(i, i + 1) }
            // "Tell Anna Anna's mother called."
            if next == b[i] + "'s" || next == b[i] + "’s", pause(i) == nil, i > 0, words[i].text.first?.isUppercase == true, ["tell", "told", "give", "gave", "ask", "asked", "show", "showed", "send", "sent", "bring", "brought", "get", "buy", "bought", "remind", "reminded", "pay", "paid", "hand"].contains(b[i - 1]) { hold(i, i + 1) }
            // "I will never, never forget that day", "Anything, anything but a handshake"
            if next == b[i], pause(i) == ",", ["never", "anything", "always", "nothing", "everything"].contains(b[i]), pause(i + 1) == nil || pause(i + 1) == "," { hold(i, i + 1) }
            // "Sign here, here, and initial there"
            if ["here", "there"].contains(b[i]), next == b[i], pause(i) == ",", pause(i + 1) == ",", i > 0, pause(i - 1) == nil, at(i + 2) == "and" { hold(i - 1, i + 2) }
            // "Rose is a rose is a rose", "Year on year on year", "one thing after another thing after another"
            if full(b[i]), pause(i) == nil, ["is", "on", "after", "by", "upon", "to", "means"].contains(next), pause(i + 1) == nil {
                for g in 1...2 where i + 2 * g + 2 < n && b[(i + 1)..<(i + 1 + g)].elementsEqual(b[(i + 2 + g)..<(i + 2 + 2 * g)]) && b[i + 1 + g] == b[i] && b[i + 2 + 2 * g] == b[i] && !(i..<(i + 2 + 2 * g)).contains(where: { pause($0) != nil }) { hold(i, i + 2 + 2 * g) }
                if next == "after", at(i + 2) == "another", at(i + 3) == b[i], at(i + 4) == "after", at(i + 5) == "another" { hold(i, i + 5) }
            }
            // "Next item toothpaste, next item shampoo"
            if b[i] == "next", ["item", "point", "line", "bullet"].contains(next), b.indices.contains(where: { $0 != i && b[$0] == "next" && at($0 + 1) == next }) { hold(i, i + 1) }
            // "Two adults, three children. No, two dogs."
            if b[i] == "no", i > 3, over(i - 1), Polish.isNumber(next), full(at(i + 2)), pause(i + 2) != nil {
                let old = b[start(i - 1)..<i], what = old.indices.filter { $0 > old.startIndex && Polish.isNumber(b[$0 - 1]) && full(b[$0]) }
                if what.count > 1, !old.contains(where: { Repair.stem($0) == Repair.stem(at(i + 2)) }) { hold(start(i - 1), i + 2) }
            }
            if b[i] == "make", next == "that", i > 0, pause(i - 1) == nil, pause(i) == nil, pause(i + 1) == nil, people.contains(at(i - 1)), full(at(i + 2)) { hold(i - 1, i + 2) }
            // "All she does does the job", "what it is is a mess"
            if next == b[i], pause(i) == nil, ["does", "is", "did", "was"].contains(b[i]), people.contains(at(i - 1)), ["all", "what", "everything"].contains(at(i - 2)), !["is", "was", "isn't"].contains(at(i + 2)) { hold(i - 2, i + 1) }
            // "it was really soft, really soft, then the garlic"
            if ["really", "very", "so", "too"].contains(b[i]), pause(i) == nil, pause(i + 1) == ",", at(i + 2) == b[i], at(i + 3) == next, full(next), pause(i + 2) == nil { hold(i, i + 3) }
            // "please I'm begging you, when you borrow it, …"
            if b[i] == "i'm", next.hasSuffix("ing"), at(i + 2) == "you", pause(i + 2) == ",", ["when", "if", "before", "after", "while"].contains(at(i + 3)) { hold(i, i + 3) }
            // "tea or rather have something cold", "or rather than wait"
            if b[i] == "or", next == "rather", pause(i) == nil, pause(i + 1) == nil, at(i + 2) == "than" || pause(i - 1) == nil && ["have", "go", "stay", "be", "not", "do", "take", "wait", "get", "eat", "drink", "walk", "drive", "keep"].contains(at(i + 2)) && b[start(i)..<i].contains(where: { $0.hasSuffix("'d") || $0 == "would" }) { hold(i - 1, i + 2) }
            // "She was like are you serious and I was like completely serious"
            if b[i] == "like", pause(i) == nil || pause(i) == ",", pause(i - 1) == nil, ["was", "were", "is", "am", "are", "be", "i'm", "he's", "she's", "they're", "all"].contains(at(i - 1)), !(pause(i) == "," && i > 1 && next == b[i - 2] && at(i + 2) == b[i - 1] && at(i + 3) == "like"), !(i > 4 && b[i - 3] == "like" && pause(i - 3) == "," && b[i - 5] == b[i - 2] && b[i - 4] == b[i - 1]), speaking.contains(String(next.prefix { $0 != "'" })) || speaking.contains(next) || b.indices.contains(where: { $0 != i && b[$0] == "like" && ["was", "were"].contains(at($0 - 1)) }) { hold(i - 1, i + 1) }
            // "Is the file on the server? I mean the new one."
            if b[i] == "i", ["mean", "meant"].contains(next), i > 0, over(i - 1), ["the", "that", "this"].contains(at(i + 2)), let o = (i + 3..<max(i + 3, min(n, i + 7))).first(where: { ["one", "ones"].contains(b[$0]) }), over(o) || pause(o) != nil, !b[start(i - 1)..<i].contains(where: { ["one", "ones"].contains($0) }) { hold(i - 1, o) }
            // "The parts would come on Monday. No parts on Monday. No parts on Tuesday either."
            if b[i] == "no", over(i - 1), pause(i) == nil, full(next), !["wait", "sorry", "actually", "scratch", "make", "hang", "hold"].contains(next) {
                var z = i; while z < n - 1, !ends[z] { z += 1 }
                let said = i > 0 && b[start(i - 1)..<i].contains(next)
                if at(z + 1) == "no" && at(z + 2) == next || b[z] == "either" || said && Polish.isPlan(b[z]) && at(i - 1) == b[z] { hold(max(0, i - 1), z) }
            }
            // "We'll do it small small", "come now now", "it's the same same", "walk slow slow", "Sit sit, don't get up"
            if next == b[i], pause(i) == nil, pause(i + 1) != nil, i > 0, ["small", "now", "same", "slow", "quick", "far", "long", "true", "fine", "sharp"].contains(b[i]), !sounds.contains(at(i - 1)) { hold(i, i + 1) }
            if next == b[i], pause(i) == nil, over(i - 1), pause(i + 1) == ",", ["sit", "eat", "come", "go", "wait", "stop", "look", "run", "easy", "careful"].contains(b[i]) { hold(i, i + 1) }
            if next == b[i], b[i] == "same", at(i + 2) == "as" { hold(i, i + 1) }
            // "Our team is IS for improvement"
            if next == b[i], pause(i) == nil, b[i].count > 1, words[i + 1].text.prefix(b[i].count).allSatisfy(\.isUppercase), words[i].text.contains(where: \.isLowercase) { hold(i, i + 1) }
            // "I think it was the the in the title that they got wrong"
            if next == b[i], pause(i) == nil, Polish.isFunctionWord(b[i]), at(i + 2) == "in", b[(i + 3)..<max(i + 3, min(n, i + 7))].contains(where: { ["title", "headline", "sentence", "text", "name", "heading", "subject", "caption", "slogan", "logo", "paragraph"].contains($0) }) { hold(i, i + 2) }
        }
        return out
    }
}
