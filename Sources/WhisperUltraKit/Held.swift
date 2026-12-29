import Foundation

/// Words that look like a slip, a filler or a correction but mean something: "Just so you know", "Return only JSON, no markdown",
/// "Knock, wait, then go in", "When I say soon, I mean today", "He's in the ER", "a win win", "Log in in the morning".
/// Nothing may take these out, and none of them takes anything back. English only.
enum Held {
    typealias Word = LiveTranscript.Word
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    private static let knowing = set("so all as if do did does what how that once unless before because since someone anyone anybody somebody everyone everything everybody people person name names devil one ones thing things think thinks thought assume assumes hope hopes know knows say says when whether until than guess suppose sure glad")
    private static let asking = set("who what how where why when whose which that")
    private static let telling = set("said says say saying shouted shouts asked yelled replied answered screamed whispered thought goes told")
    private static let being = set("is was were are be am he's she's it's they're we're i'm you're that's isn't wasn't")
    private static let notNew = set("later more less longer sooner earlier thanks problem problems worries need rush idea way matter doubt pressure hurry fewer bigger smaller one other such")
    private static let cues = set("no wait sorry actually oops nope correction scratch rather hold hang")
    private static let sounds = set("um uh uhm umm er erm ah hmm hm mm")
    static let far = set("outside inside north south east west upstairs downstairs left right top bottom front back on off")
    private static let doubles = set("testing win tut night chop hush aye pom yo tom baa mahi choo knock gado tuk piri peri lomi bon ha beep tick woof quack honk ding boo dum din pee poo wee tsk rah cha mai tai dik twenty fifty moo nana tiki bora")
    private static let particles = set("log logs logged logging sign signed signing turn turns turned turning put puts putting come comes came coming go goes went going gone get gets got getting let lets hand handed stay stayed staying work works worked working move moved moving check checked checking step stepped call called keep kept jump jumped bring brought carry carried hold drop dropped dropping join joined tune plug plugged fill filled kick give gave walk walked walking pass passed stop stopped stand stood look looked looking talk talked talking speak hang hung run ran live lived lives sit sat rely relied agree agreed focus switch switched leave left been try tried break broke send sent settle weigh add added build built count depend depends zoom pop popped")
    private static let groups: [Set<String>] = [set("is was are were am will be"), set("can could should will would may might must"), set("have has had")]
    private static let emphatic = set("mirror remember please help wait stop look listen run go hurry never always quick careful easy slowly congratulations")
    private static let wholeOnes = set("whatever whoever wherever however whichever everything everyone all what who anything")
    private static let fixed: [[String]] = ["do or do not", "so what so be it", "why oh why", "we will we will rock", "new york new york", "who knows who knows", "can you hear me can you hear me now", "you do you", "maybe maybe not", "i repeat", "how do i put this", "how do i put it", "how should i put this", "how should i put it", "how do i say this", "how shall i put it", "yes or no", "yes and no", "uh oh", "uh huh", "mm hmm", "mm hm", "oh well", "oh no", "of course", "far far away", "long long time", "come what may", "i know i know him"].map { $0.split(separator: " ").map(String.init) }

    private static let subjects = set("i you he she we they it")
    private static let likened = set("look looks looked looking feel feels felt feeling smell smells smelled sound sounds sounded seem seems seemed taste tastes tasted")
    private static let can = set("can could will would shall should must may might can't cannot couldn't won't wouldn't shouldn't mustn't isn't aren't wasn't weren't don't doesn't didn't haven't hasn't")
    private static let prepositions = set("to in on at for from with by into about of under over near off up out down")
    private static let asides = set("fair honest clear precise exact frank blunt sure")
    static let digits = set("zero oh one two three four five six seven eight nine double triple")
    private static let conditions = set("with without if when in by more longer less including plus after before")
    private static let callNames = set("rose mark grace pat drew jack sue chase hope bill frank")
    static let units = set("hour hours minute minutes min mins second seconds day days week weeks month months year years foot feet inch inches pound pounds ounce ounces kilo kilos kilogram kilograms gram grams kilometer kilometers kilometre kilometres meter meters metre metres centimeter centimeters centimetre centimetres mile miles km cm mm yard yards cup cups tablespoon tablespoons teaspoon teaspoons liter liters litre litres tablet tablets pill pills slice slices dollar dollars cent cents euro euros degree degrees percent buck bucks rupee rupees glass glasses bottle bottles gallon gallons pint pints spoon spoons spoonful")

    /// The word that does something, when a sentence of its own begins at `e`: "the twist [got] me", "that [looks] amazing", "seven [are] coming".
    /// Nil for a phrase ("the red one", "the guy who called") and for one that begins with "I" or "we".
    static func verb(_ words: [Word], _ b: [String], _ e: Int, _ stop: Int) -> Int? {
        guard e < stop else { return nil }
        if ["that's", "there's", "what's"].contains(b[e]) || b[e].hasSuffix("'s") && ["that", "this", "there"].contains(where: { b[e].hasPrefix($0) }) { return e }
        let tags = Kinds.of(words[e..<stop].map(\.text)), alone = set("that this these those there mine yours ours theirs everyone everybody nobody someone somebody nothing everything")
        func does(_ k: Int) -> Bool {
            if Tidy.helpers.contains(b[k]) || can.contains(b[k]) || being.contains(b[k]) { return true }
            if b[k].hasSuffix("ing") || Polish.isFunctionWord(b[k]) || Polish.isPlan(b[k]) { return false }
            return tags[k - e] == .verb && (k + 1 < stop || Tidy.pasts.contains(b[k]) || b[k].hasSuffix("ed")) && (Tidy.pasts.contains(b[k]) || b[k].hasSuffix("s") || b[k].hasSuffix("ed") || b[k] == "got" || b[k] == "did" || Polish.isPlural(b[k - 1]))
        }
        if alone.contains(b[e]), e + 1 < stop, does(e + 1) { return e + 1 }
        if Polish.isNumber(b[e]) || ["once", "twice"].contains(b[e]) { return (e + 1..<max(e + 1, min(stop, e + 4))).first { !(e..<$0).contains(where: { Repair.mark(words[$0]) != nil }) && ["is", "are", "was", "were", "will", "would"].contains(b[$0]) } }
        if Repair.small.contains(b[e]) {
            for k in e + 1..<max(e + 1, min(stop, e + 5)) {
                if Repair.mark(words[k - 1]) != nil { return nil }       // "the coast road, it's prettier"
                if k > e + 1, does(k) { return k }
                if b[k].hasSuffix("'s"), ["one's", "that's"].contains(b[k]) { return k }
                if Polish.isFunctionWord(b[k]), !["one", "ones", "really", "just", "always", "never", "also"].contains(b[k]) { return nil }
            }
            return nil
        }
        if Polish.isNameLike(words[e].text), e + 1 < stop, ["is", "was", "has", "will", "can", "isn't", "can't", "won't"].contains(b[e + 1]) { return e + 1 }
        return nil
    }
    /// "loud" and "louder", "big" and "bigger"
    private static func isMore(_ a: String, _ b: String) -> Bool { a.count > 2 && (b == a + "er" || b == a + "r" || b == a + String(a.last!) + "er" || a.hasSuffix("y") && b == a.dropLast() + "ier") }

    /// What comes after a "sorry", "actually", "I mean" or "no" that takes nothing back.
    private static func isMeant(_ words: [Word], _ b: [String], _ i: Int, _ e: Int, start s: Int, close c: Int, stop: Int) -> Bool {
        let n = words.count, cue = b[i], next = b[e], old = b[s..<i], new = b[e..<c], end = words[stop - 1].text.last ?? " "
        func pause(_ k: Int) -> Bool { k >= 0 && k < n && Repair.mark(words[k]) != nil }
        let mean = b[i..<e].contains("mean") || b[i..<e].contains("meant"), sorry = b[i..<e].contains("sorry"), no = b[i..<e].filter { !sounds.contains($0) } == ["no"], really = b[i..<e].contains("actually"), rather = b[i..<e].contains("rather")
        // "moved to nine thirty, no, ten because they are late": one time for the other, and then why.
        if no || sorry || mean, !sorry || i > 0, Polish.isPlan(b[i - 1]), Polish.isPlan(next), let k = (e..<n).first(where: { !Polish.isPlan(b[$0]) }), k - e < 4, ["because", "since", "'cause", "cause", "cuz"].contains(b[k]), k < stop { return false }
        if Said.stands(words, b, i, e, start: s, close: c, stop: stop) { return true }
        // "We don't take cards, sorry, only cash.", "The kitchen is closed, sorry, drinks only.", "I can't do Friday, sorry, maybe next week?"
        if sorry, old.contains(where: { $0.hasSuffix("n't") || ["no", "not", "closed", "full", "never"].contains($0) }), new.contains("only") || ["any", "maybe", "how", "what"].contains(next) { return true }
        // "I like her, actually I like the whole family", "a doctor, actually a very good one", "close, actually next door"
        if really && b[i - 1] != "this" && b[i - 1] != "the" || rather, ["more", "most", "quite", "even", "also", "next"].contains(next) && !(next == "next" && new.contains(where: Polish.isPlan)) || new.contains("very") || new.contains("whole") && !Repair.small.contains(next) { return true }
        if isMore(b[i - 1], next) { return true }
        // "She has three cats, actually four if you count the stray."
        if really || rather, Polish.isNumber(next), e + 1 < n, ["if", "with", "counting", "including"].contains(b[e + 1]) { return true }
        // "You've got one job, I mean one.", "We waited for weeks, I mean weeks.", "You should see the view, I mean wow."
        if mean, new.count <= 2, c == stop, new.allSatisfy(old.contains) && !old.contains(where: { $0.hasSuffix("n't") || $0 == "not" }) || ["wow", "damn", "seriously", "honestly", "yikes", "ugh", "jeez"].contains(next) { return true }
        if mean, s < i, old.contains("mean") || ["one", "thing", "what"].contains(b[i - 1]) && !pause(i - 1) { return true }
        // "Is she your sister, no, my cousin.": asked and answered.
        if no, end == ".", ["is", "are", "was", "were", "do", "does", "did"].contains(b[s]), s + 1 < i, subjects.contains(b[s + 1]) || Repair.small.contains(b[s + 1]), !Polish.isPlan(next) { return true }
        // "You sit, no, you sit.", "After you, no, after you."
        if no, c == stop, old.elementsEqual(new) { return true }
        if no, ["honestly", "seriously", "please", "really"].contains(next) && e + 1 == c || next == "i" && e + 1 < n && b[e + 1] == "insist" { return true }
        // "Free on Tuesday, no, on Tuesday I have yoga."
        for k in 1...3 where i - k >= s && e + k < c && b[(i - k)..<i] == b[e..<(e + k)] && subjects.contains(b[e + k]) && !subjects.contains(b[i - k]) { return true }
        // "Any luck, no, still looking."
        if no, b[s] == "any", i - s <= 3 { return true }
        // "Is he home, no, is he at work, no, so where is he?", "Do we have time, no, we have to run."
        let s = ["so", "and", "but"].contains(b[s]) && s + 1 < i ? s + 1 : s
        if no, Tidy.helpers.contains(b[s]) || i - s <= 2, end != "?" || b[(c - 1)..<stop].contains("no"), subjects.contains(next) && !subjects.contains(b[s]) && b[s] != "please" || Tidy.helpers.contains(next) && next != "do" || next == "do" && b[s] == "do" || ["so", "but", "good", "still", "he's", "it's", "she's", "they're", "we're"].contains(next) && i - s <= 5 && (Tidy.helpers.contains(b[s]) || i - s <= 2 && b[i - 1].hasSuffix("n't")) { return true }
        // "Coffee, no, tea, yes."
        if no, c < stop, b[c] == "yes" || b[c] == "no" && c + 1 < stop && b[(c + 1)..<stop].contains("yes") { return true }
        // "They are, actually, quite nice.", "We could go, actually, on Sunday."
        if cue == "actually", e == i + 1, Repair.mark(words[i - 1]) == ",", !Polish.isFunctionWord(b[i - 1]) || Tidy.closing.contains(b[i - 1]) || can.contains(b[i - 1]) || Tidy.helpers.contains(b[i - 1]), pause(i) {
            if Tidy.helpers.contains(b[i - 1]) || can.contains(b[i - 1]) || ["and", "or", "but", "quite", "until", "around"].contains(next) && !old.contains(next) || next == "right" && e + 1 < n && prepositions.contains(b[e + 1]) || prepositions.contains(next) && !old.contains(where: prepositions.contains) { return true }
        }
        // "I own the flat, or rather the bank does.", "I loved the ending, I mean the twist got me.", "We have six. Wait, seven are coming."
        if let v = verb(words, b, e, stop), i - s >= 3 || rather {
            let verbToo = old.contains(b[v]), noun = b[s..<(i - 1)].contains(b[v - 1]) && !Polish.isFunctionWord(b[v - 1]), asOld = (verbToo && noun || (verbToo || noun) && !subjects.contains(b[s])) && !(mean && c < stop), telling = old.lastIndex { Tidy.telling.contains($0) }
            let does = old.dropFirst().contains { Tidy.helpers.contains($0) } || subjects.contains(b[s]) || b[s].contains("'") || Kinds.of(words[s..<i].map(\.text)).contains(.verb)
            if does, !asOld, telling == nil || i - telling! > 4 || b[v].hasPrefix("that") { return true }
        }
        // "You broke the vase, or rather, the cat broke it.": "it" is what was said before.
        if rather, Repair.small.contains(next) || subjects.contains(next), new.dropFirst().contains(where: { ["it", "them", "there"].contains($0) && !old.contains($0) }) { return true }
        return false
    }

    private static let small: Set<String> = ["the", "a", "an", "my", "your", "our", "to", "of", "for", "with", "at", "from", "and"]
    static func marks(_ words: [Word]) -> [Bool] {
        let n = words.count, plain = words.map { Polish.bare($0.text) }, b = plain.map { $0.replacingOccurrences(of: "’", with: "'") }
        var held = [Bool](repeating: false, count: n)
        // Looked up again and again, and a long talk may hardly have a full stop: so each only once.
        let pauses = words.map { Repair.mark($0) }, over = words.map { Repair.ends($0) }
        var starts = [Int](repeating: 0, count: n), chunks = starts, stops = [Int](repeating: n - 1, count: n), closes = stops
        for k in 0..<n where k > 0 { starts[k] = over[k - 1] ? k : starts[k - 1]; chunks[k] = pauses[k - 1] != nil ? k : chunks[k - 1] }
        for k in stride(from: n - 2, through: 0, by: -1) { stops[k] = over[k] ? k : stops[k + 1]; closes[k] = pauses[k] != nil ? k : closes[k + 1] }
        // "Make sure you, A, save the file, B, close the app": what is counted off stays as a whole.
        if let a = Lists.letters(words.map(\.text)).first { for k in starts[a]...stops[a] { held[k] = true } }
        func mark(_ k: Int) -> Character? { k < 0 || k >= n ? nil : pauses[k] }
        func ends(_ k: Int) -> Bool { k < 0 || over[k] }
        func at(_ k: Int) -> String { k < 0 || k >= n ? "" : b[k] }
        func hold(_ r: ClosedRange<Int>) { for k in r where k >= 0 && k < n { held[k] = true } }
        func keep(_ r: ClosedRange<Int>) { for k in r where !sounds.contains(b[k]) { held[k] = true } }
        func start(_ k: Int) -> Int { k > 0 ? k < n ? starts[k] : n == 0 || over[n - 1] ? k : starts[n - 1] : k }
        func chunk(_ k: Int) -> Int { k > 0 && k < n ? chunks[k] : k }       // since the last pause
        func close(_ k: Int) -> Int { k >= 0 && k < n ? closes[k] : k }        // up to the next pause
        func stop(_ k: Int) -> Int { k >= 0 && k < n ? stops[k] : k }
        func capital(_ k: Int) -> Bool { k >= 0 && k < n && words[k].text.first?.isUppercase == true }
        func doing(_ w: String) -> Bool { !w.isEmpty && !Polish.isFunctionWord(w) && !Polish.isPlan(w) && !["yes", "yeah", "okay", "ok", "thanks", "please", "maybe", "hey", "hi", "hello"].contains(w) && Kinds.isDoing(w) }

        for r in Said.meant(words, b, pauses: pauses, ends: over) { hold(r) }
        for k in 0..<n where words[k].kept { held[k] = true }
        // "Bring the blue folders, sorry, the green ones as well.": a cue that takes nothing back.
        for i in 0..<n where i > 0 && Repair.opening.contains(b[i]) && !Repair.opening.contains(b[i - 1]) {
            if b[i] == "wait", pauses[i] == nil, pauses[i - 1] != nil, let u = (i + 2..<max(i + 2, min(n, i + 6))).first(where: { units.contains(b[$0]) }), b[(i + 1)..<u].allSatisfy({ Polish.isNumber($0) || ["a", "another", "more", "few", "couple", "of"].contains($0) }), !b[max(0, i - 2)..<i].contains(where: { Repair.stem($0) == Repair.stem(b[u]) }) { keep(chunk(i - 1)...u) }
            guard let cue = Repair.cue(words, plain, i), cue.end < n, Repair.staysWhole(words, plain, i, cue) else { continue }
            keep(chunk(i - 1)...close(cue.end))
        }
        // What stands in quotation marks is meant word for word, and so is a pattern: "Write "the the"", "The regex matches a a a".
        var q = 0
        while q < n {
            if let f = words[q].text.first(where: { !"([".contains($0) }), "\"“".contains(f), let to = (q..<max(q, min(n, q + 40))).first(where: { k in words[k].text.dropFirst(k == q ? 1 : 0).contains { "\"”".contains($0) } }) { hold(q...to); q = to }
            q += 1
        }
        let patterns = b.contains { ["regex", "regexp"].contains($0) }
        for i in 0..<n where !b[i].isEmpty {
            let literal = patterns && b[i].count == 1 && b[start(i)...stop(i)].contains { ["regex", "regexp"].contains($0) }
            let before = mark(i - 1) == nil ? at(i - 1) : "", next = mark(i) == nil ? at(i + 1) : "", first = i == 0 || ends(i - 1)
            for f in fixed where f[0] == b[i] && i + f.count <= n && b[i..<(i + f.count)].elementsEqual(f) {
                // "I was at the, um, uh, oh no": only without a pause in them.
                if f.count == 2, mark(i) != nil { continue }
                // "It opens at ten, oh no, at nine."
                if f[0] == "oh", f[1] == "no", mark(i - 1) != nil, mark(i + 1) == ",", Polish.isPlan(at(i - 1)), Polish.isPlan(at(i + 2)) || Tidy.places.contains(at(i + 2)) && Polish.isPlan(at(i + 3)) { continue }
                hold(i...(i + f.count - 1))
            }
            // "It costs fifty, fifty five, or sixty dollars."
            if b[i].hasSuffix("ty"), mark(i) == ",", at(i + 1) == b[i], Polish.isNumber(b[i]), mark(i + 1) == nil, Polish.isNumber(at(i + 2)), mark(i + 2) == "," || ["and", "or"].contains(at(i + 3)) { hold(i...(i + 2)) }
            if b[i] == "i", next == "repeat" { hold(max(start(i), i - 8)...min(stop(i), i + 8)) }
            // "Let's go, let's go!", "Not again, not again!": said twice and nothing after it.
            if mark(i) == "," || mark(i) == "!", chunk(i) == start(i), i - start(i) <= 3, i > start(i) {
                let p = start(i), k = i - p
                if i + 1 + k < n, b[p...i].elementsEqual(b[(i + 1)...(i + 1 + k)]), ends(i + 1 + k), mark(i + 1 + k) == "!" || ["let's", "not", "don't", "come", "go", "stop", "no", "never"].contains(b[p]) { hold(p...(i + 1 + k)) }
            }
            // "On Monday we plan, on Tuesday we build, on Friday we ship"
            if mark(i) == ",", i + 2 < n {
                let p = chunk(i), e = close(i + 1)
                if i - p >= 2, e - i >= 3, b[p] == b[i + 1], Tidy.places.contains(b[p]), b[p + 1] != b[i + 2], b[p + 2] == at(i + 3), ["we", "i", "you", "they", "he", "she", "it"].contains(b[p + 2]) { hold(p...e) }
            }
            // "You can have the red one, or rather, the red one suits you": that is a sentence of its own.
            if i > 3, chunk(i) == i, Repair.small.contains(b[i]) {
                for k in 2...4 where Tidy.verbs.contains(at(i + k)) || Tidy.helpers.contains(at(i + k)) {
                    for c in 1...3 where i - c - k > start(i) && b[(i - c - k)..<(i - c)] == b[i..<(i + k)] && b[(i - c)..<i].contains(where: { cues.contains($0) || $0 == "rather" || $0 == "mean" }) { hold((i - c)...i) }
                }
            }
            // "how it is, how it was, how it will be"
            if mark(i) == ",", i - chunk(i) >= 2, i + 1 < n, asking.contains(b[i + 1]) || Tidy.places.contains(b[i + 1]) {
                let p = (chunk(i)..<(i - 1)).last { b[$0] == b[i + 1] } ?? chunk(i), e = close(i + 1), f = e + 1 < n && mark(e) == "," ? close(e + 1) : e
                if f > e, i - p >= 2, e - i >= 3, f - e >= 3, b[p...(p + 1)] == b[(i + 1)...(i + 2)], b[p...(p + 1)] == b[(e + 1)...(e + 2)], Set([b[p + 2], b[i + 3], b[e + 3]]).count == 3 { hold(p...f) }
            }
            // "Where are you from, from the north?", "Who is it for, for heaven's sake?"
            if mark(i) == ",", at(i + 1) == b[i], prepositions.contains(b[i]), asking.contains(b[start(i)]), b[start(i)] != "that", subjects.contains(at(i - 1)) || at(i - 1) == "am", i - start(i) >= 2, i - start(i) <= 5, chunk(i) == start(i) { hold(i...(i + 1)) }
            // "If it rains, we'll stay in, watch a movie, and order food"
            if mark(i) == ",", i + 1 < n {
                let p = chunk(i)
                if i - p >= 2, i - p <= 5, b[p] != at(p + 2), b[p].hasSuffix("'ll") || b[p] == "let's" || Tidy.helpers.contains(at(p + 1)), at(i + 1) != at(p + 1), at(i + 1) != at(p + 2), !b[p...i].contains(at(i + 1)), !cues.contains(at(i + 1)), doing(at(i + 1)), ["a", "the", "some", "my", "our", "more", "it"].contains(at(i + 2)) || Polish.isPlural(at(i + 2)) { hold(p...close(i + 1)) }
            }
            // "I was just honest, and honest is not the same as unkind."
            if mark(i) == ",", at(i + 1) == "and", at(i + 2) == b[i], being.contains(at(i + 3)), !Polish.isFunctionWord(b[i]) { hold(i...(i + 2)) }
            // "on Monday with legal, sorry, on Monday we also have the audit": that is a sentence of its own.
            if prepositions.contains(b[i]), i > 2, Polish.isPlan(next), mark(i) == nil, mark(i + 1) == nil, subjects.contains(at(i + 2)), let c = (max(1, i - 3)..<i).first(where: { mark($0 - 1) != nil && cues.contains(b[$0]) }), b[c..<i].allSatisfy({ cues.contains($0) || sounds.contains($0) }), let p = (start(c - 1)..<c).last(where: { b[$0] == b[i] && b[$0 + 1] == next }), p + 2 < c { hold(p...(i + 2)) }
            switch b[i] {
            case "like":
                // "If they like, they can join us later."
                if mark(i) == ",", subjects.contains(before), ["if", "whenever", "when", "wherever", "however", "whatever", "as"].contains(at(i - 2)) { hold((i - 2)...i) }
                // "What was it like, was it any good?"
                if mark(i) == ",", ["what", "how"].contains(b[start(i)]) || ["what", "what's"].contains(b[chunk(i)]), subjects.contains(before) || ["this", "that", "there", "him", "her"].contains(before), i - start(i) < 8, Tidy.helpers.contains(at(i + 1)) || being.contains(at(i + 1)) || at(i + 1) == "" { hold(chunk(i)...i) }
                // "It looks like, um, rain.", "Things like, you know, rent": only the filler goes.
                if mark(i - 1) == nil, Self.likened.contains(before) || ["people", "things", "stuff", "something", "anything", "nothing", "places"].contains(before) {
                    var k = i + 1; while sounds.contains(at(k)) || at(k) == "you" && at(k + 1) == "know" { k += at(k) == "you" ? 2 : 1 }
                    if !b[min(n - 1, i + 1)...min(n - 1, i + 9)].contains(where: { $0 == "like" || $0 == before }), at(k) != "", !(Polish.isFunctionWord(at(k)) && mark(k) != nil) { hold(i...i) }
                }
                // "the way he did it, like, this", "do it like, this"
                if mark(i) == ",", ["this", "that", "so"].contains(at(i + 1)), mark(i + 1) != nil, !first, !being.contains(at(i - 1)) { hold(i...(i + 1)) }
                // "I was like wow", "and she's like no way"
                if mark(i) == nil, being.contains(before) || ["he's", "she's", "i'm", "they're", "we're", "it's", "you're"].contains(before), ["wow", "oh", "no", "what", "yes", "yeah", "omg", "okay", "ok", "whoa", "damn", "hey", "why", "huh", "ugh"].contains(next) { hold(i...i) }
                let lead = ["yeah", "yes", "oh", "well", "so", "okay", "ok", "no"].contains(at(i - 1)) && (at(i - 1) != "well" || chunk(i - 1) == i - 1)      // "I slept well, like a baby"
                if mark(i - 1) == ",", next == "just", doing(at(i + 2)) || at(i + 2) == "do", !Polish.isFunctionWord(at(i - 1)) { hold(i...(i + 2)) }
                if mark(i - 1) == ",", mark(i) == nil, !lead, at(i - 1) != "like", next != "to", !Tidy.weighty.contains(next), !sounds.contains(next), !next.isEmpty, !["i", "we", "you", "they"].contains(next) || !Polish.isFunctionWord(at(i - 2)) && at(i - 2) != "" {
                    // "He, like his father, is a doctor": the lone word in front belongs to it too.
                    if !sounds.contains(at(i - 1)), !Polish.isFunctionWord(at(i - 1)) || at(i - 1) == "well" || chunk(i - 1) == i - 1 || Tidy.closing.contains(at(i - 1)), !["and", "but", "or", "so", "because"].contains(at(i - 1)), !(next.hasSuffix("ing") && Tidy.helpers.contains(at(i - 1))) { hold((chunk(i - 1) == i - 1 ? i - 1 : i)...i) }
                }
                if lead || sounds.contains(at(i - 1)) { break }
                if ["a", "hit", "press", "tap", "click", "the", "hits"].contains(before), mark(i) != nil { hold(i...i) }
                if being.contains(before), mark(i) == ",", !(at(i + 1) == at(i - 2) && at(i + 2) == before), !Tidy.weighty.contains(at(i + 1)), !Polish.isNumber(at(i + 1)), !["you", "a", "the"].contains(at(i + 1)) { hold((i - 1)...i) }
                if mark(i) == ",", ["and", "or"].contains(at(i + 1)), mark(i - 1) == ",", sounds.contains(at(i - 1)) || sounds.contains(at(i + 2)) || ["just", "actually", "basically", "you"].contains(at(i - 1)) || at(i + 2) == "you" { hold(i...i) }
                if Polish.isNumber(at(i + 1)) && !(mark(i) == "," && (["first", "second", "third", "one"].contains(at(i + 1)) || mark(i - 1) == "," && at(i - 1) == "for")) || ["a", "an"].contains(at(i + 1)) && ["hundred", "thousand", "million", "dozen"].contains(at(i + 2)) { hold(i...i) }
                if next == "like", ["him", "her", "them"].contains(at(i + 2)) { hold(i...(i + 1)) }
            case "you" where next == "know":
                let after = mark(i + 1) == nil ? at(i + 2) : ""
                // "You know Peter, right?", "You know the bakery on the corner?"
                if first, !after.isEmpty, words[stop(i)].text.last == "?" || mark(i + 2) == "," || mark(i + 2) == nil && i + 3 < n, Polish.isNameLike(words[i + 2].text) || words[stop(i)].text.last == "?" && Repair.small.contains(after) { hold(i...(i + 1)) }
                if knowing.contains(before), before != "so" || at(i - 2) == "just" || at(i - 2) == "only" { hold(i...(i + 1)); if before == "so" { hold((i - 2)...i) } }
                if asking.contains(after), !["that"].contains(after) || first == false { hold(i...(i + 1)) }
                if ["and", "or"].contains(before), let f = b[..<i].last(where: { $0 != "and" }), sounds.contains(f) { hold(i...(i + 1)) }
            case "i" where next == "mean" || next == "meant":
                let after = mark(i + 1) == nil ? at(i + 2) : "", s = start(i)
                if ["it", "business", "well", "every", "what", "nothing"].contains(after) || after == "no" && mark(i + 2) == nil && !Polish.isPlan(at(i + 3)) { hold(i...(i + 1)) }
                // "She's smart, I mean seriously smart."
                if i > 0, at(i + 3) == at(i - 1), !Polish.isFunctionWord(at(i - 1)), at(i + 2).hasSuffix("ly") || Tidy.weighty.contains(at(i + 2)) { hold((i - 1)...(i + 3)) }
                if before == "and", !sounds.contains(at(i + 2)) { hold(max(0, chunk(i - 1) - 1)...min(n - 1, close(i + 1))) }
                // "When I say big, I mean huge", "By done I mean live on the site"
                if (s..<i).contains(where: { ["when", "if", "whenever"].contains(b[$0]) && ["say", "says", "said", "write", "ask"].contains(at($0 + 2)) }) || b[s..<i].prefix(2).contains("by") && !after.isEmpty && !Polish.isNumber(at(i - 1)) { hold(s...stop(i)) }
                // "I love her, I mean, who doesn't?"
                if mark(i - 1) == ",", mark(i + 1) == ",", !Polish.isFunctionWord(at(i - 1)) || Tidy.closing.contains(at(i - 1)), !["is", "are", "was", "were"].contains(at(i - 1)),
                   ["who", "what", "why", "how", "look", "come", "it's", "that's", "there's"].contains(at(i + 2)), i - s >= 2, !b[s..<i].contains(at(i + 2)) { hold(i...(i + 1)) }
            case "wait":
                if ["hour", "minute", "day", "week", "month", "year", "long", "short", "the", "a"].contains(before), mark(i) != nil { hold(i...i); break }
                if telling.contains(before) || telling.contains(at(i - 1)) { hold(max(0, i - 2)...i); break }
                guard !cues.contains(at(i + 1)), !cues.contains(at(i - 1)), !(at(i + 1) == "make" && ["it", "that"].contains(at(i + 2))), !(at(i + 1) == "i" && at(i + 2).hasPrefix("mean")) else { break }
                guard mark(i - 1) == ",", mark(i) == ",", !(start(i)..<i).contains(where: { mark($0) == ":" }) else { break }
                // "Turn it off, wait, turn it on": things to do, one after the other.
                var p = chunk(i - 1); while p < i - 1, ["and", "then", "now", "first", "please", "just"].contains(b[p]) { p += 1 }
                var q = i + 1; while q < n - 1, ["and", "then", "now", "please"].contains(b[q]) { q += 1 }
                // "Let's order Thai, wait, let's order Indian": one or the other.
                if b[p] == "let's", at(q) == "let's", b[p..<(i - 1)].elementsEqual(b[q..<min(n, q + i - 1 - p)]) { break }
                if doing(b[p]) || b[p] == "do", q > i + 1 || doing(at(q)) || at(q) == "let" || at(q) == "do", chunk(i - 1) == start(i) || doing(b[start(i)]) { hold(p...min(n - 1, q)) }
                if at(i - 1) == "on", ["hang", "hold"].contains(at(i - 2)) { hold(start(i)...i) }
            case "no":
                // "Who was no who is known for …"
                if asking.contains(next), asking.contains(b[start(i)]) { break }
                // "move practice to seven uh no half past seven"
                if ["half", "quarter"].contains(next), ["past", "to"].contains(at(i + 2)), Polish.isNumber(at(i + 3)) { break }
                // "What causes formalism no strain in structures?": in a question a "no" between two things is a slip.
                if before != "", b[start(i)..<i].contains(where: asking.contains) || !Tidy.helpers.contains(b[start(i)]) && b[i...stop(i)].contains(where: { asking.contains($0) && $0 != "that" }), !notNew.contains(next), !being.contains(before), !Polish.isFunctionWord(next), !Polish.isFunctionWord(before) || before == "or", ends(stop(i)), words[stop(i)].text.last == "?", ["the", "a", "an", "with", "of", "for", "by"].contains(at(i - 2)) || Kinds.of(words[start(i)..<i].map(\.text)).last != .verb || before.hasSuffix("ed") { break }
                if telling.contains(before) || telling.contains(at(i - 1)) && mark(i) == "," { hold(max(0, i - 2)...min(n - 1, next.isEmpty || next == at(i + 2) ? i : i + 1)); break }
                if being.contains(before) || ["a", "an", "big", "or", "firm", "hard"].contains(before) && !(before == "or" && !["yes"].contains(at(i - 2))) { hold((sounds.contains(at(i - 2)) ? i - 1 : max(0, i - 2))...min(n - 1, before == "or" ? i : i + 1)); break }
                guard mark(i) == nil, !next.isEmpty else { break }
                // "No Tuesday session, no Thursday session, only Friday."
                if mark(i - 1) == ",", !cues.contains(next), !sounds.contains(next), next != "i", let k = (chunk(i - 1)..<i).first(where: { b[$0] == "no" && mark($0) == nil }), i - k >= 2 { hold(k...(i + 1)); break }
                // "Why no how many people", "avoided no entered", "justifying no managing", "the prince no Kaidu": taken back without a pause.
                if asking.contains(next) || ["huh", "another", "do", "does", "did", "is", "are"].contains(next) || mark(i - 1) == nil && (before.hasSuffix("ed") && next.hasSuffix("ed") || before.hasSuffix("ing") && next.hasSuffix("ing")) { break }
                if notNew.contains(next) || !Polish.isFunctionWord(next) && !Polish.isPlan(next) && !cues.contains(next) && !Tidy.places.contains(next) && !["make", "let", "let's", "um", "uh", "well", "oh", "yes", "wait"].contains(next) {
                    // "blue sorry, no green" takes back, "sorry, no problem" does not.
                    if cues.contains(at(i - 1)) && at(i - 1) != "actually" || (at(i - 1) == "actually" || at(i - 1) == "that") && b[start(i)..<i].contains(next), !notNew.contains(next) { break }
                    hold((mark(i - 1) != nil || cues.contains(at(i - 1)) || at(i - 1) == "that" ? i : max(0, i - 1))...min(n - 1, i + 1))
                }
            case "sorry", "actually":
                // "Better safe than sorry, bring an umbrella."
                if before == "than" { hold(start(i)...i); break }
                if telling.contains(before) || telling.contains(at(i - 1)) && at(i - 1) != "say" && mark(i - 1) == "," { hold(max(0, i - 2)...i) }
            case "well":
                // "call the bank well email the bank": without a pause nobody can tell what it was for.
                if before != "", next != "" { hold(i...i) }
            case "or" where next == "rather":
                // "I think we lost the client, or rather, we lost the deal"
                if ["he", "she", "it", "they", "we", "i", "you"].contains(at(i + 2)), !(start(i)..<max(start(i), i - 1)).contains(where: { b[$0] == at(i + 2) && b[$0 + 1] == at(i + 3) }) { hold(max(0, i - 1)...(i + 1)) }
            case "um", "uh", "er", "ah", "hm", "hmm", "erm":
                let raw = words[i].text.filter(\.isLetter)
                if raw.count == 2, raw == raw.uppercased(), i > 0 || mark(i) == nil, words.contains(where: { $0.text.contains(where: \.isLowercase) }) { hold(i...i); break }
                let s = start(i), told = b[s...stop(i)].contains { ["filler", "fillers", "word", "words", "remove", "removes", "removed", "transcript"].contains($0) }
                if ["word", "words", "every", "an", "many"].contains(before) && next != before || told && ["remove", "removes", "delete", "deletes", "are", "and", "or"].contains(before) { hold(i...i) }
                if ["say", "says", "said", "saying"].contains(before), ["a", "about", "all", "too", "so", "every", "when", "like", "and"].contains(next) || ends(i) || i == n - 1 { hold(i...i) }
                if told, mark(i - 1) == ",", i > 1, held[i - 1], sounds.contains(at(i - 1)) { hold(i...i) }
                if told, mark(i) == "," && held[i], ["and", "or"].contains(at(i + 1)), ["like", "you"].contains(at(i + 2)) { hold((i + 1)...(i + (at(i + 2) == "you" ? 3 : 2))) }
                if b[i] == "uh", next == "uh", first, mark(i + 1) != nil { hold(i...(i + 1)) }
            case "you", "we", "he", "she", "they", "i", "us":
                // "You, sir, are a genius", "We, the team, are grateful", "You, me, and Tom"
                guard mark(i) == ",", first || ["and", "but", "so"].contains(before) && chunk(i) == start(i) else { break }
                let e = close(i + 1), k = at(i + 1)
                guard e <= i + 4, k != "", k != b[i], !sounds.contains(k), !cues.contains(k), !["well", "like", "you", "we", "i", "he", "she", "they", "it", "just", "really", "so", "maybe", "should", "is", "are", "was", "were", "can", "could", "will", "would", "have", "had", "has", "am", "might", "may", "must", "do", "did"].contains(k), !Tidy.weighty.contains(k), !(k == "i" ), !k.contains("'") else { break }
                if ["me", "my", "the", "sir", "dear", "madam", "like"].contains(k) || Polish.isNameLike(words[i + 1].text) {
                    let after = at(e + 1)
                    if ends(e) && ["the", "my"].contains(k) || Tidy.helpers.contains(after) || ["and", "or", "need", "own", "approve", "want", "have"].contains(after) || Polish.isPlural(after) == false && doing(after) { hold(i...e) }
                }
            case "what", "where", "who", "why", "how", "when":
                if mark(i) == ",", ["exactly", "precisely", "then", "if", "specifically"].contains(at(i + 1)) { hold(i...(i + 1)) }
                if b[i] == "why", mark(i) == ",", at(i + 1) == "why", at(i + 2) == "why" { hold(i...(i + 2)) }
            case "the":      // "take the A one to London"
                if at(i + 1) == "a", capital(i + 1), Polish.isNumber(at(i + 2)) { hold(i...(i + 2)) }
            case "and", "but", "so":
                if mark(i) == ",", at(i + 1) == "of", at(i + 2) == "course" { hold(i...(i + 2)) }
            default: break
            }

            // A cue that takes nothing back.
            if i > 0, !held[i], cues.contains(b[i]) || ["i", "or", "make", "hold", "scratch", "excuse", "what", "i'm", "let", "oh"].contains(b[i]), let c = Repair.cue(words, plain, i), c.end < n, !b[c.end].isEmpty {
                if isMeant(words, b, i, c.end, start: ends(i - 1) ? start(i - 1) : start(i), close: close(c.end) + 1, stop: stop(c.end) + 1) {
                    // A question and its answer, "You can't, no, it's not allowed": both stay.
                    let s = ends(i - 1) ? start(i - 1) : start(i), whole = b[i] == "no" && (Tidy.helpers.contains(b[s]) || i - s <= 3)
                    for k in (whole ? s : i)...(whole ? c.end : c.end - 1) where !sounds.contains(b[k]) { held[k] = true }
                }
            }
            if i > 0, b[i] == "no", next != "" {
                // "Yes to the red paint, no to the blue paint.", "A no from the bank, no from the lender"
                let s = ends(i - 1) ? start(i - 1) : start(i), said = b[s..<i]
                if prepositions.contains(next), said.contains(where: { ["yes", "ok", "okay", "yep"].contains($0) }) || said.contains("thumbs") || (s..<i).contains(where: { b[$0] == "no" && b[$0 + 1] == next }) { hold(i...(i + 1)) }
                // "Dogs in the yard, no dogs in the house.", "Good for kids, no good for dogs."
                if mark(i - 1) != nil, !Polish.isFunctionWord(next), !cues.contains(next), b[chunk(i - 1)] == next, Kinds.isThing(next) || !Kinds.isDoing(next), !said.contains(where: { cues.contains($0) }) { hold(i...(i + 1)) }
            }
            if b[i] == "scratch", next == "that" {
                let after = mark(i + 1) == nil ? at(i + 2) : ""
                // "Don't scratch that, it'll scar.", "Scratch that itch another day."
                if ["not", "never", "you", "to", "will", "can", "i", "we", "please", "just"].contains(before) && !(before == "to" && false) || before.hasSuffix("n't") || telling.contains(at(i - 1)) || !after.isEmpty && ["itch", "card", "ticket", "surface", "spot", "record", "paint", "wall", "part"].contains(after) { hold((before.isEmpty ? i : i - 1)...(i + 1)) }
            }
            if b[i] == "correction", ["a", "an", "the", "this", "my", "another"].contains(before) || telling.contains(at(i - 1)) || ["was", "were"].contains(at(i - 1)) && mark(i - 1) == "," { hold((i - 1)...i) }
            if b[i] == "hold", next == "on", telling.contains(at(i - 1)) || ["was", "were", "is"].contains(at(i - 1)) && mark(i - 1) == "," && at(i + 2) == "the" { hold((i - 1)...(i + 1)) }
            if b[i] == "hold", next == "on", mark(i + 1) == nil, at(i + 2) == "tight" || at(i + 2) == "to" && !Kinds.isDoing(at(i + 3)) { hold(i...(i + 2)) }
            // "Add the yeast, wait an hour, add the salt."
            if b[i] == "wait", ["a", "an", "another", "one", "for"].contains(next), units.contains(at(i + 2)) && !["dollar", "cent", "euro", "pound", "percent"].contains(at(i + 2)) || next == "for" && units.contains(at(i + 3)) { hold(max(0, i - 1)...(i + 2)) }
            // "Buy a cake, make it chocolate, and write her name on it."
            if b[i] == "make", next == "it", i > 1, mark(i - 1) == ",", !cues.contains(at(i - 2)), !cues.contains(at(i - 1)), doing(b[start(i)]) || b[start(i)] == "book" || b[start(i)] == "give", b[start(i)..<i].contains(where: { ["a", "an", "some"].contains($0) }), !Polish.isPlan(at(i + 2)), !Polish.isNameLike(words[min(n - 1, i + 2)].text), !Polish.isFunctionWord(at(i + 2)) || at(i + 2) == "a" && (at(i + 4) == "one" || at(i + 3) == "party"), !["half", "large", "small", "medium", "double"].contains(at(i + 2)) { hold((i - 1)...(i + 2)) }
            // "We asked for it for a reason", "Get back to me on that on Friday"
            if prepositions.contains(b[i]), mark(i) == nil, ["it", "this", "that", "you", "mine", "me", "him", "her", "them", "us"].contains(next), mark(i + 1) == nil, at(i + 2) == b[i], at(i + 3) != next, before != next, at(i + 3) != "", next == "it" || next == "this" || next == "that" || !["me", "you", "him", "her", "us", "them", "next"].contains(at(i + 3)) { hold(i...(i + 2)) }
            // "I can't, I'm at work.", "I have to, I have no choice."
            if mark(i) == ",", i + 2 < n, i > 0, chunk(i) == start(i) || ["but", "and"].contains(b[start(i)]) || mark(chunk(i) - 1) == ",", case let p = chunk(i) + (["but", "and"].contains(b[chunk(i)]) ? 1 : 0), i > p, i - p <= 3, case let who = String(b[p].prefix { $0 != "'" }), subjects.contains(who), String(at(i + 1).prefix { $0 != "'" }) == who {
                let f = at(i + 1), g = at(i + 2), is_ = f.hasSuffix("'m") || f.hasSuffix("'s") || f.hasSuffix("'re") || f.hasSuffix("'ve") && b[i].hasSuffix("n't"), stays = is_ || ["was", "were", "am", "is", "are", "have", "stopped"].contains(g)
                if can.contains(b[i]), i - p == 1, stays || b[i].hasSuffix("n't") && !can.contains(g) && g != "really" && g != "just" { hold(p...(at(i + 2) == f ? i : i + 1)) }
                if can.contains(b[i]), i - p == 1, f.hasSuffix("'ll"), at(i + 2) == "tell" || at(i + 2) == "let" { hold(p...(i + 1)) }
                if b[i] == "to", i - p >= 2, ["have", "want", "used", "need", "going", "had"].contains(b[i - 1]), (g == "have" && b[i - 1] == "have" && at(i + 3) != "to" && !Polish.isFunctionWord(at(i + 4))) || g == "just" || g == "stopped" || g == "don't" { hold(p...(i + 1)) }
                if ["was", "were"].contains(b[i]), i - p == 1, is_, at(i + 2) == "not" { hold(p...(i + 1)) }
            }
            // "We drove from Rome to Pisa, from Pisa to Nice.", "Ann to Bob, Bob to Cat."
            if mark(i) == ",", i >= 1, i + 2 < n {
                let p = chunk(i), x = b[p...i]
                if at(i + 1) == "from", let f = x.firstIndex(of: "from"), x[f...].contains("to"), b[i] != "to", b[min(n - 1, close(i + 1))] != b[i], b[(i + 1)...close(i + 1)].contains("to") { hold(f...(i + 2)) }
                if at(i + 1) == b[i], ["to", "and"].contains(at(i + 2)), at(i - 1) == at(i + 2) { hold((i - 1)...(i + 2)) }
                // "The city is loud, louder at night."
                if isMore(b[i], at(i + 1)) { hold(i...(i + 1)) }
                if at(i + 1) == b[i], b[i].hasSuffix("ly") { hold(i...(i + 1)) }
                // "Feed the cat, feed the other cat"
                if at(i + 1) == b[p], at(i + 2) != b[p], b[(i + 1)...close(i + 1)].contains(where: { ["other", "another"].contains($0) }), !x.contains("other"), !b[(i + 1)...].starts(with: x) { hold(p...(i + 1)) }
                // "Don't send that, send this one."
                if let k = (p..<i).first(where: { b[$0].hasSuffix("n't") || ["not", "never"].contains(b[$0]) }), b[k] != "not" || Kinds.isDoing(at(k + 1)), at(i + 1) == at(k + 1), i - k >= 2, !Repair.small.contains(b[i]) || ["this", "that", "these", "those"].contains(b[i]), !prepositions.contains(b[i]), !b[(k + 1)...i].elementsEqual(b[(i + 1)..<min(n, i + 1 + i - k)]) { hold(p...(i + 1)) }
                // "I'll do this, you do that."
                if at(i + 1) != b[p], subjects.contains(at(i + 1)), subjects.contains(String(b[p].prefix { $0 != "'" })), at(i + 2) == at(p + 1), i - p >= 2, ["this", "that", "it"].contains(b[i]) { hold(p...(i + 2)) }
                // "Add an egg, whisk, add an egg, whisk.": the same steps once more.
                let q = close(i + 1), r = q + 1 < n ? close(q + 1) : q, t = r + 1 < n ? close(r + 1) : r
                if mark(q) == ",", mark(r) == ",", t > r, !Polish.isFunctionWord(b[i]) || Tidy.closing.contains(b[i]) {
                    let y = b[(i + 1)...q], z = b[(q + 1)...r], u = b[(r + 1)...t]
                    if !(x.last == "know" && x.count == 2), x.elementsEqual(z) || z.count < x.count && z.count >= 2 && x.suffix(z.count).elementsEqual(z) || z.count > x.count && z.starts(with: x), y.elementsEqual(u) || u.starts(with: y), !x.elementsEqual(y) { hold(p...t) }
                }
                // "I think, I hope, I pray", "You feed the starter, you wait, you mix the dough"
                if x.count >= 2, mark(q) == ",", b[p] == at(i + 1), b[p] == at(q + 1), subjects.contains(b[p]), b[p + 1] != at(i + 2), at(i + 2) != at(q + 2), at(q + 2) != b[p + 1] || q - i >= 3, q > i + 1, !(b[p + 1] == "know" && b[p] == "you"), !["want", "need"].contains(b[i]), !["want", "need"].contains(b[q]), !Tidy.helpers.contains(b[i]), !Polish.isFunctionWord(b[q]) || Tidy.closing.contains(b[q]) { hold(p...r) }
                // "It costs twenty, twenty five with shipping.", "It lasts an hour, an hour and a half with questions."
                if let k = (1...4).last(where: { i - $0 + 1 >= p && i + $0 < n && b[(i - $0 + 1)...i] == b[(i + 1)...(i + $0)] }), b[(i - k + 1)...i].contains(where: { Polish.isNumber($0) || units.contains($0) }), !(k == 1 && b[i] == "one"), mark(i + k) == nil {
                    let tail = b[min(n - 1, i + k + 1)...max(min(n - 1, i + k + 1), min(stop(i + 1), i + k + 7))]
                    if tail.contains(where: conditions.contains) || tail.contains(where: { ["latest", "earliest", "most", "end", "weekends", "colder", "warmer", "town", "sundays", "mondays", "saturdays", "fridays"].contains($0) }) { hold((i - k + 1)...(i + k)) }
                }
            }
            // "The person I report to, to be fair, is great.", "Turn the lights on, on your way out.", "If you need me, me and Sam will be outside."
            if mark(i) == ",", at(i + 1) == b[i], i > 0 {
                let p = chunk(i), s = start(i), x = Array(b[p...i]), w = b[i], after = at(i + 2)
                let relative = (p + 1..<max(p + 1, i)).contains { subjects.contains(String(b[$0].prefix { $0 != "'" })) && $0 - 1 > p && (Repair.small.contains(b[$0 - 2]) || $0 - 2 > p && Repair.small.contains(b[$0 - 3])) && !Polish.isFunctionWord(b[$0 - 1]) && !Polish.isPlan(b[$0 - 1]) && (Kinds.isThing(b[$0 - 1]) || !Kinds.isDoing(b[$0 - 1])) && !b[$0 - 1].hasSuffix("ly") }
                if prepositions.contains(w) {
                    if relative || b[s] == "whoever" && p == s { hold(i...(i + 1)) }
                    if w == "to", after == "be" && asides.contains(at(i + 3)) || after == "my" && ["surprise", "mind"].contains(at(i + 3)) { hold(i...(i + 1)) }
                    if ["in", "on", "off", "up", "out", "down", "over"].contains(w), x.dropLast().suffix(3).contains(where: { ["log", "sign", "turn", "turned", "switch", "put", "take", "plug", "lights", "come", "check"].contains($0) }), !x.contains("you") { hold(i...(i + 1)) }
                } else if !Polish.isPlan(w), !w.contains("'") {
                    if relative, !Polish.isFunctionWord(w) || Tidy.pasts.contains(w) { hold(i...(i + 1)) }
                    if ["if", "when", "before", "after", "once", "while", "until", "whenever"].contains(x[0]), x.count >= 3, !Polish.isFunctionWord(w) || ["me", "him", "her", "them", "us", "it", "you"].contains(w) && subjects.contains(x[1]) && x[1] != w && x.count > 2 && !Tidy.helpers.contains(after) { hold(i...(i + 1)) }
                    if can.contains(w), x[0] != "if", subjects.contains(after), words[stop(i)].text.last == "?" { hold(i...(i + 1)) }
                }
            }
            if literal { hold(i...i) }
            // "Dogs dig.", "Mr. Er", "The um sound", "Type ah, then press enter", "the ah ha moment"
            if sounds.contains(b[i]) {
                if ["mr", "mrs", "ms", "miss", "dr", "uncle", "auntie", "aunt"].contains(at(i - 1)), capital(i) { hold(i...i) }
                if b[i] == "um" && at(i + 1) == "bongo" || b[i] == "ah" && at(i + 1) == "ha" { hold(i...(i + 1)) }
                if b[i] == "ah", first, capital(i + 1), mark(i) == nil, !Polish.isPlan(next), !Polish.isFunctionWord(next), Polish.isNameLike(words[i + 1].text), being.contains(at(i + 2)) || ["has", "had", "said", "says"].contains(at(i + 2)) { hold(i...i) }
                if ["means", "sound", "sounds", "noise"].contains(next), mark(i - 1) != nil || first || before == "the" || before == "an", next == "means" || before == "the" || before == "an" { hold(i...i) }
                if ["type", "put", "write", "spell", "pronounce", "add"].contains(before), ["at", "in", "after", "before"].contains(next) || mark(i) == "," && at(i + 1) == "then" { hold(i...i) }
            }
            // "john dot john at example dot com", "cd dot dot", "for i in range", "import foo from foo", "rename user id to user ID"
            if ["dot", "underscore", "dash", "slash"].contains(next), at(i + 2) == b[i], mark(i + 1) == nil { hold(i...(i + 2)) }
            // "Email me at hello at shop dot com."
            if b[i] == "at", at(i + 2) == "at", mark(i) == nil, mark(i + 1) == nil, mark(i + 2) == nil, at(i + 4) == "dot" || at(i + 5) == "dot" { hold(i...(i + 2)) }
            if b[i] == "dot", next == "dot", at(i + 2) != "com", !["dot"].contains(before) { hold(i...(i + 1)) }
            if b[i] == "i", before == "for", next == "in" { hold((i - 1)...(i + 1)) }
            if next == "from", at(i + 2) == b[i], ["import", "rename", "copy", "change"].contains(before) { hold(i...(i + 2)) }
            for k in 1...2 where at(i + k) == "to" && i + 2 * k < n && b[i..<(i + k)] == b[(i + k + 1)...(i + 2 * k)] && mark(i + k - 1) == nil && mark(i + k) == nil && b[start(i)..<i].contains(where: { ["rename", "change", "renamed", "changed", "replace"].contains($0) }) { hold(i...(i + 2 * k)) }
            // "The fly can fly faster than you think."
            if ["the", "a"].contains(before), can.contains(next), at(i + 2) == b[i], mark(i + 1) == nil, !Polish.isFunctionWord(b[i]) { hold(i...(i + 2)) }
            // "A rose is a rose is a rose", "I think I can, I think I can, I think I can."
            for k in 2...6 where i + 3 * k <= n && b[i] != b[i + 1] && b[i..<(i + k)] == b[(i + k)..<(i + 2 * k)] {
                if b[i..<(i + k)] == b[(i + 2 * k)..<(i + 3 * k)], ends(i + 3 * k - 1) || i + 3 * k == n, mark(i + k - 1) != nil, mark(i + 2 * k - 1) != nil { hold(i...(i + 3 * k - 1)) }
            }
            for k in 2...4 where at(i + k - 1) == "is" && i + 3 * k - 1 <= n && b[i..<(i + k)] == b[(i + k)..<(i + 2 * k)] && b[i..<(i + k - 1)] == b[(i + 2 * k)..<(i + 3 * k - 1)] { hold(i...(i + 3 * k - 2)) }
            // "The last ten minutes were the longest ten minutes of my life", "a follow up to my follow up", "a friend of a friend"
            if !Polish.isFunctionWord(b[i]), !sounds.contains(b[i]) {
                if mark(i) == nil || mark(i + 1) == nil { for k in 1...2 where mark(i + k - 1) == nil && being.contains(at(i + k)) && mark(i + k) == nil && Repair.small.contains(at(i + k + 1)) {
                    for g in 2...3 where i + k + g + k <= n && b[i..<(i + k)] == b[(i + k + g)..<(i + 2 * k + g)] && !b[(i + k + 2)..<(i + k + g)].contains(where: { Polish.isFunctionWord($0) || $0.isEmpty }) && g == 3 { hold((i - 1)...(i + 2 * k + g - 1)) }
                } }
                for k in 1...2 where mark(i + k - 1) == nil && (["to", "from", "about", "after"].contains(at(i + k)) || at(i + k) == "of" && ["friend", "cousin", "brother", "child", "copy"].contains(b[i])) && mark(i + k) == nil && Repair.small.contains(at(i + k + 1)) && i + 2 * k + 2 <= n && b[i..<(i + k)] == b[(i + k + 2)..<(i + 2 * k + 2)] && !(at(i - 2) == at(i + k) && at(i - 1) == at(i + k + 1)) && at(i + 2 * k + 2) != at(i + k) && Repair.small.contains(before) { hold(i...(i + 2 * k + 1)) }
                // "He looked and looked", "we ran and ran"
                if next == "and", at(i + 2) == b[i], mark(i + 1) == nil, ["looked", "waited", "ran", "talked", "walked", "tried", "cried", "laughed", "drove", "rained", "grew", "searched", "danced", "sang", "called", "asked", "climbed", "worked"].contains(b[i]) { hold(i...(i + 2)) }
            }
            if mark(i) == ",", i > 0, i + 1 < n {
                let w = b[i], after = mark(i + 1) == nil ? at(i + 2) : "", p = chunk(i), e = close(i + 1), x = b[p...i], y = b[(i + 1)...e]
                if at(i + 1) == w {
                    // "nine to five, five days a week", "Flat 3, 3 Bank Street", "up, up 30 percent"
                    if units.contains(after), ["a", "per", "each"].contains(at(i + 3)), Polish.isNumber(w), before == "to" { hold(i...(i + 1)) }
                    if ["flat", "unit", "apartment", "apt", "suite"].contains(before), capital(i + 2) { hold(i...(i + 1)) }
                    if ["up", "down"].contains(w), Polish.isNumber(after) { hold(i...(i + 1)) }
                    if ["far", "much", "way"].contains(w), ["too", "more", "better", "worse", "away", "less"].contains(after) || w == "all" { hold(i...(i + 1)) }
                    if w == "all", after == "of" || after == "everywhere" { hold(i...(i + 1)) }
                    if after == "everywhere", !Polish.isFunctionWord(w) { hold(i...(i + 1)) }
                    if at(i + 2) == "and", at(i + 3) == w, !Polish.isFunctionWord(w) || w == "wait" { hold(i...(i + 3)) }
                    // "Alvarez back to Messi, Messi shoots", "Send it to John, John is waiting"
                    if capital(i), capital(i + 1), Polish.isNameLike(words[i].text), Tidy.places.contains(before) || before == "and", !after.isEmpty, !capital(i + 2), Tidy.helpers.contains(after) || Polish.isPlural(after) || after.hasSuffix("ed") { hold(i...(i + 1)) }
                    if w == "to", after == "tell", ["the", "you"].contains(at(i + 3)) { hold(i...(i + 1)) }
                    if w == "by", after == "the", at(i + 3) == "way" { hold(i...(i + 1)) }
                    // "What are you looking at, at this hour?", "What he has, has value.", "The problem we have, have you seen it?"
                    if prepositions.contains(w), ["what", "who", "which", "where"].contains(b[start(i)]), before.hasSuffix("ing") { hold(i...(i + 1)) }
                    if ["has", "have", "did", "had"].contains(w), x[x.startIndex...].dropLast().contains(where: { ["what", "whatever", "who", "whoever"].contains($0) }), !subjects.contains(after) { hold(i...(i + 1)) }
                    if w == "have", i - p >= 3, subjects.contains(before), Repair.small.contains(at(i - 3)), subjects.contains(after), words[stop(i)].text.last == "?" { hold(i...(i + 1)) }
                    if w == "said", x.first == "as", after == "the" { hold(i...(i + 1)) }
                    if w == "not", b[min(n - 1, e + 1)] == "not", mark(e) == "," { hold(i...(e + 1)) }
                }
                // "We go back and forth, back and forth.", "a little bit at a time, a little bit at a time", "clap your hands, clap your hands"
                if y.count >= 3, x.count > y.count || p > start(i) && ends(e) && !Polish.isFunctionWord(b[p]), y.count <= 6, x.suffix(y.count).elementsEqual(y), y.contains("and") || y.first == "a" && at(i + 2) == "little" { hold((i - y.count + 1)...e) }
                if y.count >= 3, y.count == x.count, x.elementsEqual(y), p > start(i), ends(e), doing(b[p]) { hold(p...e) }
                // "I'm up to here with it, up to here."
                if y.count >= 3, ends(e), Tidy.places.contains(b[i + 1]), x.count > y.count, (p...(i - y.count)).contains(where: { b[$0..<($0 + y.count)] == y }) { hold(p...e) }
                // "Pass it, pass it, he's open!"
                if y.count == 2, x.elementsEqual(y), doing(b[p]), words[stop(i)].text.last == "!" { hold(p...e) }
                // "the breakfast was, well, breakfast", "crying, actually crying"
                if at(i + 1) == "well", mark(i + 1) == ",", b[p...i].contains(at(i + 2)), !Polish.isFunctionWord(at(i + 2)) || at(i + 2) == "me", being.contains(w) { hold(p...(i + 2)) }
                if at(i + 1) == "actually", mark(i + 1) == nil, at(i + 2) == w, w.count > 1, mark(i + 2) != nil || i + 3 == n { hold(i...(i + 2)) }
                // "I told the class no, no phones during the exam."
                if w == "no", at(i + 1) == "no", mark(i + 1) == nil, Polish.isPlural(at(i + 2)), b[start(i)..<i].contains(where: telling.contains) || b[start(i)..<i].contains("tell") { hold((i - 1)...(i + 2)) }
                // "then Omar, no wait, Omar goes first": the same name goes on.
                if let c = Repair.cue(words, plain, i + 1), c.end + 1 < n, at(c.end) == w, capital(i), capital(c.end), Polish.isNameLike(words[i].text), mark(c.end) == nil, Polish.isPlural(at(c.end + 1)) || Tidy.helpers.contains(at(c.end + 1)) { hold(i...c.end) }
            }
            if b[i] == "my", next == "my", at(i + 2) == "my", first, mark(i + 2) != nil || i + 3 == n { hold(i...(i + 2)) }
            if b[i] == "happy", next == "happy", at(i + 2) == "birthday" { hold(i...(i + 1)) }
            // "Yes, Will will be there."
            if b[i] == "will", capital(i), !capital(i + 1), next == "will", mark(i) == nil { hold(i...(i + 1)) }
            // "I got an A- on the exam."
            if words[i].text.count == 2, words[i].text.last == "-", capital(i), ["a", "b", "c", "d", "e", "f"].contains(b[i]), i > 0 ? ["a", "an", "was", "is", "got", "to", "grade", "of", "my"].contains(at(i - 1)) : false, !at(i + 1).hasPrefix(b[i]) { hold(i...i) }
            if b[i] == "section" || b[i] == "part", at(i + 1).count == 1, i + 1 < n, words[i + 1].text.last == "-" { hold(i...(i + 1)) }
            // "Everyone is in, right, except Lou?", "She is in, sorry, but she is busy."
            if ["right", "sorry"].contains(b[i]), mark(i) == ",", mark(i - 1) == ",", ["except", "but", "unless"].contains(at(i + 1)), !prepositions.contains(at(i - 1)) || ["in", "out", "off", "on", "up"].contains(at(i - 1)) { hold((i - 1)...(i + 1)) }
            if b[i] == "sorry", ["a", "quick", "big"].contains(before) { hold((i - 1)...i) }
            if b[i] == "no", mark(i - 1) == ",", ["was", "were"].contains(at(i - 1)), b[start(i)..<i].contains(where: { ["words", "word", "answer", "reply"].contains($0) }) { hold(start(i)...(i + 1)) }
            if b[i] == "oh", first, next == "my", mark(i + 1) == "," || mark(i + 1) == "!" { hold(i...(i + 1)) }
            if b[i] == "guess", next == "what" { hold(i...(i + 1)) }
            if b[i] == "if", next == "i", at(i + 2) == "were", at(i + 3) == "you" { hold(i...(i + 3)) }
            // "Sounds like you like him", "a like and a comment", "however you like, like last time"
            if b[i] == "like" {
                if ["you", "he", "she", "they", "we", "i"].contains(next), before != next, before != "", at(i + 2) == "like", mark(i + 1) == nil { hold(i...(i + 2)) }
                if mark(i) == ",", at(i + 1) == "well", mark(i + 1) == "," { hold(i...(i + 1)) }
                if mark(i) == ",", at(i + 1) == "like", ["you", "they", "i", "we"].contains(before), i - chunk(i) >= 2 { hold(i...(i + 1)) }
                if ["a", "every", "one", "your", "my", "his", "her", "hit", "tap", "press", "please", "leave", "the", "another"].contains(before), ["and", "or", "if", "button", "from", "for", "made", "costs", "is", "was", "counter", "means"].contains(next) || next.isEmpty { hold((i - 1)...i) }
                if mark(i - 1) == ",", i > 1, ["that", "this", "it"].contains(at(i - 1)), next.hasSuffix("ing") || ["you", "i", "we", "they"].contains(next) && ["do", "did", "does", "said", "say"].contains(at(i + 2)) { hold((i - 1)...i) }
            }
            // "two zero zero zero", "report dash final dash final"
            if digits.contains(b[i]), !digits.contains(at(i - 1)) || mark(i - 1) != nil {
                var e = i; while e + 1 < n, mark(e) == nil, digits.contains(b[e + 1]) { e += 1 }
                if e - i >= 3 || e - i == 2 && b[i...e].contains(where: { $0 == "zero" || $0 == "oh" }) { hold(i...e) }
            }
            if ["dash", "underscore", "slash", "dot"].contains(b[i]), next != "", mark(i + 1) == nil, at(i + 2) == b[i] { hold(i...(i + 3)) }
            // "Not this Friday the Friday after", "the day after the day after tomorrow"
            if next == "the", at(i + 2) == b[i], ["after", "before", "next"].contains(at(i + 3)) { hold(i...(i + 3)) }
            if b[i] == "the", ["after", "before"].contains(at(i + 2)), at(i + 3) == "the", at(i + 4) == at(i + 1), mark(i + 1) == nil, mark(i + 2) == nil { hold(i...(i + 5)) }
            if first, capital(i), callNames.contains(b[i]), at(i + 1) != b[i], [b[i] + "s", b[i] + "d", b[i] + "ed"].contains(at(i + 1)) { hold(i...(i + 1)) }
            // "Rose rose early.", "Will will win."
            if first, capital(i), at(i + 1) == b[i] {
                if callNames.contains(b[i]) || ["will", "may", "can"].contains(b[i]) && (capital(i + 1) || !["i", "you", "we", "he", "she", "they", "it", "the", "this", "that", "my", "your", "there", "a", "someone"].contains(at(i + 2))) && mark(i) == nil { hold(i...(i + 1)) }
                if ["now", "hear", "well", "hip"].contains(b[i]), mark(i) == nil || b[i] == "well" { hold(i...(i + 1)) }
            }
            if b[i] == "not", next == "that", at(i + 2) == "one", at(i + 3) == "that" { hold(i...min(n - 1, i + 4)) }
            // "Are you hungry or hungry hungry?", "It's not funny funny", "the in tray"
            if at(i + 1) == b[i], mark(i) == nil, before == "or" && at(i - 2) == b[i] || before == "not" && ["funny", "hungry", "cold", "hot", "bad", "rich", "drunk", "angry", "tired", "sick", "late", "busy", "famous", "done"].contains(b[i]) || ["done", "final"].contains(b[i]) { hold(i...(i + 1)) }
            if b[i] == "la", next == "la" { hold(i...(i + 1)) }
            if b[i] == "in", next == "the", at(i + 2) == "in", ["tray", "crowd", "box"].contains(at(i + 3)) { hold(i...(i + 3)) }
            if b[i] == "can", next == "can", before == "the" || at(i + 2) == "is" || at(i + 2) == "dance" { hold(i...(i + 1)) }
            if b[i] == "move", next == "it", at(i + 2) == "move", at(i + 3) == "it" { hold(i...(i + 3)) }
            // "Come on, come on, pick up."
            if b[i] == "come", next == "on", at(i + 2) == "come", at(i + 3) == "on" { hold(i...(i + 3)) }
            if b[i] == "never", next == "mind", at(i + 2) == "never", at(i + 3) == "mind" { hold(i...(i + 3)) }
            // "Ask Ah Meng at the food court", "Is um a word?"
            if sounds.contains(b[i]), i + 1 < n || !first {
                if capital(i), capital(i + 1), !first, mark(i) == nil { hold(i...i) }
                let about = b[start(i)...stop(i)].contains { ["german", "word", "symbol", "means"].contains($0) }
                if about && (["is", "symbol"].contains(before) || first && next == "is" || at(i - 1) == "german" && (mark(i - 1) == "," || ["is", "means", "does"].contains(next))) || ["says", "say", "types", "typed", "writes"].contains(before) && ["in", "before", "after", "to", ""].contains(next) && (mark(i) != "," ) || first && next == "is" { hold(i...i) }
            }

            // "is, was, and always will be"
            if mark(i) == ",", mark(i + 1) == ",", at(i + 2) == "and", b[i] != at(i + 1), groups.contains(where: { $0.contains(b[i]) && $0.contains(at(i + 1)) }) { hold(i...(i + 2)) }
            // "I can, I will, I must"
            if mark(i + 1) == ",", mark(i + 3) == ",", at(i) == at(i + 2), at(i) == at(i + 4), Tidy.helpers.contains(at(i + 1)), Tidy.helpers.contains(at(i + 3)), Tidy.helpers.contains(at(i + 5)) { hold(i...(i + 5)) }
            // "I will not, will not, accept this"
            if b[i] == "not", mark(i) == ",", at(i + 2) == "not", mark(i + 2) == ",", at(i - 1) == at(i + 1) { hold(max(0, i - 2)...(i + 2)) }
            // "If you can, can you bring ice?", "If you do, you do."
            if mark(i) == ",", at(i + 1) == b[i], ["can", "is", "will", "do", "does", "know"].contains(b[i]), b[start(i)..<i].contains(where: { ["if", "who", "when", "what", "all", "whoever", "whatever"].contains($0) }) { hold(max(start(i), i - 2)...(i + 1)) }
            // "Whatever will be, will be.", "Whoever did it, did it on purpose."
            if mark(i) == ",", chunk(i) == start(i), i > start(i), ["whatever", "whoever", "whichever", "whenever", "wherever"].contains(b[start(i)]), b[(start(i) + 1)...i].contains(at(i + 1)), !["i", "you", "we", "he", "she", "they", "it", "the", "a"].contains(at(i + 1)) { hold(start(i)...min(n - 1, i + i - start(i))) }
            // "My question is, is that enough?"
            if mark(i) == ",", b[i] == "is", at(i + 1) == "is", words[stop(i + 1)].text.last == "?" { hold(i...(i + 1)) }
            if mark(i) == ",", i >= 2, at(i + 2) == b[i], at(i + 1) == at(i - 1), ["if", "when"].contains(at(i - 2)), ends(i + 2) || i + 2 == n - 1 { hold((i - 2)...(i + 2)) }
            // "The sixth of the sixth", "grab a Grab"
            if next == "of", at(i + 2) == "the", at(i + 3) == b[i], at(i + 4) != "of" { hold(i...(i + 3)) }
            if ["a", "an", "the"].contains(next), mark(i + 1) == nil, at(i + 2) == b[i], capital(i + 2), !capital(i) || first { hold(i...(i + 2)) }

            guard at(i + 1) == b[i] else {
                // "She loves me, she loves me not", "If you want it, if you really want it", "She's a friend, a good friend"
                if i + 1 < n, mark(i) == ",", !Polish.isFunctionWord(b[i]) || Tidy.closing.contains(b[i]) {
                    let p = chunk(i), e = close(i + 1), x = b[p...i], y = b[(i + 1)...e]
                    if i - p >= 1, e - i <= i - p + 2, y.count == x.count + 1, y.last == "not" && y.dropLast().elementsEqual(x) || y.filter({ !["really", "truly"].contains($0) }).elementsEqual(x) { hold(p...e) }
                    if ["a", "an"].contains(at(i - 1)), ["a", "an"].contains(at(i + 1)), at(i + 3) == b[i], !Polish.isFunctionWord(at(i + 2)) { hold(max(0, i - 2)...(i + 3)) }
                    if i >= 1, at(i + 1) == at(i - 1), at(i + 2) == b[i], ["only", "of", "at", "alone"].contains(at(i + 3)), mark(i + 2) == nil { hold((i - 1)...(i + 2)) }
                }
                // "Everything I have I have because of my mother", "Whatever you do you do it well"
                if wholeOnes.contains(b[i]), mark(i) == nil, mark(i + 1) == nil, mark(i + 2) == nil, at(i + 1) == at(i + 3), at(i + 2) == at(i + 4), !at(i + 1).isEmpty { hold(i...(i + 4)) }
                continue
            }
            // From here on: a word that is said twice.
            let after = mark(i + 1) == nil ? at(i + 2) : "", s = start(i), w = b[i]
            func pair() { hold(i...(i + 1)) }
            if sounds.contains(w), at(i + 2) == w || !first { continue }
            // "what happened between Gavin and I, I know it was my fault"
            if w == "i", at(i - 1) == "and", mark(i) != nil, i - s >= 3, ["between", "with", "to", "by", "for", "from", "about", "of"].contains(at(i - 3)), !Polish.isFunctionWord(at(i - 2)) { pair(); continue }
            // "whatever people in need need"
            if w == "need", at(i - 1) == "in" { pair(); continue }
            // "that's where you should go, go to the library"
            if ["go", "be"].contains(w), mark(i) != nil, i - s >= 2, b[max(s, i - 3)..<i].contains(where: { ["where", "who", "what"].contains($0) }), b[max(s, i - 3)..<i].contains(where: { ["to", "should", "must", "can"].contains($0) }) { pair(); continue }
            // "I need, need, need more time"
            if ["need", "want", "think", "have", "get", "make", "just", "did", "does", "do"].contains(w), mark(i) == "," { continue }
            if let m = mark(i) {
                guard m == "," else { continue }
                if w == "testing" { pair() }
                // "A big, big, big deal"
                if at(i + 2) == w, !Polish.isFunctionWord(w), !Polish.isPlan(w), !sounds.contains(w), !w.contains("'") { hold(i...(i + 2)); continue }
                // "Remember, remember", "My poor, poor baby", "Help, help!"
                if !Polish.isFunctionWord(w), !Polish.isPlan(w), !w.contains("'"), !sounds.contains(w), !Tidy.links.contains(w), first && (mark(i + 1) != nil || i + 2 >= n || !Polish.isFunctionWord(after) || emphatic.contains(w)) || ["my", "a", "the", "such"].contains(at(i - 1)) && mark(i + 1) == nil { pair() }
                if w == "that" || w == "for", mark(i + 1) != nil || after == "real" { pair() }
                continue
            }
            if doubles.contains(w), !Polish.isNumber(w) { pair() }
            if !Polish.isFunctionWord(w), !Polish.isPlan(w), !w.contains(where: \.isNumber), w.count > 1, !w.contains("'"), !["gonna", "wanna", "gotta", "kinda", "sorta"].contains(w), !EnglishWords.contains(w), capital(i) == capital(i + 1) { pair() }
            if capital(i), capital(i + 1), w.count > 1, !w.contains("'"), !first || !Polish.isFunctionWord(w) && !asking.contains(w), !Polish.isPlan(w) || w == "may", words[i].text.filter(\.isLetter).dropFirst().contains(where: \.isLowercase) { pair() }
            if ["a", "big", "total", "complete"].contains(before), w == "no" { pair() }
            if mark(i + 1) == ",", at(i + 2) == "not", !Polish.isFunctionWord(w) || w == "home" { pair() }
            if ["far", "long", "big", "poor", "bad", "real"].contains(w) { pair() }
            switch w {
            case "in", "on", "off", "up", "over", "down":
                let of = particles.contains(before) || ["it", "them", "us", "me", "him", "her", "that", "this"].contains(before) && particles.contains(at(i - 2)) || ["been", "is", "was", "are"].contains(before) && (Polish.isPlan(after) || at(i + 3) == "off")
                    || ["you", "team"].contains(before) == false && false || w == "on" && ["are", "you"].contains(before) && b[s..<i].contains(where: asking.contains)
                if of { pair() }
                // "Turn the light on on your way out.", "Take the tag off off the shelf model.", "She's in in the sense that she signed up."
                if ["on", "off", "in"].contains(w), at(i + 3) == "way" || w == "off" && after == "the", b[s..<i].contains(where: { ["turn", "turned", "switch", "switched", "leave", "left", "take", "took", "put"].contains($0) }) { pair() }
                if after == "the", at(i + 3) == "sense" { pair() }
                if ["on", "off"].contains(w), Repair.small.contains(after) || Polish.isPlan(after), !Polish.isFunctionWord(before), (max(s, i - 4)..<i).contains(where: { ["turn", "turned", "switch", "switched"].contains(b[$0]) }) { pair() }
            case "to":
                if b[s..<i].contains(where: { ["who", "what", "person", "one", "guy", "that", "whom", "someone"].contains($0) }), !(before == "going" && !["who", "whom"].contains(b[s])), !["someone", "somebody", "anyone", "anybody", "people", "time", "need", "needs", "want", "wants", "have", "has", "had", "able", "trying", "like", "used", "got", "ought", "ways", "way", "best", "how", "supposed"].contains(before), !["the", "a", "my", "lately"].contains(after) { pair() }
                // "The school I went to to study closed", "The place I'm going to to get the car"
                if i - s >= 3, !["the", "a", "my"].contains(after), Kinds.isThing(at(i - 3)), !["time", "day", "way", "reason", "chance", "moment"].contains(at(i - 3)), subjects.contains(at(i - 2)) && ["went", "go", "drove", "moved", "came", "talked", "spoke", "wrote", "belong"].contains(before) || at(i - 2).contains("'") && subjects.contains(String(at(i - 2).prefix { $0 != "'" })) && before == "going" && ["place", "school", "shop", "store", "party", "event", "country", "city", "house", "office", "doctor", "gym"].contains(at(i - 3)) { pair() }
            case "by": if particles.contains(before) { pair() }
            case "out": if particles.contains(before), after == "of" { pair() }
            case "for": if b[s..<i].contains(where: asking.contains), ["that", "this", "it"].contains(before) { pair() }
            case "about": if Polish.isNumber(after) || ["a", "half"].contains(after) { pair() }
            case "had": pair()
            // "Whatever she has has been useful.", "If you can can the tomatoes today, do.", "Turn the light on on the landing."
            case "has": if ["he", "she", "it"].contains(before) || i - s >= 3, b[s..<i].contains(where: { ["what", "whatever", "all", "everything", "anything"].contains($0) }), after == "been" || after == "to" || after.hasSuffix("ed") { pair() }
            case "can": if subjects.contains(before), ["the", "these", "those", "some"].contains(after) { pair() }
            case "that": if !Repeats.reads(b, i), !(["thing", "one", "part"].contains(before) && after.hasSuffix("s") && after != "is" && Kinds.isDoing(String(after.dropLast()))), !Tidy.telling.contains(before) && !["tell", "tells", "seems", "seem", "suggest", "see", "find", "found", "shows", "show", "yeah", "yes"].contains(before) || (before == "is" && i - 1 == s || ["is", "was"].contains(after)) && !["yeah", "yes", "so", "well", "okay"].contains(before) { pair() }
            case "does", "do", "did": if w != "does" || after != "is", b[s..<i].contains(where: { ["what", "who", "all", "whatever", "thing"].contains($0) }) && !["you", "we", "they", "he", "she", "i", "it", "the", "a", "my", "your", "our"].contains(after) && !Polish.isNameLike(words[min(n - 1, i + 2)].text) || w == "do" && ["it", "that", "this", "them"].contains(after) && ["i", "we", "you", "they"].contains(before) { pair() }
            case "is", "was", "are", "were": if after != "that", !((s..<i).contains { b[$0] == "what" && !subjects.contains(at($0 + 1)) && !Repair.small.contains(at($0 + 1)) && !["this", "that", "these", "there"].contains(at($0 + 1)) && !at($0 + 1).contains("'") && !Polish.isNameLike(words[min(n - 1, $0 + 1)].text) }), b[s..<i].contains(where: { ["what", "who", "all", "whatever", "where"].contains($0) || w != "is" && ["thing", "problem"].contains($0) }) || !["thing", "problem"].contains(before) && b[s..<i].contains(where: { ["thing", "problem"].contains($0) }), !["what", "who", "where", "how", "so"].contains(before) { pair() }
            case "her": if ["gave", "give", "make", "made", "get", "got", "like", "and", "buy", "bought", "send", "sent", "cook", "bring", "brought", "tell", "told", "show", "showed", "let", "hand", "handed", "find", "found"].contains(before), !Polish.isFunctionWord(after), after != "" { pair() }
            case "him": if ["gave", "give", "show", "showed", "sent", "send", "told"].contains(before), Tidy.places.contains(after) { pair() }
            case "will": if subjects.contains(before), Repair.small.contains(after) { pair() }
            case "with": if ["work", "worked", "deal", "live", "agree", "talk", "met"].contains(before), b[s..<i].contains(where: { ["that", "who", "what", "people", "thing", "person"].contains($0) }), !Repair.small.contains(after), !subjects.contains(after) { pair() }
            case "you", "it", "me":
                if (["sent", "gave", "told", "showed", "say", "promised", "got", "give", "send", "tell", "asked"].contains(before)), i - s >= 2 { pair() }
            default:
                // "Whatever works works", "Those who left left early", "When you call call the main number"
                // "She gave the dog dog biscuits."
                if i - s >= 2, !Polish.isFunctionWord(w), !Polish.isPlan(w), Repair.small.contains(before), ["gave", "give", "gives", "giving", "feed", "feeds", "fed"].contains(at(i - 2)), !Polish.isFunctionWord(after), Kinds.isThing(after) { pair() }
                if !Polish.isFunctionWord(w), !w.contains("'"), ["whatever", "what", "whoever", "who", "whichever"].contains(before) || ["i", "you", "we", "they", "he", "she", "it"].contains(before) && ["when", "whatever", "if", "whenever", "what"].contains(at(i - 2)) { pair() }
            }
        }
        // "Turn the the uh black switch to off": what is held is the sentence, not the stumble in it.
        for k in 0..<max(0, n - 1) where held[k] && held[k + 1] && b[k] == b[k + 1] && pauses[k] == nil && !words[k].kept && !words[k + 1].kept && small.contains(b[k]) && k + 2 < n && sounds.contains(b[k + 2]) { held[k] = false; held[k + 1] = false }
        return held
    }
}
