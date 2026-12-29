import Foundation

/// Words that sound like a correction and are none: a reason ("can we do four? Scratch that, four is school pickup"), a quote ("the error says sorry, something went wrong"),
/// an apology ("sorry Mum"), a word that has to be there twice ("leave the heating on on Friday"). English only.
extension Stays {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let sounds = set("um uh ah er erm hmm")
    private static let firstOwners = set("the my our your his her their this that")
    private static let withParticle = ["on": set("leave leaves left leaving keep keeps kept keeping turn turns turned turning switch switched put stay stays staying log logs logged"), "in": set("hand hands handed fill filled drop drops dropped pop call called"),
                                       "off": set("leave turn turned switch switched take takes took drop dropped"), "over": set("carry carries carried hand handed"), "out": set("hand handed take fill filled move moved send sent"), "up": set("put pick picked bring wake woke end")]
    private static let shown = set("message error sign title slogan caption headline tagline line scene joke guy someone somebody woman man voice button banner label sticker poster shirt mug screen popup email subject")
    private static let calls = set("wait no sorry oh actually hold hang scratch um uh oops well")
    private static let family = set("mum mom dad mama papa mate guys love everyone everybody all folks team nan gran grandma grandpa honey babe darling bro dude boss sir madam")

    static func reasons(_ words: [Word], _ b: [String], pauses: [Character?], ends: [Bool]) -> [ClosedRange<Int>] {
        let n = b.count
        guard n >= 3 else { return [] }
        var out: [ClosedRange<Int>] = []
        func at(_ k: Int) -> String { k >= 0 && k < n ? b[k] : "" }
        func pause(_ k: Int) -> Character? { k >= 0 && k < n ? pauses[k] : "." }
        func over(_ k: Int) -> Bool { k < 0 || k >= n || ends[k] }
        func start(_ k: Int) -> Int { var s = k; while s > 0, k - s < 60, !ends[s - 1] { s -= 1 }; return s }
        func end(_ k: Int) -> Int { var e = k; while e < n - 1, e - k < 60, !ends[e] { e += 1 }; return e }
        func full(_ w: String) -> Bool { !w.isEmpty && !Polish.isFunctionWord(w) && !Polish.isPlan(w) && !sounds.contains(w) }
        // A hesitation inside may still go.
        func hold(_ a: Int, _ z: Int) { for k in max(0, a)..<(min(n - 1, z) + 1) where !sounds.contains(b[k]) { out.append(k...k) } }
        // Something in it says what happens.
        func says(_ a: Int, _ z: Int) -> Bool {
            (a...z).contains { k in k > a && (["is", "was", "are", "were", "has", "have", "had", "can", "will", "did", "does", "do"].contains(b[k]) && k < z || b[k].hasSuffix("ed") && b[k].count > 3 || Tidy.pasts.contains(b[k])) }
        }
        func doing(_ w: String) -> Bool {
            if ["is", "was", "has", "can", "isn't", "won't", "needs", "opens", "closes", "shuts", "starts", "finishes", "ends"].contains(w) { return true }
            return w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") && !Polish.isPlan(w) && Kinds.isDoing(String(w.dropLast())) && !Kinds.isThing(String(w.dropLast()))
        }

        for i in 0..<n where !b[i].isEmpty {
            let next = at(i + 1)
            if i > 0, pause(i - 1) != nil, ["wait", "no", "sorry", "oh", "actually", "hold", "hang", "scratch", "strike"].contains(b[i]) {
                var e = i, strong = false, strike = false
                while e < n {
                    if ["hold on", "hang on", "scratch that", "strike that"].contains(at(e) + " " + at(e + 1)) { strike = strike || at(e + 1) == "that"; e += 2; strong = true } else if b[e] == "wait" { e += 1; strong = true } else if ["no", "sorry", "oh", "actually", "but"].contains(b[e]) || sounds.contains(b[e]) { e += 1 } else { break }
                }
                if strong, e + 1 < n {
                    // "You don't need to send it back, actually hold on, please do keep the box"
                    if b[e] == "please", !b[start(i - 1)..<i].contains("please") { hold(start(i - 1), e) }
                    // The sentence it speaks about: this one, or the one before the stop.
                    let s = start(i - 1), old = b[s..<i], v = b[e], verb = at(e + 1), z = end(e)
                    func has(_ x: String) -> Bool { old.contains(x) }
                    let base = v.hasSuffix("'s") ? String(v.dropLast(2)) : v
                    // "can we move it to four? Scratch that, four is school pickup", "Tuesday? Wait, Tuesday's my late shift"
                    if Polish.isPlan(base), has(base), v != base && !Polish.isPlan(verb) || ["is", "was", "isn't"].contains(verb) { hold(s, z) }
                    // "pick her up from netball at five, wait, netball finishes at quarter to six"
                    let t = firstOwners.contains(v) ? e + 1 : e, thing = at(t), does = at(t + 1)
                    if full(thing), thing.count > 2, pause(t) == nil, doing(does), let k = (s..<i).last(where: { b[$0] == thing }), !(s..<i).contains(where: { b[$0] == thing && at($0 + 1) == does }), !(strike && (k == s + 1 || pause(k - 2) != nil && at(k - 1) == v)) { hold(s, z) }
                    // "Can we do lunch at one? Scratch that, I've got the optician."
                    if ["i've", "we've"].contains(v) && verb == "got" || ["i", "we"].contains(v) && verb == "have" && at(e + 2) != "to", pause(i - 1) == "?" || ["let's", "can", "could", "shall"].contains(at(s)), !has(v) || !has(verb) { hold(s, z) }
                    // "call me at six, wait, you're at yoga at six, make it seven"
                    if ["you're", "he's", "she's", "they're", "i'm", "we're"].contains(v), ["at", "in", "on", "off", "out", "away", "busy", "working", "still"].contains(verb), !has(v), !has(String(v.prefix { $0 != "'" }) + " " + verb) { hold(s, (e..<z).first { pause($0) != nil } ?? z) }
                }
            }
            // "Your mother called. Your mother called again.": a whole sentence, and then one that says more. "Keep the change. No, no, keep the change."
            if over(i - 1), let k = (i..<min(n - 1, i + 9)).first(where: { over($0) }), k > i, pause(k) == "." || pause(k) == "!", !(i..<k).contains(where: { pause($0) != nil }) {
                var q = k + 1, no = false
                while q < n, ["no", "really", "seriously", "honestly", "please", "yes", "again", "and", "oh"].contains(b[q]), b[q] != b[i] { no = no || b[q] == "no"; q += 1 }
                let len = k - i + 1, z = q + len - 1, last = b[k]
                if z < n, b[q...z].elementsEqual(b[i...k]), !(q..<z).contains(where: { pause($0) != nil }) {
                    let ended = full(last) || Tidy.closing.contains(last) || ["me", "it", "him", "her", "them", "us", "again", "here", "there"].contains(last)
                    if no { hold(i, z) }
                    else if q == k + 1, !over(z), len >= 3, ended, !Polish.isPlan(last), says(i, k) { hold(i, z) }
                }
            }
            // "he rings it and rings it and rings it until his hands bleed"
            for k in 1...3 where i + 3 * k + 1 < n && at(i + k) == "and" && at(i + 2 * k + 1) == "and" && full(b[i]) && b[i..<(i + k)] == b[(i + k + 1)..<(i + 2 * k + 1)] && b[i..<(i + k)] == b[(i + 2 * k + 2)..<min(n, i + 3 * k + 2)] { hold(i, i + 3 * k + 1) }
            // "at five to six, five to six, and says": a time said twice, with a pause after both.
            for k in 2...4 where i + 2 * k <= n && pause(i + k - 1) == "," && pause(i + 2 * k - 1) != nil && b[i..<(i + k)] == b[(i + k)..<(i + 2 * k)] && ["to", "past"].contains(where: b[i..<(i + k)].contains) && b[i..<(i + k)].allSatisfy({ Polish.isNumber($0) || ["half", "quarter", "to", "past", "a"].contains($0) }) { hold(i, i + 2 * k - 1) }
            // "Come in, come in, the soup is getting cold", "Hurry up, hurry up"
            if pause(i - 1) != nil, pause(i) == nil, pause(i + 1) != nil, at(i + 2) == b[i], at(i + 3) == next, pause(i + 3) != nil, full(b[i]) || ["come", "go", "get", "keep", "do"].contains(b[i]), ["in", "on", "up", "down", "back", "over", "out", "off", "away", "along", "inside", "closer", "quick", "here", "it"].contains(next) { hold(i, i + 3) }
            // "no wait staff were available", "there's no wait list", "we had no wait at all"
            if b[i] == "no", next == "wait", pause(i) == nil, pause(i + 1) == nil {
                let x = at(i + 2), had = over(i - 1) || ["there's", "there", "is", "was", "have", "has", "had", "with", "got", "be", "were", "are"].contains(at(i - 1))
                if ["staff", "time", "times", "fee", "fees"].contains(x) || had && (["list", "lists", "needed", "necessary", "queue"].contains(x) || x == "at" && at(i + 3) == "all") { hold(over(i - 1) ? i : i - 1, x == "at" ? i + 3 : i + 2) }
            }
            // "write um as a word", "every er and ah", "the ER at the hospital", "his only answer was um, followed by a long silence"
            if sounds.contains(b[i]) {
                func keep(_ a: Int, _ z: Int) { out.append(max(0, a)...min(n - 1, z)) }
                if pause(i) == nil, next == "as", ["a", "the", "one"].contains(at(i + 2)) { keep(i, i) }
                if pause(i - 1) == nil, pause(i) == ",", ["was", "is"].contains(at(i - 1)), next == "followed" { keep(i - 1, i + 1) }
                if b[i] == "er", pause(i - 1) == nil, ["the", "an"].contains(at(i - 1)), over(i) || i == n - 1 || pause(i) == nil && ["at", "in", "on", "is", "was", "with", "for", "and", "again", "tonight", "last", "yesterday", "because", "after", "until", "doctor", "nurse", "room", "visit"].contains(next) { keep(i - 1, i) }
                if pause(i) == nil, next == "and", sounds.contains(at(i + 2)), pause(i - 1) == nil, ["every", "each", "all", "any", "the", "your", "my", "his", "her", "those", "these", "delete", "remove", "cut"].contains(at(i - 1)) { keep(i, i + 2) }
            }
            // "and by still I mean still"
            if b[i] == "by", ["and", "but"].contains(at(i - 1)) || over(i - 1), let k = (i + 2..<max(i + 2, min(n - 2, i + 6))).first(where: { b[$0] == "i" && b[$0 + 1] == "mean" && b[$0 + 2] == next }), !b[(i + 1)..<k].contains(where: { Polish.isPlan($0) }) { hold(i, k + 2) }
            // "and then I'm free so give me half an hour"
            if b[i] == "so", i > 1, pause(i - 1) == nil, pause(i) == nil, next.count > 2, Lists.isChore(next), full(at(i - 1)) { hold(i, i + 1) }
            // "thank you thank you, you've saved my life"
            if b[i] == "thank", next == "you", at(i + 2) == "thank", at(i + 3) == "you", pause(i + 1) == nil { hold(i, i + 3) }
            if b[i] == "i", ["love", "miss"].contains(next), at(i + 2) == "you", pause(i + 2) == ",", at(i + 3) == "i", at(i + 4) == next, at(i + 5) == "you", pause(i + 5) != nil || i + 5 == n - 1 { hold(i, i + 5) }
            // "Kemi kept saying we'll be fine we'll be fine", "the kids asked are we there yet, are we there yet, every five minutes"
            if ["saying", "shouting", "shouted", "shouts", "chanting", "chants", "singing", "sings", "sang", "screaming", "screamed", "yelling", "yelled", "yells", "repeating", "begging", "says", "said", "asked", "reads"].contains(b[i]), pause(i) == nil,
               let m = (1...7).last(where: { m in i + 2 * m < n && b[(i + 1)...(i + m)].elementsEqual(b[(i + m + 1)...(i + 2 * m)]) && !(i + 1..<i + m).contains { pause($0) != nil } }), m > 2 || full(at(i + m)) {
                let z = i + 2 * m
                if over(z) || z == n - 1 || pause(z) != nil || ["until", "every", "while", "when", "and", "all", "over", "again", "before", "for"].contains(at(z + 1)) || b[i] == "reads" && b[start(i)..<i].contains(where: { shown.contains($0) || $0 == "sign" }) { hold(i, z) }
            }
            // "I want it done today. I want it done today.", "knock three times, knock three times, then wait", "lock the gate, lock the gate", "on purpose, on purpose"
            if let m = (2...8).last(where: { m in i + 2 * m <= n && pause(i + m - 1) != nil && b[i..<(i + m)].elementsEqual(b[(i + m)..<(i + 2 * m)]) && !(i..<i + m - 1).contains { pause($0) != nil } }) {
                let z = i + 2 * m - 1, said = b[i..<(i + m)], fresh = over(i - 1) || pause(i - 1) != nil, shut = over(z) || z == n - 1
                if fresh, shut, m > 3, over(i + m - 1), over(i - 1), said.starts(with: ["i", "want"]) || said.starts(with: ["i", "need"]) || said.contains("never") { hold(i, z) }
                if pause(z) != nil || shut, b[i] == "every" && m > 2 || ["on purpose", "a lot", "so much"].contains(said.joined(separator: " ")) { hold(i, z) }
                if fresh, shut, m > 2, said.contains("still") { hold(i, z) }
                if fresh, m > 2, said.last == "times" || shut && b[..<i].contains("told") && Lists.isChore(b[i]) { hold(i, z) }
            }
            if ["late", "far", "never"].contains(b[i]), next == b[i], pause(i) == ",", pause(i + 1) == ",", pause(i - 1) == nil { hold(i, i + 1) }
            // "so he's, what, 28", "that gives me, what, nine weeks"
            if b[i] == "what", pause(i - 1) == ",", pause(i) == ",", i > 0, Polish.isNumber(next) || ["like", "about", "maybe", "a", "half"].contains(next) { hold(i - 3, i + 1) }
            // "leave the heating on on Friday", "hand it in in March"; "are you coming on on Sunday" is a slip
            if next == b[i], pause(i) == nil, pause(i + 1) == nil, let verbs = withParticle[b[i]], Polish.isMonthOrDay(at(i + 2)) || ["nights", "weekends", "weekdays", "mondays", "tuesdays", "wednesdays", "thursdays", "fridays", "saturdays", "sundays", "peak", "christmas", "winter", "summer", "spring", "autumn"].contains(at(i + 2)), b[max(start(i), i - 4)..<i].contains(where: verbs.contains) { hold(i - 1, i + 2) }
            // "and May may bring the gazebo"
            if next == b[i], ["may", "will", "mark", "bill", "grant", "chase", "drew", "rob", "sue", "pat"].contains(b[i]), pause(i) == nil, !over(i - 1), words[i].text.first?.isUppercase == true, words[i + 1].text.first?.isLowercase == true { hold(i, i + 2) }
            // "bye bye love you love you", "more more more"
            if ["love", "miss"].contains(b[i]), next == "you", at(i + 2) == b[i], at(i + 3) == "you", pause(i + 1) == nil { hold(i, i + 3) }
            if next == b[i], at(i + 2) == b[i], pause(i) == nil, pause(i + 1) == nil, ["more", "no", "yes", "very", "ha", "bye", "go", "really", "beep", "knock", "blah", "woof", "never", "please", "push", "many", "nope", "nah", "yep", "hello"].contains(b[i]) { hold(i, i + 2) }
            // "Her catchphrase is like like like"
            if next == b[i], b[max(start(i), i - 4)..<i].contains(where: { ["catchphrase", "catchphrases", "chorus", "lyrics", "chant", "slogan"].contains($0) }) || pause(i) == "," && b[start(i)..<i].contains(where: { ["slogan", "motto", "tagline"].contains($0) }) { hold(i - 1, i + 2) }
            // "Type the word the twice, the the, so I can show it", "the band The The"
            if next == b[i], ["the", "a", "an", "is", "to", "and", "of"].contains(b[i]), pause(i) == nil {
                let told = b[start(i)..<i].contains(where: { ["word", "words", "typo", "typos", "written", "spelled", "type", "typed", "wrote", "title", "band", "sign"].contains($0) })
                // "On the sign it says to the the station"
                if told, b[max(start(i), i - 4)..<i].contains("says"), b[start(i)..<i].contains("sign") || b[start(i)..<i].contains("title") { hold(start(i), i + 2) }
                if told, pause(i + 1) != nil || over(i + 1) || ["twice", "instead", "in", "where", "when"].contains(at(i + 2)) { hold(start(i), i + 1) }
                if b[i] == "the", i > 0, !over(i - 1), words[i].text.hasPrefix("The"), words[i + 1].text.hasPrefix("The") { hold(i - 1, i + 1) }
            }
            // "I bought fresh basil, I want to make it Friday"
            if b[i] == "make", next == "it", pause(i) == nil, pause(i + 1) == nil, Polish.isPlan(at(i + 2)), pause(i - 1) == nil, i > 0, ["to", "will", "let's", "should", "could", "can"].contains(at(i - 1)) || at(i - 1).hasSuffix("'ll"), !b[start(i)..<i].contains(where: { Polish.isPlan($0) && (Polish.isNumber($0) == Polish.isNumber(at(i + 2))) && !["one", "ones", "half", "quarter"].contains($0) }) { hold(i - 2, i + 2) }
            // "You click save and click save again"
            if b[i] == "and", pause(i) == nil, i > 1, pause(i - 1) == nil || pause(i - 1) == ",", let m = (1...4).last(where: { m in i - m >= 0 && i + m < n && b[(i - m)..<i].elementsEqual(b[(i + 1)...(i + m)]) && !(i + 1..<i + m).contains { pause($0) != nil } }), pause(i + m) == nil {
                let after = at(i + m + 1)
                if ["again", "twice"].contains(after) || m > 1 && ["with", "from", "until", "till", "every", "all"].contains(after) && (full(at(i + m)) || ["it", "him", "her", "them", "me", "us"].contains(at(i + m))) { hold(i - m, i + m + 1) }
            }
            // "My doctor, well, doctor, my cousin who studied biology"
            if ["well", "okay", "ok"].contains(b[i]), i > 0, pause(i - 1) == ",", pause(i) == ",", next == at(i - 1), pause(i + 1) != nil, full(next) { hold(i - 2, i + 1) }
            // "The error message literally says sorry, something went wrong, no, try again, and that comma …"
            if ["says", "saying", "reads", "said", "say", "was", "is", "be"].contains(b[i]), pause(i) == nil, calls.contains(next), !(["was", "is", "be"].contains(b[i]) && next == "no" && pause(i + 1) == nil) {
                let from = max(start(i), i - 7), z = end(i)
                if b[from..<i].contains(where: shown.contains) || b[start(i)..<i].contains(where: { ["slogan", "title", "caption", "headline", "tagline"].contains($0) }) {
                    let stop = (i + 1..<max(i + 1, z)).first(where: { pause($0) == "," && ["and", "but", "so", "which"].contains(at($0 + 1)) }) ?? z
                    hold(i, stop)
                }
            }
            // "a guy saying Monday, no, Tuesday, no, Wednesday, and we cut before he decides"
            if ["saying", "says"].contains(b[i]), b[max(start(i), i - 5)..<i].contains(where: { ["guy", "someone", "somebody", "woman", "man", "scene", "joke", "voice", "character", "actor"].contains($0) }) {
                let z = end(i), stop = (i + 1..<max(i + 1, z)).first(where: { pause($0) == "," && ["and", "but", "so", "which"].contains(at($0 + 1)) }) ?? z
                if (i + 1..<stop).filter({ b[$0] == "no" && pause($0 - 1) != nil }).count > 1 { hold(i, stop) }
            }
            // "I know that Lotte told the press, sorry Lotte.", "sorry Mum"
            if b[i] == "sorry", i > 0, pause(i - 1) != nil, pause(i) == nil, pause(i + 1) != nil || i + 2 >= n, family.contains(next) || Polish.isNameLike(at(i + 1).isEmpty ? "" : words[i + 1].text) && b[0..<i].contains(next) { hold(i - 1, i + 1) }
            // "I think Paavo is right, sorry Paavo for shouting"
            if b[i] == "sorry", pause(i) == nil, i + 3 < n, words[i + 1].text.first?.isUppercase == true, Polish.isNameLike(words[i + 1].text), pause(i + 1) == nil, ["for", "about"].contains(at(i + 2)) || at(i + 2) == "that", b[0..<i].contains(next) || at(i + 3).hasSuffix("ing") { hold(max(start(i), i - 5), i + 3) }
            // "What the problem is is that nobody owns it"; in "what happened is is that" one of them is a slip
            if b[i] == "is", next == "is", pause(i) == nil, pause(i - 1) == nil, let k = (max(start(i), i - 8)..<i).last(where: { b[$0] == "what" }), k + 1 < i, firstOwners.contains(b[k + 1]) || ["it", "he", "she", "a", "an"].contains(b[k + 1]) { hold(i, i + 1) }
            // "I had had three coffees before the pitch"
            if b[i] == "had", next == "had", pause(i) == nil, pause(i + 1) == nil, Polish.isNumber(at(i + 2)) || ["enough", "no", "some", "many", "much", "plenty", "too"].contains(at(i + 2)) || ["a", "the"].contains(at(i + 2)) && b[(i + 3)..<max(i + 3, end(i) + 1)].contains(where: { ["before", "when", "until", "by", "already"].contains($0) }) { hold(i - 1, i + 2) }
            // "a proper break, like when we were kids"
            if b[i] == "like", pause(i - 1) == ",", i > 0, pause(i) == nil, ["to", "when", "if", "in", "at", "on", "for", "with", "from"].contains(next) { hold(i - 1, i + 1) }
            // "firstly I fetch the van secondly I load the boxes"
            if ["firstly", "secondly", "thirdly", "fourthly", "lastly"].contains(b[i]), ["i", "we", "you", "he", "she", "they"].contains(next), pause(i) == nil || pause(i) == "," { hold(i + 1, i + 1) }
        }
        return out
    }
}
