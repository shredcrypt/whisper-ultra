import Foundation

/// Writes a spoken list as a list: "grocery list, milk, eggs, and bread", "one, … two, …", "first, … second, … third, …",
/// "bullet point … bullet point …". Plain rules, English only. A sentence that merely has commas in it stays a sentence.
enum Lists {
    typealias Word = LiveTranscript.Word
    struct Found { var head: Range<Int>, items: [Range<Int>], rest: Int, numbered: Bool, command = false }

    /// The text with its lists, or nil when nothing in it is a list.
    static func text(_ words: [Word]) -> String? {
        guard words.count >= 4, !words.contains(where: { $0.text.contains("\n") }) else { return nil }
        let w = words.map(\.text), b = w.map(Polish.bare)
        // "To-do list. One, … Two, …": the counting says more than the commas.
        let m = marked(w, b), n = named(w, b)
        guard let f = m == nil || (n.map { $0.rest <= m!.items[0].lowerBound } ?? false) ? n : m else { return nil }
        var out = f.command ? "" : head(Array(w[f.head]))
        // The sentences before "Grocery list:" are a paragraph of their own.
        let start = f.head.lowerBound
        if start > 0 { out = w[..<start].joined(separator: " ") + (out.isEmpty ? "" : "\n\n" + out) }
        let long = f.items.contains { !single(w, b, $0) }          // whole paragraphs keep their full stops
        let items = f.items.map { item(Array(w[$0]), full: long) }
        for (i, t) in items.enumerated() { out += (out.isEmpty ? "" : "\n") + (f.numbered ? "\(i + 1). " : "- ") + t }
        if f.rest < words.count {
            let rest = Array(words[f.rest...])
            out += "\n\n" + (text(rest) ?? Polish.capitalised(rest.map(\.text).joined(separator: " ")))
        }
        return out
    }
    /// Does this text end in a list line, or start with one?
    static func isLine(_ s: Substring) -> Bool { s.range(of: #"^\s*(-|•|\d{1,2}\.) \S"#, options: .regularExpression) != nil }

    private static func ends(_ s: String) -> Bool { s.last.map { ",.:;?!—–".contains($0) } ?? false }
    private static func stops(_ s: String) -> Bool { s.last.map { ".?!".contains($0) } ?? false }

    /// One sentence at most. "Call the bank. And" is one: the "and" belongs to the next item.
    private static func single(_ w: [String], _ b: [String], _ r: Range<Int>) -> Bool {
        let e = r.last { !connectors.contains(b[$0]) } ?? r.lowerBound
        return !(r.lowerBound..<e).contains { stops(w[$0]) }
    }

    /// "I need three things." → "I need three things:"
    private static func head(_ w: [String]) -> String {
        var t = w.joined(separator: " ")
        while let l = t.last, ",;.—– ".contains(l) { t.removeLast() }
        if let l = t.last, !":?!".contains(l) { t += ":" }
        return Polish.capitalised(t)
    }
    private static func item(_ w: [String], full: Bool) -> String {
        var w = w
        while w.count > 1, let l = w.last, connectors.contains(Polish.bare(l)) { w.removeLast() }
        var t = w.joined(separator: " ")
        while let l = t.last, ",;: ".contains(l) { t.removeLast() }
        if t.last == ".", !full, !w.last!.dropLast().contains(".") { t.removeLast() }
        // "iPhone" and "example.com" keep their own spelling.
        if let f = w.first, f.trimmingCharacters(in: .punctuationCharacters).allSatisfy({ $0.isLowercase || "'’-".contains($0) }) { t = Polish.capitalised(t) }
        return t
    }
    private static let connectors: Set<String> = ["and", "then", "also", "plus"]

    // MARK: "one, … two, …", "first, … second, …", "number one … number two …", "bullet point … bullet point …"

    private static let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    private static let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]
    private static let last: Set<String> = ["finally", "lastly"]
    private enum Style: Equatable { case bullet, plain, ordinal, called(String) }
    /// What follows shows that the number is part of the sentence: "step one is …", "one of them …".
    private static let goesOn: Set<String> = ["is", "was", "are", "were", "of", "or", "to", "in", "on", "at", "for", "has", "had", "will", "would", "goes", "went", "comes", "came", "that", "which", "who", "about", "says", "said", "should", "can", "could", "might", "needs", "isn't", "wasn't"]
    private static let subjects: Set<String> = ["i", "i'm", "i'd", "i'll", "we", "we'll", "we're", "you", "you'll", "he", "she", "they", "it", "it's", "there", "there's", "let's", "please"]

    private static func marked(_ w: [String], _ b: [String]) -> Found? {
        func fresh(_ i: Int) -> Bool {          // a clause begins here
            if i == 0 || ends(w[i - 1]) { return true }
            return connectors.contains(b[i - 1]) && (i == 1 || ends(w[i - 2]))
        }
        func numbered(_ i: Int, _ n: Int) -> Bool { b[i] == numbers[n - 1] || b[i] == "\(n)" }
        /// Marker number `n` at word `i`: how many words it takes.
        func mark(_ i: Int, _ n: Int, _ style: Style) -> Int? {
            func after(_ len: Int) -> Int? { i + len < w.count && (ends(w[i + len - 1]) || !goesOn.contains(b[i + len])) ? len : nil }
            switch style {
            case .bullet:
                var j = i
                if ["next", "new", "another", "last"].contains(b[j]) || ordinals.contains(b[j]) { j += 1 }
                guard j < w.count, b[j] == "bullet", i == 0 || ends(w[i - 1]) || !Polish.isFunctionWord(b[i - 1]) || connectors.contains(b[i - 1]) else { return nil }
                if j + 1 < w.count, b[j + 1] == "point" { return after(j + 2 - i) }
                return fresh(i) && (ends(w[j]) || j > i) ? after(j + 1 - i) : nil
            case .called(let name):
                guard n <= numbers.count, i + 1 < w.count, b[i] == name, numbered(i + 1, n), !ends(w[i]), i == 0 || ends(w[i - 1]) || !Polish.isFunctionWord(b[i - 1]) || connectors.contains(b[i - 1]) else { return nil }
                return after(2)
            case .plain:
                // "I need three things one, fix the login, two, …" comes without a mark in front.
                guard n <= numbers.count, fresh(i) || (n == 1 && announced.contains(b[i - 1])), numbered(i, n), ends(w[i]) else { return nil }
                return after(1)
            case .ordinal:
                guard fresh(i) else { return nil }
                if n >= 3, last.contains(b[i]) { return after(1) }
                guard n <= ordinals.count, b[i] == ordinals[n - 1] || b[i] == ordinals[n - 1] + "ly" else { return nil }
                if n == 1, i + 2 < w.count, b[i + 1] == "of", b[i + 2] == "all" { return after(3) }
                return ends(w[i]) || (i + 1 < w.count && subjects.contains(b[i + 1])) ? after(1) : nil
            }
        }
        var best: Found?
        for style in [Style.bullet, .called("number"), .called("step"), .called("point"), .called("item"), .plain, .ordinal] {
            var at: [(from: Int, to: Int)] = [], i = 0, closed = false
            while i < w.count, !closed {
                if let len = mark(i, at.count + 1, style) { closed = style == .ordinal && last.contains(b[i]); at.append((i, i + len)); i += len } else { i += 1 }
            }
            guard at.count >= 2 else { continue }
            let head = 0..<at[0].from
            // Two are enough when they are plainly counted, or when they were announced; "First, thanks. Second, sorry." is a letter.
            if style == .ordinal, at.count < 3, !announces(w, b, head) { continue }
            var items = at.indices.map { k in at[k].to..<(k + 1 < at.count ? at[k + 1].from : w.count) }
            guard items.allSatisfy({ (1...60).contains($0.count) }) || (items.dropLast().allSatisfy { (1...60).contains($0.count) } && !items.last!.isEmpty) else { continue }
            guard items.allSatisfy({ r in r.contains { !connectors.contains(b[$0]) } }) else { continue }
            // The last point ends where the others do: after one sentence, when they are one sentence each.
            var rest = w.count
            if items.dropLast().allSatisfy({ single(w, b, $0) }), let e = items.last!.first(where: { stops(w[$0]) }) { rest = e + 1; items[items.count - 1] = items.last!.lowerBound..<rest }
            guard items.last!.count <= 60 else { continue }
            let f = Found(head: lead(w, head), items: items, rest: rest, numbered: style != .bullet)
            if best == nil || f.items[0].lowerBound < best!.items[0].lowerBound { best = f }
        }
        return best
    }
    private static let announced: Set<String> = ["things", "points", "steps", "reasons", "tasks", "questions", "ideas", "options", "topics", "items", "goals", "issues", "problems", "bugs", "changes", "parts", "ways", "rules", "notes", "following"]
    private static func announces(_ w: [String], _ b: [String], _ head: Range<Int>) -> Bool {
        head.last.map { w[$0].hasSuffix(":") } == true || b[lead(w, head)].contains(where: announced.contains)
    }
    /// The last sentence before the list.
    private static func lead(_ w: [String], _ head: Range<Int>) -> Range<Int> {
        guard !head.isEmpty else { return head }
        let from = head.dropLast().last { stops(w[$0]) }.map { $0 + 1 } ?? head.lowerBound
        return from..<head.upperBound
    }

    // MARK: "Grocery list, milk, eggs, and bread"

    private static let nouns: Set<String> = ["list", "checklist", "to-dos", "todos", "agenda", "groceries", "ingredients", "bullets"]
    /// Kinds of list that people say before they say what is on it.
    private static let kinds: Set<String> = ["grocery", "groceries", "shopping", "to-do", "todo", "do", "packing", "task", "tasks", "reading", "wish", "bucket", "bullet", "bulleted", "point", "numbered", "number", "checklist", "to-dos", "todos", "ingredients", "bullets"]
    private static let opening: Set<String> = ["okay", "ok", "so", "hey", "alright", "right", "well", "and", "now", "here's", "here", "is", "this", "it's", "for", "a", "an", "the", "my", "our", "your", "new", "today's", "tomorrow's", "make", "create", "start", "write", "need", "have", "got", "made", "wrote", "i", "we", "i've", "let's", "me", "let", "quick", "little", "short", "long", "weekly", "daily"]
    private static let tail: Set<String> = ["for", "today", "tomorrow", "tonight", "this", "of", "on"]
    /// What a list item never begins with.
    private static let notAnItem: Set<String> = ["i", "i'm", "i've", "i'll", "i'd", "we", "we're", "we'll", "we've", "you", "you're", "he", "she", "they", "it", "it's", "its", "that", "that's", "which", "who", "whose", "where", "when", "while", "if", "but", "so", "because", "then", "or", "is", "are", "was", "were", "has", "had", "have", "will", "would", "can", "could", "should", "please", "thanks", "thank", "anyway", "okay", "ok", "yeah", "yes", "no", "not", "as", "since", "though", "although", "etc", "let", "let's", "there", "there's", "this", "these", "those", "how", "what", "why", "to", "in", "on", "at", "with", "for", "from", "by", "right", "too", "though", "however", "maybe", "hopefully", "just", "also",
                                                 "went", "bought", "came", "got", "made", "saw", "took", "did", "gave", "left", "found", "told", "said", "ran", "sent", "forgot", "wrote", "put", "lost", "kept", "began", "thought"]
    private static let sentenceVerbs: Set<String> = ["is", "are", "was", "were", "am", "isn't", "aren't", "wasn't", "weren't"]
    /// "and" belongs to the thing itself.
    private static let pairs: Set<String> = ["mac cheese", "macaroni cheese", "salt pepper", "butter jelly", "butter jam", "fish chips", "cookies cream", "half half", "gin tonic", "ham eggs", "bacon eggs", "chips salsa", "q a", "r d", "rock roll", "black white", "back forth", "wine cheese", "oil vinegar", "rice beans"]

    private static func named(_ w: [String], _ b: [String]) -> Found? {
        for l in b.indices where nouns.contains(b[l]) || (b[l] == "points" && l > 0 && b[l - 1] == "bullet") || (b[l] == "do" && l > 0 && b[l - 1] == "to" && w[l].hasSuffix(":")) {
            let from = b[..<l].indices.last { stops(w[$0]) }.map { $0 + 1 } ?? 0
            let known = kinds.contains(b[l]) || b[l] == "points" || (l > 0 && kinds.contains(b[l - 1]))
            let qualifier = b[l] == "list" || b[l] == "points" ? max(from, l - (l > 1 && (b[l - 1] == "do" && b[l - 2] == "to" || b[l - 1] == "point") ? 2 : 1)) : l
            let plainly = b[from..<max(from, qualifier)].allSatisfy(opening.contains)
            // Up to where the lead goes: "grocery list", "packing list for Lisbon", "for the grocery list I need".
            var m = l
            if !ends(w[l]) {
                if let e = need(b, w, l + 1), let f = build(w, b, from, e, least: 3) { return f }
                let mark = (l + 1..<min(l + 7, w.count)).first { ends(w[$0]) }
                if l + 1 < w.count, tail.contains(b[l + 1]), let e = mark, w[e].hasSuffix(":") || (w[e].hasSuffix(".") && (known && plainly)) || (b[l + 1] != "of" && !w[e].hasSuffix(".") && lets(w, b, l, e) == nil) {
                    m = e
                } else if known, plainly, let e = lets(w, b, l, mark ?? w.count - 1), let f = build(w, b, from, e, least: 3) {
                    return f            // "Shopping list Apples, bananas, …": the model heard no pause
                } else { continue }
            }
            guard m + 1 < w.count, let end = w[m].last, end != "!", end != "?" || b[from..<l].contains(where: ["make", "create", "write", "start"].contains) else { continue }
            if end != ":" && !(known && plainly || end == "?" && b[l] == "list") { continue }
            let start = need(b, w, m + 1) ?? m + 1
            if let f = build(w, b, from, start, least: end == ":" ? 2 : 3) { return f }
        }
        return nil
    }
    /// Where the things begin when no mark stands between them and the lead: "grocery list | milk, eggs", "packing list for the trip | sunscreen, …".
    private static func lets(_ w: [String], _ b: [String], _ l: Int, _ mark: Int) -> Int? {
        guard mark > l else { return nil }
        if let c = (l + 1...mark).first(where: { w[$0].first?.isUppercase == true && b[$0] != "i" && !b[$0].hasPrefix("i'") }), !tail.contains(b[c - 1]) { return c }
        guard w[mark].hasSuffix(",") else { return nil }
        var i = l + 1
        if ["today", "tomorrow", "tonight"].contains(b[i]) { i += 1 }
        else if b[i] == "for" {
            i += 1
            if i < mark, ["the", "my", "our", "this", "a"].contains(b[i]) { i += 1 }
            i += 1
            return i == mark ? i : nil          // more than one word: nobody knows where the lead ends
        }
        return i <= mark && mark - i < 3 && !about.contains(b[i]) && !Polish.isFunctionWord(b[i]) ? i : nil
    }
    /// "Shopping list app, …" is about lists.
    private static let about: Set<String> = ["app", "apps", "item", "items", "idea", "ideas", "maker", "template", "templates", "page", "feature", "features", "thing", "things", "view", "formatting", "format", "button", "entries", "entry"]
    /// "I need", "we need to buy", "I have to get": where the things themselves begin.
    private static func need(_ b: [String], _ w: [String], _ at: Int) -> Int? {
        var i = at
        guard i + 1 < b.count, ["i", "we", "you"].contains(b[i]) else { return nil }
        i += 1
        if ["also", "just", "still", "really"].contains(b[i]) { i += 1 }
        guard i < b.count, ["need", "want", "have"].contains(b[i]), !ends(w[i]) || w[i].hasSuffix(":") else { return nil }
        i += 1
        if i + 1 < b.count, b[i] == "to", ["buy", "get", "grab", "do", "pack", "bring"].contains(b[i + 1]) { i += 2 } else if i < b.count, b[i] == "to" { return nil }
        return i < b.count ? i : nil
    }
    private static func build(_ w: [String], _ b: [String], _ from: Int, _ start: Int, least: Int) -> Found? {
        var items: [Range<Int>] = [], rest = start, i = start
        // Sentence by sentence: "Milk, eggs, bread." or "Milk. Eggs. Bread."
        while i < w.count {
            let stop = (i..<w.count).first { stops(w[$0]) } ?? w.count - 1
            var parts: [Range<Int>] = [], a = i
            for k in i...stop where k == stop || ends(w[k]) { parts.append(a..<(k + 1)); a = k + 1 }
            guard let good = things(parts, w, b, short: !items.isEmpty || parts.count == 1) else { break }
            items += good; i = stop + 1; rest = i
            if items.count >= 3, good.count > 1 { break }
        }
        guard items.count >= least, start > from else { return nil }
        // "Check the docs, the wiki" after "the list": more of the same sentence.
        if b[from] == "the", b[items[0].lowerBound] == "the" { return nil }
        let said = b[from..<start].filter { !["okay", "ok", "so", "a", "make", "create", "start", "new"].contains($0) }.joined(separator: " ")
        let command = ["bullet list", "bulleted list", "bullet point list", "bullet points", "bullets", "numbered list", "number list"].contains(said)
        let numbered = b[from..<start].contains { ["numbered", "number", "top", "ranking", "steps"].contains($0) }
        return Found(head: from..<start, items: items, rest: rest, numbered: numbered, command: command)
    }
    /// The things on the list, or nil when one of them is no thing at all.
    private static func things(_ parts: [Range<Int>], _ w: [String], _ b: [String], short: Bool) -> [Range<Int>]? {
        var out: [Range<Int>] = []
        for (k, p) in parts.enumerated() {
            var r = p
            let led = b[r.lowerBound] == "and" || b[r.lowerBound] == "plus"
            if led { r = r.dropFirst() }
            if let f = r.first, b[f] == "also" || b[f] == "then", led { r = r.dropFirst() }
            guard let f = r.first, r.count <= (short ? 5 : 8), !notAnItem.contains(b[f]), !b[r].contains(where: sentenceVerbs.contains) else { return nil }
            // "smoked salmon" is a thing, "called Bob" and "walked to the shop" are what somebody did.
            if b[f].hasSuffix("ed"), b[f].count > 4, r.count > 2 || (r.count == 2 && w[f + 1].first?.isUppercase == true) { return nil }
            // "eggs and bread" at the end are two, "mac and cheese" is one.
            if k == parts.count - 1, !led, parts.count > 1, let m = r.first(where: { b[$0] == "and" }), m > r.lowerBound, m < r.upperBound - 1, m - r.lowerBound <= 3, r.upperBound - m - 1 <= 3,
               !pairs.contains(b[m - 1] + " " + b[m + 1]) {
                out += [r.lowerBound..<m, (m + 1)..<r.upperBound]
            } else { out.append(r) }
        }
        return out
    }
}
