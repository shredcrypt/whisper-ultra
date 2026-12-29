import Foundation

/// Lists under a heading of their own: "Guest list so far: …", "Pharmacy list. …", "Weekly menu: Monday …, Tuesday …", "Breakfast order 6 croissants 4 rolls …",
/// points with letters ("… as follows: a) …, b) …"), and "next line" said between them.
extension Lists {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let names = set("list lists checklist order menu groceries ingredients supplies guests options things items reasons rules ideas problems complaints tasks points chores errands steps toppings plan notes requirements symptoms questions topics bits")
    private static let days = set("monday tuesday wednesday thursday friday saturday sunday")
    private static let polite = set("okay ok so and also hey well alright right now um uh")
    private static func shuts(_ s: String) -> Bool { s.last.map { ",.:;?!".contains($0) } ?? false }

    /// "Next line milk next line flour next line baking powder"
    static func nextLines(_ words: [Word]) -> [[Word]]? {
        let b = words.map { Polish.bare($0.text) }
        let at = b.indices.dropLast(2).filter { b[$0] == "next" && b[$0 + 1] == "line" && !shuts(words[$0].text) && ($0 == 0 || shuts(words[$0 - 1].text) || (!Polish.isFunctionWord(b[$0 - 1]) || ["all", "it", "me", "you", "him", "them", "us"].contains(b[$0 - 1])) && !["read", "see", "say", "type", "write", "skip", "delete", "copy", "very"].contains(b[$0 - 1])) && !["is", "was", "of", "in", "to", "on", "says", "reads", "has", "should", "will", "down", "up", "with", "and", "then"].contains(b[$0 + 2]) }
        guard at.count > 1, b.count == at.last! + 2 || at.count > 2 || at[0] == 0 || at[0] < 8 else { return nil }
        var out: [[Word]] = [], from = 0
        for k in at + [b.count] {
            var part = Array(words[from..<k])
            if k < b.count, let l = part.last?.text.last, ",;".contains(l) { part[part.count - 1].text.removeLast() }
            if !part.isEmpty { if from > 0 { part[0].text = Polish.capitalised(part[0].text) }; out.append(part) }
            from = k + 2
        }
        return out.allSatisfy({ $0.count < 30 }) ? out : nil
    }

    /// "The reasons are as follows: a) the room is too small, b) the projector is broken." keeps its letters, each on its own line.
    static func lettersInLines(_ words: [Word], _ w: [String], _ b: [String]) -> String? {
        func letter(_ k: Int, _ n: Int) -> Bool {
            let t = w[k].lowercased().drop { $0 == "(" }
            return t.count == 2 && t.last == ")" && t.first == Array("abcdefgh")[n]
        }
        guard let first = w.indices.first(where: { letter($0, 0) }), first > 0, ":.".contains(w[first - 1].last ?? " ") else { return nil }
        var at = [first]
        for k in (first + 1)..<w.count where at.count < 8 && letter(k, at.count) { at.append(k) }
        guard at.count > 1, at.dropFirst().allSatisfy({ shuts(w[$0 - 1]) || ["and", "or"].contains(b[$0 - 1]) && shuts(w[$0 - 2]) }) else { return nil }
        let long = at.indices.dropLast().contains { k in (at[k]..<at[k + 1] - 1).contains { stops(w[$0]) } }
        let end = long ? w.count : (at.last!..<w.count).first { stops(w[$0]) }.map { $0 + 1 } ?? w.count
        var lines: [String] = []
        for k in at.indices {
            let r = (at[k] + 1)..<(k + 1 < at.count ? at[k + 1] : end)
            guard !r.isEmpty, r.count < 50 else { return nil }
            lines.append(w[at[k]].lowercased().filter { $0 != "(" } + " " + Polish.capitalised(item(Array(w[r]), full: long)))
        }
        let from = (0..<(first - 1)).last { stops(w[$0]) }.map { $0 + 1 } ?? 0
        var out = from > 0 ? w[..<from].joined(separator: " ") + "\n\n" : "", head = w[from..<first].joined(separator: " ")
        if head.last == "." { head.removeLast(); head += ":" }
        out += Polish.capitalised(head) + "\n" + lines.joined(separator: "\n")
        return end < w.count ? out + "\n\n" + Polish.capitalised(Polish.text(Array(words[end...]))) : out
    }

    /// Looked for after everything else.
    static func underHead(_ w: [String], _ b: [String]) -> Found? {
        var from = 0
        while from < w.count {
            let stop = (from..<w.count).first { stops(w[$0]) } ?? w.count - 1
            if let f = colon(w, b, from, stop) ?? dayByDay(w, b, from, stop) ?? sentences(w, b, from, stop) ?? comma(w, b, from, stop) ?? amounts(w, b, from, stop) { return f }
            from = stop + 1
        }
        return nil
    }
    /// The pieces between the commas from `a` to `stop`, without the "and" in front. `clauses`: whole short sentences too.
    private static func pieces(_ w: [String], _ b: [String], _ a: Int, _ stop: Int, clauses: Bool) -> [Range<Int>]? {
        var out: [Range<Int>] = [], a = a, led = false
        for k in a..<(stop + 1) where k == stop || w[k].last == "," {
            var r = a..<(k + 1); a = k + 1
            while r.count > 1, ["and", "plus", "oh", "also", "then"].contains(b[r.lowerBound]) { led = led || b[r.lowerBound] == "and"; r = r.dropFirst() }
            // "a new hose, about 20 metres"
            if ["about", "roughly", "around", "maybe", "approximately", "ideally"].contains(b[r.lowerBound]), r.count > 1, r.count < 5, Polish.isNumber(b[r.lowerBound + 1]), let l = out.last { out[out.count - 1] = l.lowerBound..<r.upperBound; continue }
            out.append(r)
        }
        if !led, let l = out.last, let m = l.dropFirst().dropLast().last(where: { b[$0] == "and" }), !clauses, !pairs.contains(b[m - 1] + " " + b[m + 1]) { out[out.count - 1] = l.lowerBound..<m; out.append((m + 1)..<l.upperBound) }
        guard out.count > 2, out.allSatisfy({ r in
            let f = b[r.lowerBound], x = b[r]
            if r.count > 12 || ["because", "but", "so", "which", "who", "if", "when", "or", "while", "yes", "yeah", "maybe", "thanks", "thank", "sorry", "actually", "well", "please", "that", "this", "not", "then", "wait"].contains(f) || x.contains("or") && r.count < 5 { return false }
            if clauses { return r.count > 1 || !Polish.isFunctionWord(f) }
            return r.count < 9 && (!notAnItem.contains(f) || ["no", "those", "these"].contains(f) && r.count > 1) && !x.prefix { !["that", "who", "which"].contains($0) && !(["a", "the", "an", "those", "my"].contains(f) && subjects.contains($0)) }.contains { sentenceVerbs.contains($0) || subjects.contains($0) || Tidy.helpers.contains($0) || $0.hasSuffix("n't") }
        }) else { return nil }
        return out
    }
    /// "Guest list so far: …", "We need from the hardware store: …", "Things to tell the babysitter: …"
    private static func colon(_ w: [String], _ b: [String], _ from: Int, _ stop: Int) -> Found? {
        guard let c = (from..<max(from, min(stop, from + 12))).first(where: { w[$0].last == ":" }), c > from || names.contains(b[c]), stop > c + 2, w[stop].last != "?" else { return nil }
        let h = Array(b[from...c].drop(while: polite.contains))
        let need = h.firstIndex(of: "need").map { $0 + 1 == h.count || h[$0 + 1] != "to" } ?? false
        guard !h.contains(where: { ["he", "she", "they", "look", "looks", "looked", "seems", "sounds", "had", "was", "were"].contains($0) }) else { return nil }
        guard h.contains(where: names.contains) || need || h.contains("follows") || h.contains("following"), !h.contains(where: { ["not", "don't", "if", "one", "thing"].contains($0) }) else { return nil }
        let told = h.contains { ["things", "rules", "reasons", "notes", "points", "problems", "complaints", "tasks", "questions", "steps", "follows", "following"].contains($0) }
        guard let items = pieces(w, b, c + 1, stop, clauses: told) else { return nil }
        return Found(head: from..<(c + 1), items: items, rest: stop + 1, numbered: h.contains("steps"))
    }
    /// "Weekly menu: Monday lentil curry, Tuesday leftovers, …", "Weekend plan. Saturday morning surf lesson. …"
    private static func dayByDay(_ w: [String], _ b: [String], _ from: Int, _ stop: Int) -> Found? {
        let c = (from...stop).first { w[$0].last == ":" } ?? stop
        guard c - from < 8, w[c].last == ":" || w[c].last == ".", c + 5 < w.count else { return nil }
        let h = Array(b[from...c].drop(while: polite.contains))
        guard h.contains(where: { ["menu", "list", "plan", "schedule", "timetable", "routine", "split", "workouts", "meals", "week", "weekend", "agenda", "programme", "program", "rota"].contains($0) }), !h.contains(where: { ["not", "no", "was", "changed", "is", "about", "that's"].contains($0) }) else { return nil }
        var items: [Range<Int>] = [], a = c + 1, seen: Set<String> = []
        for k in (c + 1)..<w.count where k == w.count - 1 || w[k].last == "," || stops(w[k]) {
            let s = b[a] == "and" && a < k ? a + 1 : a
            let part = s + 1 < w.count && ["morning", "afternoon", "evening", "night"].contains(b[s + 1]) ? b[s] + b[s + 1] : b[s]
            guard days.contains(b[s]), k > s, k - s < 12, w[k].last != "?", seen.insert(part).inserted else { break }
            items.append(s..<(k + 1)); a = k + 1
        }
        guard items.count > 2, a >= w.count || stops(w[a - 1]) else { return nil }
        return Found(head: from..<(c + 1), items: items, rest: a, numbered: false)
    }
    /// "Pharmacy list. Ibuprofen 400, nasal spray, plasters.", "Things to pack for the trek. Headlamp. Rain jacket. …", "Reasons I'm leaving. One the chairs. Two the noise. …"
    private static func sentences(_ w: [String], _ b: [String], _ from: Int, _ stop: Int) -> Found? {
        guard w[stop].last == ".", stop - from < 9, stop + 3 < w.count, !w[from..<stop].contains(where: shuts) else { return nil }
        let h = Array(b[from...stop].drop(while: polite.contains))
        let next = (stop + 1..<w.count).first { stops(w[$0]) } ?? w.count - 1
        // "Groceries. Bananas, rice, …"
        if h.count == 1, ["groceries", "ingredients", "supplies", "toppings", "snacks"].contains(h[0]), w[next].last != "?", let items = pieces(w, b, stop + 1, next, clauses: false), items.count > 3 { return Found(head: from..<(stop + 1), items: items, rest: next + 1, numbered: false) }
        // "Make me a checklist with the following items. Passports, …", "Please send the new tenant these documents. The floor plan, …"
        if h.count > 3, let l = h.last, l.hasSuffix("s"), l.count > 3, h[h.count - 2] == "following" || h[h.count - 2] == "these" && !["with", "like", "about", "all"].contains(h[h.count - 3]) || h.suffix(3).elementsEqual(["with", "these", "items"]), h.contains(where: { doing.contains($0) || ["need", "needs", "want", "include", "bring", "add", "send"].contains($0) }), !h.contains(where: { $0.hasSuffix("n't") || ["not", "never", "if", "did", "was", "were", "had", "love", "loved", "hate"].contains($0) }), w[next].last != "?", b[(stop + 1)...next].contains("and"), let items = pieces(w, b, stop + 1, next, clauses: false), items.count > 2 { return Found(head: from..<(stop + 1), items: items, rest: next + 1, numbered: false) }
        // "Guest list so far. …"
        if h.count > 2, h.count < 6, h.suffix(2).elementsEqual(["so", "far"]), names.contains(h[h.count - 3]), !h.contains(where: { subjects.contains($0) || sentenceVerbs.contains($0) }), let items = pieces(w, b, stop + 1, next, clauses: false), items.count > 2 { return Found(head: from..<(stop + 1), items: items, rest: next + 1, numbered: false) }
        guard h.count > 1, !["the", "a", "this", "that", "these", "those", "no", "any", "some", "i", "we", "it"].contains(h[0]) else { return nil }
        let cut = h.indices.first { $0 > 0 && ["for", "from", "to", "of", "on", "in", "at", "about", "before", "after", "i", "i'm", "we", "we're"].contains(h[$0]) } ?? h.count
        let after = (stop + 1..<w.count).first { stops(w[$0]) } ?? w.count - 1
        // One sentence with commas under "Pharmacy list."
        if h.count < 4, h.last == "list", !h.contains(where: { ["wine", "mailing", "waiting", "price", "set", "guest", "nice", "good", "great", "long", "short"].contains($0) }), !h.contains(where: { Polish.isFunctionWord($0) || Tidy.helpers.contains($0) || doing.contains($0) }), let items = pieces(w, b, stop + 1, after, clauses: false), items.count > 2 { return Found(head: from..<(stop + 1), items: items, rest: after + 1, numbered: false) }
        guard ["things", "reasons", "ideas", "items", "stuff", "rules", "questions"].contains(h[cut - 1]), cut < h.count else { return nil }
        var items: [Range<Int>] = [], i = stop + 1
        while i < w.count { let e = (i..<w.count).first { stops(w[$0]) } ?? w.count - 1; items.append(i..<(e + 1)); i = e + 1 }
        let count = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        let told = items.enumerated().prefix { k, r in k < 9 && r.count > 1 && (b[r.lowerBound] == count[k] || w[r.lowerBound] == "\(k + 1)") }
        if told.count > 1, told.count == items.count || told.count > 2 { return Found(head: from..<(stop + 1), items: told.map { $1.dropFirst() }, rest: told.last!.element.upperBound, numbered: true) }
        guard (3...12).contains(items.count), items.allSatisfy({ r in r.count < 10 && w[r.upperBound - 1].last != "?" && !notAnItem.contains(b[r.lowerBound]) && !["i", "that", "this", "thanks", "see", "love"].contains(b[r.lowerBound]) }) else { return nil }
        let short = items.allSatisfy { r in !b[r].contains { sentenceVerbs.contains($0) || subjects.contains($0) || Tidy.helpers.contains($0) } }
        return short ? Found(head: from..<(stop + 1), items: items, rest: w.count, numbered: false) : nil
    }
    /// "Grocery run, rice, tofu, …", "Groceries oat milk, bananas, …", "Today I'm grateful for, …", "Do the following, …, then …, then …"
    private static func comma(_ w: [String], _ b: [String], _ from: Int, _ stop: Int) -> Found? {
        guard stop - from > 5, w[stop].last != "?", let c = (from..<stop).first(where: { w[$0].last == "," && !polite.contains(b[$0]) }) else { return nil }
        // "so for the AI, do the following, read …, then list …, then tell me …"
        if let f = (from + 1..<stop).first(where: { b[$0] == "following" && w[$0].last == "," && b[$0 - 1] == "the" }), f - from < 12 {
            var out: [Range<Int>] = [], a = f + 1
            for k in (f + 1)...stop where k == stop || w[k].last == "," && ["then", "and"].contains(b[k + 1]) { out.append(["then", "and"].contains(b[a]) && a < k ? (["then"].contains(b[a + 1]) ? a + 2 : a + 1)..<(k + 1) : a..<(k + 1)); a = k + 1 }
            if out.count > 2, out.allSatisfy({ $0.count > 1 && $0.count < 25 && doing.contains(b[$0.lowerBound]) || Kinds.isDoing(b[$0.lowerBound]) }) { return Found(head: from..<(f + 1), items: out, rest: stop + 1, numbered: b[(f + 1)...stop].contains("then")) }
        }
        let h = Array(b[from...c].drop(while: polite.contains)), at = c + 1 - h.count
        if h.count == 2, ["grocery", "shopping", "supermarket", "pharmacy", "market"].contains(h[0]), ["run", "trip", "list", "stuff"].contains(h[1]) {
            if let items = pieces(w, b, c + 1, stop, clauses: false) { return Found(head: from..<(c + 1), items: items, rest: stop + 1, numbered: false) }
        }
        if h.count < 7, h.count > 2, h.suffix(2) == ["grateful", "for"] || h.suffix(2) == ["thankful", "for"], let items = pieces(w, b, c + 1, stop, clauses: false) { return Found(head: from..<(c + 1), items: items, rest: stop + 1, numbered: false) }
        // "I want you to do four things when you get in feed the fish, take the bins out, …": as many as were announced.
        if let t = (from + 1..<min(c, from + 9)).first(where: { ["things", "jobs", "tasks", "favours"].contains(b[$0]) }), let n = ["three", "four", "five", "six"].firstIndex(of: b[t - 1]), let v = (t + 1..<max(t + 1, min(c, t + 8))).first(where: { doing.contains(b[$0]) }), v == t + 1 || ["when", "before", "after", "for", "while", "once", "today", "tomorrow"].contains(b[t + 1]), !["to", "you", "i", "we"].contains(b[v - 1]),
           let items = pieces(w, b, v, stop, clauses: true), items.count == n + 3, items.allSatisfy({ doing.contains(b[$0.lowerBound]) || Kinds.isDoing(b[$0.lowerBound]) }) { return Found(head: from..<v, items: items, rest: stop + 1, numbered: false) }
        // "Landlord list broken hob light, the loose banister, …"
        if h.count > 3, h[1] == "list", !Polish.isFunctionWord(h[0]), !doing.contains(h[0]), !["price", "mailing", "waiting", "wine", "guest", "nice", "long", "short"].contains(h[0]), !Polish.isFunctionWord(h[2]) || ["the", "a", "my"].contains(h[2]), let items = pieces(w, b, at + 2, stop, clauses: false), items.count > 3 { return Found(head: from..<(at + 2), items: items, rest: stop + 1, numbered: false) }
        // "Guest list so far, Amadou and Britt, Uncle Ferdie, …"
        if h.count > 2, h.count < 6, h.suffix(2).elementsEqual(["so", "far"]), names.contains(h[h.count - 3]), !h.contains(where: { subjects.contains($0) || sentenceVerbs.contains($0) }), let items = pieces(w, b, c + 1, stop, clauses: false) { return Found(head: from..<(c + 1), items: items, rest: stop + 1, numbered: false) }
        // "Please send me these documents, the floor plan, the heating manual, and …"
        if h.count > 3, let l = h.last, l.hasSuffix("s"), l.count > 3, h[h.count - 2] == "following" || h[h.count - 2] == "these" && !["with", "like", "about", "all"].contains(h[h.count - 3]), doing.contains(h[0]) || h[0] == "please" && doing.contains(h[1]) || h[0] == "send", b[c...stop].contains("and"), let items = pieces(w, b, c + 1, stop, clauses: false) { return Found(head: from..<(c + 1), items: items, rest: stop + 1, numbered: false) }
        // No pause after the heading.
        if h.count > 1, h.count < 5, ["groceries", "ingredients", "supplies"].contains(h[0]), !Polish.isFunctionWord(h[1]), !doing.contains(h[1]), !Tidy.helpers.contains(h[1]), !["are", "is", "were", "cost", "costs"].contains(h[1]), let items = pieces(w, b, at + 1, stop, clauses: false), items.count > 3 { return Found(head: from..<(at + 1), items: items, rest: stop + 1, numbered: false) }
        return nil
    }
    /// "Breakfast order 6 croissants 4 rolls 2 pretzels 1 rye bread"
    private static func amounts(_ w: [String], _ b: [String], _ from: Int, _ stop: Int) -> Found? {
        guard let o = (from..<max(from, min(stop, from + 4))).first(where: { ["order", "list", "groceries"].contains(b[$0]) }), o + 6 <= stop, !w[from..<stop].contains(where: shuts), !b[from...o].contains(where: { Polish.isFunctionWord($0) && !polite.contains($0) || ["in", "to", "can", "please"].contains($0) }) else { return nil }
        var at: [Int] = []
        for k in (o + 1)...stop where Polish.isNumber(w[k]) && (k == o + 1 || !Polish.isNumber(w[k - 1])) { at.append(k) }
        guard at.count > 2, at[0] == o + 1 else { return nil }
        let items = at.indices.map { at[$0]..<($0 + 1 < at.count ? at[$0 + 1] : stop + 1) }
        guard items.allSatisfy({ (2...5).contains($0.count) && !b[$0].contains { sentenceVerbs.contains($0) || subjects.contains($0) || ["at", "on", "by", "to", "and", "or", "pm", "am"].contains($0) } }) else { return nil }
        return Found(head: from..<(o + 1), items: items, rest: stop + 1, numbered: false)
    }
    /// "a new hose, about 20 metres" is one thing.
    static func withSizes(_ f: Found, _ b: [String]) -> Found {
        var f = f, out: [Range<Int>] = []
        for r in f.items {
            if ["about", "roughly", "around", "approximately"].contains(b[r.lowerBound]), (2...4).contains(r.count), Polish.isNumber(b[r.lowerBound + 1]), let l = out.last, l.upperBound == r.lowerBound { out[out.count - 1] = l.lowerBound..<r.upperBound } else { out.append(r) }
        }
        f.items = out.count > 1 ? out : f.items
        return f
    }
}
