import Foundation

/// Lists asked for or marked in words: "Dash the menu closes too fast. Dash …", "Things to buy dash paper towels dash …", "… next bullet …", "To do today colon …",
/// "Give me this as a bullet list. …", "…, put that in bullet points please", "Rooms to clean, one the kitchen, two the hallway, …", "Workout for today. Twenty squats. …".
extension Lists {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let heads = set("things list lists problems changes notes order errands items rules ideas reasons questions tasks points chores complaints issues groceries ingredients supplies need needs todo following steps reminders bugs topics rooms agenda goals fixes requirements feedback options shopping packing workout")
    private static let strong = set("errands items required workout ingredients supplies shopping packing groceries chores")
    private static let few = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
    private static let determiners = set("the a an my our your his her their this that these those no")
    private static let pasts = set("said says called came went told was is has had wants can will does did likes loves")
    private static func shuts(_ s: String) -> Bool { s.last.map { ",.:;?!".contains($0) } ?? false }

    static func signed(_ words: [Word], _ w: [String], _ b: [String]) -> String? {
        if let t = askedAfter(words, w, b) { return t }
        guard let f = starts(w, b) ?? unpaused(w, b) ?? basket(w, b) ?? between(w, b) ?? colon(w, b) ?? asked(w, b) ?? told(w, b) ?? short(w, b) else { return nil }
        return written(words, w, b, f)
    }
    private static func begin(_ w: [String], _ i: Int) -> Int { i < 1 ? 0 : (0..<i).last { stops(w[$0]) }.map { $0 + 1 } ?? 0 }
    private static func sentences(_ w: [String], from: Int) -> [Range<Int>] {
        var out: [Range<Int>] = [], i = from
        while i < w.count { let e = (i..<w.count).first { stops(w[$0]) } ?? w.count - 1; out.append(i..<(e + 1)); i = e + 1 }
        return out
    }
    /// "Dash the footer overlaps the form. Dash the French translation is missing."
    private static func starts(_ w: [String], _ b: [String]) -> Found? {
        for sign in ["dash", "bullet", "hyphen"] {
            var at: [Int] = []
            for i in b.indices.dropLast(1) where b[i] == sign && !shuts(w[i]) && (i == 0 || stops(w[i - 1])) && !["train", "trains", "journal", "journals", "proof", "hole", "holes", "time", "wounds"].contains(b[i + 1]) && !pasts.contains(b[i + 1]) && !["point", "points", "of", "and"].contains(b[i + 1]) { at.append(i) }
            guard at.count > 1, let first = at.first, let l = at.last, at.contains(where: { determiners.contains(b[$0 + 1]) || doing.contains(b[$0 + 1]) || !Polish.isFunctionWord(b[$0 + 1]) }), !at.contains(where: { b[$0 + 1].hasSuffix("ed") }) else { continue }
            let end = (l..<w.count).first { stops(w[$0]) }.map { $0 + 1 } ?? w.count
            let items = at.indices.map { (at[$0] + 1)..<($0 + 1 < at.count ? at[$0 + 1] : end) }
            // Each of them is one sentence, or one piece of it.
            guard items.allSatisfy({ (1...30).contains($0.count) && !$0.dropLast().contains { stops(w[$0]) } }) else { continue }
            let from = first < 2 ? 0 : begin(w, first - 1)
            guard first - from < 15 else { continue }
            return Found(head: from..<first, items: items, rest: end, numbered: false)
        }
        return nil
    }
    /// "Things to buy dash paper towels dash dish soap dash a new kettle", "What I need from the designer next bullet a favicon next bullet …"
    private static func between(_ w: [String], _ b: [String]) -> Found? {
        for sign in [["next", "bullet"], ["new", "bullet"], ["dash"]] {
            let n = sign.count
            let at = b.indices.filter { i in i + n < b.count && b[i..<(i + n)].elementsEqual(sign) && !shuts(w[i + n - 1]) && i > 0 && (shuts(w[i - 1]) || !["a", "the", "quick", "mad", "each", "every", "this", "that", "to", "or", "of"].contains(b[i - 1])) && !["of", "and", "to", "for", "is", "was", "between", "or", "board", "cam"].contains(b[i + n]) }
            guard at.count > (n == 2 ? 1 : 2), let first = at.first, let l = at.last else { continue }
            let from = begin(w, first), end = (l..<w.count).first { stops(w[$0]) }.map { $0 + 1 } ?? w.count
            guard first > from, first - from < 12, !(from..<(end - 1)).contains(where: { stops(w[$0]) }), b[from..<first].contains(where: heads.contains) else { continue }
            let items = at.indices.map { (at[$0] + n)..<($0 + 1 < at.count ? at[$0 + 1] : end) }
            guard items.allSatisfy({ (1...20).contains($0.count) }) else { continue }
            return Found(head: from..<first, items: items, rest: end, numbered: false)
        }
        return nil
    }
    private static func pieces(_ w: [String], _ b: [String], _ a: Int, _ stop: Int, clauses: Bool) -> [Range<Int>]? {
        var out: [Range<Int>] = [], a = a
        for k in a..<(stop + 1) where k == stop || w[k].last == "," {
            var r = a..<(k + 1); a = k + 1
            while r.count > 1, ["and", "plus", "then", "also"].contains(b[r.lowerBound]) { r = r.dropFirst() }
            out.append(r)
        }
        guard out.count > 2, out.allSatisfy({ r in
            r.count < 15 && !["because", "but", "so", "which", "who", "if", "when", "or", "while", "thanks", "thank", "sorry", "actually", "well", "not", "then", "wait"].contains(b[r.lowerBound])
                && (clauses || !b[r].contains { sentenceVerbs.contains($0) || subjects.contains($0) || Tidy.helpers.contains($0) })
        }) else { return nil }
        return out
    }
    /// "To do today colon call the bank, finish the slides, …"
    private static func colon(_ w: [String], _ b: [String]) -> Found? {
        guard let c = b.indices.first(where: { $0 > 0 && $0 + 5 < b.count && b[$0] == "colon" && (!shuts(w[$0]) || w[$0].last == ",") && !["the", "a", "of", "my", "your", "his", "her"].contains(b[$0 - 1]) && !["cancer", "is", "and", "or", "cleanse", "health", "surgery"].contains(b[$0 + 1]) }) else { return nil }
        let from = begin(w, c), stop = (c..<w.count).first { stops(w[$0]) } ?? w.count - 1
        // "… colon, bullet point, is the limp serious, bullet point, …"
        if zip(b, b.dropFirst()).filter({ $0 == ("bullet", "point") }).count > 1 { return nil }
        guard c > from, c - from < 10, b[from..<c].contains(where: { heads.contains($0) || ["do", "buy", "bring", "pack", "get", "invite", "call"].contains($0) }), let items = pieces(w, b, c + 1, stop, clauses: true) else { return nil }
        return Found(head: from..<c, items: items, rest: stop + 1, numbered: false)
    }
    private static let kinds = [["numbered", "list"], ["bullet", "list"], ["bulleted", "list"], ["bullet", "points"], ["bullets"], ["checklist"], ["list"]]
    /// "Write this down as a numbered list. …", "Give me this as a bullet list. …", "Make bullet points out of this, …"
    private static func asked(_ w: [String], _ b: [String]) -> Found? {
        for s in sentences(w, from: 0) {
            let e = s.first { shuts(w[$0]) } ?? s.upperBound - 1
            var h = s.lowerBound; while h < e, ["please", "okay", "ok", "so", "can", "could", "you", "now", "and"].contains(b[h]) { h += 1 }
            guard e - h >= 2, e - h < 11, ["write", "give", "make", "put", "turn", "format", "note", "take"].contains(b[h]), b[h...e].contains(where: { ["this", "these", "following"].contains($0) }), ![",", ".", ":"].allSatisfy({ w[e].last != Character($0) }),
                  let k = kinds.first(where: { k in b[h...e].indices.contains { $0 + k.count - 1 <= e && b[$0..<($0 + k.count)].elementsEqual(k) } }), k != ["list"] || b[h...e].contains("as") || b[h...e].contains("into"), !b[h...e].contains(where: { ["not", "don't", "to", "on", "off"].contains($0) }) else { continue }
            let numbered = k[0] == "numbered"
            if e + 1 == s.upperBound {
                let all = sentences(w, from: s.upperBound)
                guard all.count > 1 else { continue }
                if all.allSatisfy({ $0.count < 15 && w[$0.upperBound - 1].last != "?" }) { return Found(head: s.lowerBound..<s.lowerBound, items: all, rest: w.count, numbered: numbered) }
            } else if let items = pieces(w, b, e + 1, s.upperBound - 1, clauses: true) { return Found(head: s.lowerBound..<s.lowerBound, items: items, rest: s.upperBound, numbered: numbered) }
        }
        return nil
    }
    /// "Basic is 19 euros, team is 49, and enterprise is on request, put that in bullet points please."
    private static func askedAfter(_ words: [Word], _ w: [String], _ b: [String]) -> String? {
        var e = b.count; while e > 0, ["please", "thanks"].contains(b[e - 1]) { e -= 1 }
        guard e > 8, let k = kinds.first(where: { e >= $0.count && b[(e - $0.count)..<e].elementsEqual($0) }) else { return nil }
        var p = e - 1; while p > 0, e - p < 11, !shuts(w[p - 1]) { p -= 1 }
        var h = p; while h < e, ["please", "and", "so", "okay", "can", "could", "you", "now"].contains(b[h]) { h += 1 }
        guard p > 5, shuts(w[p - 1]), e - h < 9, e - h > 2, ["put", "make", "turn", "write", "format", "give"].contains(b[h]), ["that", "this", "these", "those", "it", "them", "all"].contains(b[h + 1]) || b[h + 1] == "me" && ["that", "this", "these", "it"].contains(b[h + 2]),
              b[h..<e].contains(where: { ["in", "into", "as", "a"].contains($0) }) else { return nil }
        var rest = Array(words[..<p]); if rest[p - 1].text.last == "," { rest[p - 1].text.removeLast(); rest[p - 1].text += "." }
        let numbered = k[0] == "numbered"
        if let t = shaped(rest) ?? text(rest) ?? steps(rest) ?? Tidy.shared.list(rest) ?? talked(rest) { return t }
        let v = rest.map(\.text), c = v.map(Polish.bare), all = sentences(v, from: 0)
        if all.count > 2, all.allSatisfy({ $0.count < 20 }) { return written(rest, v, c, Found(head: 0..<0, items: all, rest: v.count, numbered: numbered)) }
        guard let l = all.last, let items = pieces(v, c, l.lowerBound, l.upperBound - 1, clauses: true) else { return nil }
        return written(rest, v, c, Found(head: l.lowerBound..<l.lowerBound, items: items, rest: v.count, numbered: numbered))
    }
    /// "Rooms to clean, one the kitchen, two the hallway, three the small office, that's it."
    private static func told(_ w: [String], _ b: [String]) -> Found? {
        guard let first = b.indices.first(where: { $0 > 1 && b[$0] == "one" && !shuts(w[$0]) && shuts(w[$0 - 1]) }) else { return nil }
        let from = begin(w, first), stop = (first..<w.count).first { stops(w[$0]) } ?? w.count - 1
        var at = [first]
        for k in (first + 1)..<max(first + 1, stop) where at.count < few.count && shuts(w[k - 1]) && b[k] == few[at.count] && !shuts(w[k]) { at.append(k) }
        guard at.count > 2, first - from < 14, first > from, let l = at.last else { return nil }
        // Behind the last one: "that's it", "four, scratch four".
        var end = stop + 1
        for k in l..<max(l, stop) where w[k].last == "," {
            let left = Array(b[(k + 1)...stop])
            if left.allSatisfy({ ["that's", "it", "all", "that", "is", "done", "scratch", "no", "forget", "skip", "for", "now", few[min(at.count, 8)]].contains($0) }) { end = k + 1; break }
        }
        let items = at.indices.map { (at[$0] + 1)..<($0 + 1 < at.count ? at[$0 + 1] : end) }
        // "one for me, two for you, three for them", "one apple, two pears, three plums" say how many.
        guard items.enumerated().allSatisfy({ n, r in
            let f = b[r.lowerBound]
            guard r.count < 15, determiners.contains(f) || doing.contains(f) || !Polish.isFunctionWord(f) && !Polish.isPlan(f) else { return false }
            return n == 0 || determiners.contains(f) || doing.contains(f) || !b[r].prefix(3).contains(where: Polish.isPlural) && !["percent", "hundred", "thousand"].contains(f)
        }), items.contains(where: { $0.count > 1 }) else { return nil }
        return Found(head: from..<first, items: items, rest: stop + 1, numbered: true)
    }
    /// "Workout for today. Twenty squats. Ten push ups. …", "I have so many errands. Bank. Post office. …", "Known problems. …"
    private static func short(_ w: [String], _ b: [String]) -> Found? {
        let all = sentences(w, from: 0)
        for (n, s) in all.enumerated() where s.count < 13 && ".:".contains(w[s.upperBound - 1].last ?? " ") && b[s].contains(where: strong.contains) && !b[s].contains(where: { ["not", "no", "don't", "was", "were", "did", "done", "went"].contains($0) }) {
            let items = all[(n + 1)...].prefix { r in
                let x = b[r]; guard let f = x.first, r.count < 7, w[r.upperBound - 1].last == ".", !["i", "thanks", "thank", "see", "love", "that", "this", "it", "but", "so", "because", "kindly", "please", "repeat", "okay", "ok", "yes", "no", "nice", "great", "good", "done", "easy", "sorry"].contains(f) else { return false }
                return !x.contains { sentenceVerbs.contains($0) || subjects.contains($0) || Tidy.helpers.contains($0) || $0.contains("'") && !$0.hasSuffix("'s") } && (Polish.isNumber(f) || f == "then" || determiners.contains(f) || Kinds.isThing(f) || !Polish.isFunctionWord(f) && Kinds.of(["it", "is", f]).last != .adjective)
            }
            guard items.count > 2, let l = items.last else { continue }
            return Found(head: s, items: Array(items), rest: l.upperBound, numbered: false)
        }
        return nil
    }
    private static let belongs = set("room floor flat gate page pitch class number past to at quarter is now platform step table of by the or and than half phase version chapter unit level")
    /// "two issues one the lift stops at floor three two the light is out on floor one", all in one breath: the last "two" that is not the number of something.
    private static func unpaused(_ w: [String], _ b: [String]) -> Found? {
        let stop = b.indices.first { stops(w[$0]) } ?? w.count - 1
        guard stop > 8, !w[..<stop].contains(where: shuts), w[stop].last != "?", let one = (1...min(8, stop - 6)).first(where: { b[$0] == "one" }), let h = b[..<one].last, heads.contains(h) || ["remember", "updates", "call", "meeting", "announcements", "requests"].contains(h),
              !["of", "day", "more", "thing", "time", "person", "another", "or", "and", "is", "was", "for", "on", "in", "to", "by", "week", "month", "hour"].contains(b[one + 1]) else { return nil }
        let said = b[..<one].compactMap { few.firstIndex(of: $0) }.last.map { $0 + 1 }, loose = b[..<one].contains { ["remember", "notes", "couple", "few", "some", "following", "these"].contains($0) }
        guard said.map({ $0 > 1 }) ?? loose else { return nil }
        var at = [one]
        while at.count < min(9, said ?? 9) {
            let from = at[at.count - 1] + 4
            guard let k = (from..<(stop - 1)).first(where: { b[$0] == few[at.count] && !["of", "or", "and", "to", "more", "am", "pm", "percent", "o'clock"].contains(b[$0 + 1]) && !Polish.isPlural(b[$0 + 1]) && (!belongs.contains(b[$0 - 1]) && (!few.contains(b[$0 - 1]) || belongs.contains(b[$0 - 2]) || ["nine", "ten"].contains(b[$0 - 1])) || Polish.isNumber(b[$0 - 1]) && determiners.contains(b[$0 + 1])) }) else { break }
            at.append(k)
        }
        guard at.count > 1, said == nil || said == at.count else { return nil }
        let items = at.indices.map { (at[$0] + 1)..<($0 + 1 < at.count ? at[$0 + 1] : stop + 1) }
        guard items.allSatisfy({ r in (3...15).contains(r.count) && (doing.contains(b[r.lowerBound]) || b[r.dropFirst()].contains { sentenceVerbs.contains($0) || Tidy.helpers.contains($0) || $0.hasSuffix("s") && !Polish.isFunctionWord($0) }) }) else { return nil }
        return Found(head: 0..<one, items: items, rest: stop + 1, numbered: true)
    }
    private static let plain = set("milk bread eggs butter rice pasta cheese flour sugar salt garlic honey coffee tea yogurt yoghurt beer wine soap shampoo toothpaste sunscreen towel passport tent")
    /// "shopping list peanut butter washing up liquid baking powder olive oil and toilet roll"
    private static func basket(_ w: [String], _ b: [String]) -> Found? {
        guard b.count > 6, let l = (1...4).first(where: { b[$0] == "list" }), ["shopping", "packing", "grocery", "food"].contains(b[l - 1]), !w.dropLast().contains(where: shuts), b[..<(l - 1)].allSatisfy({ ["my", "the", "our", "new", "a"].contains($0) }), w[w.count - 1].last != "?" else { return nil }
        var items: [Range<Int>] = [], two = 0, i = l + 1
        while i < b.count {
            if ["and", "plus", "some"].contains(b[i]), i > l + 1 { i += 1; continue }
            var e = i
            while e < b.count, e - i < 2, determiners.contains(b[e]) || Polish.isNumber(b[e]) { e += 1 }
            guard e < b.count, !Polish.isFunctionWord(b[e]), !sentenceVerbs.contains(b[e]), !Polish.isPlan(b[e]) else { return nil }
            let n = e + 2 < b.count && ["washing up liquid", "extra virgin oil", "toilet roll holder", "salt and vinegar", "salt and pepper"].contains(b[e...(e + 2)].joined(separator: " ")) ? 3 : e + 1 < b.count && doubles.contains(b[e] + " " + b[e + 1]) ? 2 : 1
            if n > 1 { two += 1 }
            // "laundry detergent" may be one thing or two.
            else if e + 1 < b.count, b[e + 1] != "and", !Polish.isPlural(b[e]), !plain.contains(b[e]) { return nil }
            items.append(i..<(e + n)); i = e + n
        }
        guard items.count > 2, two > 1 else { return nil }
        return Found(head: 0..<(l + 1), items: items, rest: b.count, numbered: false)
    }
    /// "first of all the delivery was late, and last the box was open": counted.
    static func counted(_ f: Found, _ b: [String]) -> Found {
        guard !f.numbered, f.items.count > 1, !f.head.isEmpty else { return f }
        let cut = f.items.enumerated().map { n, r -> Int in
            let x = Array(b[r].prefix(3)), of = x.count == 3 && x[1] == "of" && x[2] == "all"
            if n == 0 { return x[0] == "first" && of ? 3 : x[0] == "first" || x[0] == "firstly" ? 1 : 0 }
            if ["second", "third", "fourth", "last", "finally", "lastly", "secondly", "thirdly"].contains(x[0]), x.count > 1, of || determiners.contains(x[1]) || subjects.contains(x[1]) { return of ? 3 : 1 }
            return 0
        }
        guard !cut.contains(0), zip(cut, f.items).allSatisfy({ $0 < $1.count }) else { return f }
        var f = f; f.items = zip(cut, f.items).map { ($1.lowerBound + $0)..<$1.upperBound }; f.numbered = true
        return f
    }
    /// "Two, no wait, that was one already, two, everybody speaks": the number said again begins it anew.
    static func begunAnew(_ f: Found, _ w: [String], _ b: [String]) -> Found {
        guard f.numbered else { return f }
        var f = f
        for (n, r) in f.items.enumerated() where n < few.count {
            guard let k = r.dropLast().last(where: { $0 > r.lowerBound + 1 && (b[$0] == few[n] || b[$0] == "\(n + 1)") && shuts(w[$0]) && shuts(w[$0 - 1]) }), b[r.lowerBound..<k].contains(where: { ["no", "wait", "sorry", "scratch", "oops", "actually"].contains($0) }) else { continue }
            f.items[n] = (k + 1)..<r.upperBound
        }
        return f
    }
    /// "stock cubes", "peanut butter": two words for one thing.
    static let doubles: Set<String> = Set(["stock cubes", "peanut butter", "baking powder", "baking soda", "olive oil", "toilet roll", "toilet paper", "kitchen roll", "paper towels", "dish soap", "sun cream", "ice cream", "orange juice", "apple juice", "tomato sauce", "tomato paste", "bin bags", "phone charger", "coconut milk", "oat milk", "almond milk", "soy sauce", "spring onions", "sweet potatoes", "bell peppers", "chili flakes", "hand soap", "bread rolls", "cream cheese", "maple syrup", "washing powder", "cling film", "tin foil", "scotch bonnet", "bay leaf", "bay leaves", "black pepper", "brown sugar", "chicken stock", "vegetable stock", "flip flops", "swimming trunks", "sleeping bag", "first aid", "water bottle", "power bank", "hand cream", "tooth paste", "shower gel", "coffee filters", "tea bags", "laundry detergent", "washing up", "protein powder", "tooth brush", "lip balm", "travel adapter", "swim suit", "hair dryer", "rain jacket", "hiking boots", "contact lenses", "nail clippers", "green beans", "red onion", "red onions", "garlic bread", "sour cream", "feta cheese", "goat cheese", "ground beef", "chicken breast", "chicken thighs", "frozen peas", "tomato puree", "vanilla extract", "corn flakes", "peanut oil", "sesame oil", "rice noodles", "dog food", "cat food", "cat litter", "light bulbs", "face masks", "wet wipes"])
}
