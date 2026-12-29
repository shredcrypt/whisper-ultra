import Foundation

/// Lists that are asked for or led to in so many words: "new bullet … new bullet …", "to-do colon …", "we're hiring for three roles. A designer, …",
/// "here's the plan. First we …, then we …, and finally we …". Only looked for when nothing else in the text is a list.
extension Lists {
    static func talked(_ words: [Word]) -> String? {
        guard words.count >= 4, !words.contains(where: { $0.text.contains("\n") }) else { return nil }
        if let t = marks(words) { return text(t) ?? steps(t) ?? Tidy.shared.list(t) ?? talked(t) ?? Polish.text(t) }
        let w = words.map(\.text), b = w.map(Polish.bare)
        let known: Found? = lettered(w, b) ?? choices(w, b) ?? bullets(w, b) ?? announced(w, b) ?? short(w, b) ?? headed(w, b)
        let rest: Found? = known ?? course(w, b) ?? aisle(w, b) ?? chores(w, b) ?? mentioned(w, b)
        guard let f = rest ?? underHead(w, b) else { return nil }
        return written(words, w, b, f)
    }
    /// The text with what was found in it written as a list.
    static func written(_ words: [Word], _ w: [String], _ b: [String], _ f: Found) -> String {
        let f = begunAnew(counted(withSizes(allOf(f, w, b), b), b), w, b)
        var out = f.head.lowerBound > 0 ? w[..<f.head.lowerBound].joined(separator: " ") + "\n\n" : ""
        let asked = ["make a list", "make me a list", "make a bullet list", "new list", "start a list", "create a list", "bullet list", "write a list"].contains(b[f.head].joined(separator: " "))
        if !f.head.isEmpty, !asked { out += title(Array(w[f.head])) + "\n" }
        var items = f.items.map { item(Array(w[$0]), full: false) }
        // "10 notebooks, five highlighters": all of them in digits.
        if items.contains(where: { $0.first?.isNumber ?? false }) {
            for (n, x) in ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"].enumerated() where n > 0 { for k in items.indices where items[k].lowercased().hasPrefix(x + " ") { items[k] = "\(n + 1)" + items[k].dropFirst(x.count) } }
        }
        if f.asks { items = items.map { $0.last == "?" ? $0 : $0 + "?" } }
        out += items.enumerated().map { (f.numbered ? "\($0 + 1). " : "- ") + Polish.capitalised($1) }.joined(separator: "\n")
        // "… offline support and keyboard shortcuts?": the question is over the list.
        if out.last == "?", !f.numbered, !f.asks, f.items.dropLast().allSatisfy({ w[$0.upperBound - 1].last != "?" }) { out.removeLast() }
        if f.rest < w.count {
            let rest = Array(words[f.rest...])
            out += "\n\n" + (text(rest) ?? steps(rest) ?? Tidy.shared.list(rest) ?? talked(rest) ?? Polish.capitalised(Polish.text(rest)))
        }
        return out
    }
    /// "Things I need from the pharmacy: plasters, | nasal spray, …": what stands right behind the colon is the first one. "milk, eggs bread, butter": eggs and bread are two.
    private static func allOf(_ f: Found, _ w: [String], _ b: [String]) -> Found {
        var f = f
        if let c = f.head.dropLast().last(where: { w[$0].last == ":" }), f.head.upperBound - c < 6, f.head.upperBound == f.items.first?.lowerBound { f.items.insert((c + 1)..<f.head.upperBound, at: 0); f.head = f.head.lowerBound..<(c + 1) }
        for k in f.items.indices.reversed() where f.items.count > 2 && !f.numbered && f.items[k].count == 2 {
            let i = f.items[k].lowerBound, pair = b[i] + " " + b[i + 1]
            if b[i].hasSuffix("s") || b[i] == "bread", food.contains(b[i]), food.contains(b[i + 1]), !["flour", "rolls", "sauce"].contains(b[i + 1]), !shut(w[i]), !foodPairs.contains(pair), !doubles.contains(pair) { f.items[k] = i..<(i + 1); f.items.insert((i + 1)..<(i + 2), at: k + 1) }
        }
        return f
    }
    private static func title(_ w: [String]) -> String {
        var t = w.joined(separator: " ")
        while let l = t.last, ",;.— ".contains(l) { t.removeLast() }
        return Polish.capitalised(":?".contains(t.last ?? " ") ? t : t + ":")
    }
    private static func shut(_ s: String) -> Bool { s.last.map { ",.:;?!".contains($0) } ?? false }

    /// "Hi Anna, new line, thanks for the notes, new paragraph, see you Monday": said to break the line. nil when it is not.
    static func broken(_ words: [Word]) -> [[Word]]? {
        let b = words.map { Polish.bare($0.text) }
        guard b.count > 3 else { return nil }
        func shuts(_ k: Int) -> Bool { k < 0 || k >= b.count || shut(words[k].text) }
        var at: [(Int, Int)] = [], paused = 0, i = 1
        while i < b.count {
            let n = b[i] == "newline" ? 1 : i + 1 < b.count && b[i] == "new" && ["line", "paragraph"].contains(b[i + 1]) ? 2 : 0
            guard n > 0, !shut(words[i].text) || n == 1 else { i += 1; continue }
            // "add a new line of code", "start on a new line", "the new line manager"
            if Polish.isFunctionWord(b[i - 1]) && !shuts(i - 1) && !["it", "me", "you", "him", "them", "us", "all"].contains(b[i - 1]) || ["add", "insert", "start", "open", "brand", "press", "type", "every", "each", "say", "said", "word", "words"].contains(b[i - 1]) || i + n < b.count && !shuts(i + n - 1) && ["of", "in", "for", "at", "to", "on", "is", "was", "are", "manager", "managers", "item", "items", "break", "breaks", "character", "characters"].contains(b[i + n]) { return nil }
            if shuts(i - 1), shuts(i + n - 1) { paused += 2 } else if shuts(i - 1) || shuts(i + n - 1) { paused += 1 }
            // "Dear all new paragraph the meeting is moved", "… on Friday period new line call him back", "… new line thanks": clear without a pause.
            let after = i + n < b.count ? b[i + n] : ""
            if paused == 0, ["period", "colon"].contains(b[i - 1]) && i > 2 || n == 2 && b[i + 1] == "paragraph" && (Polish.isFunctionWord(after) || Polish.isNumber(after) || ["first", "please", "thanks", "thank", "best", "regards"].contains(after)) || i > 3 && i + n + 4 > b.count && ["thanks", "thank", "cheers", "regards"].contains(after) { paused = 2 }
            at.append((i, n)); i += n
        }
        guard !at.isEmpty, at.count > 1 || paused > 1 else { return nil }
        var out: [[Word]] = [], from = 0
        for (k, n) in at + [(b.count, 0)] {
            var part = Array(words[from..<k])
            if !part.isEmpty, k < b.count { while let l = part[part.count - 1].text.last, ",;".contains(l) { part[part.count - 1].text.removeLast() } }
            // "Meeting notes colon new line …"
            if k < b.count, part.count > 1, part.count < 7, b[k - 1] == "colon" { part.removeLast(); while let l = part[part.count - 1].text.last, ",.:;".contains(l) { part[part.count - 1].text.removeLast() }; part[part.count - 1].text += ":" }
            // "… on Friday period new line …"
            if k < b.count, part.count > 2, b[k - 1] == "period", !["the", "a", "this", "that", "trial", "notice", "my", "her", "last", "first", "time", "each", "same", "grace"].contains(b[k - 2]) { part.removeLast(); while let l = part[part.count - 1].text.last, ",.:;".contains(l) { part[part.count - 1].text.removeLast() }; part[part.count - 1].text += "." }
            // "Dear Anna," and "Best," at the end of a letter keep theirs.
            if k < b.count, !part.isEmpty, !shut(part[part.count - 1].text), part.count < 5 && ["dear", "hi", "hello", "hey"].contains(b[from]) || ["best", "thanks", "cheers", "regards", "best regards", "kind regards", "warm regards", "best wishes", "many thanks", "sincerely", "yours sincerely", "all the best", "love"].contains(b[from..<k].joined(separator: " ")) { part[part.count - 1].text += "," }
            if out.count > 0 || from > 0, !part.isEmpty { part[0].text = Polish.capitalised(part[0].text) }
            if !part.isEmpty { out.append(part) }
            if k < b.count, n == 2, b[k + 1] == "paragraph", !out.isEmpty { out.append([]) }
            from = k + n
        }
        while out.last?.isEmpty == true { out.removeLast() }
        return out.filter { !$0.isEmpty }.count > 1 ? out : nil
    }
    /// "grocery list colon milk comma eggs": the marks are said. nil when none is.
    private static func marks(_ words: [Word]) -> [Word]? {
        let b = words.map { Polish.bare($0.text) }
        // "add to my list call mum comma book the car comma and return the books"
        if !b.contains("colon"), b.contains("comma"), let l = (2..<max(2, b.count - 3)).first(where: { b[$0] == "list" }), l < 6, ["my", "the", "our"].contains(b[l - 1]) || b[l - 1].count > 2 && ["my", "the", "our"].contains(b[l - 2]), b[..<l].contains(where: { ["add", "put"].contains($0) }), doing.contains(b[l + 1]) || b.filter({ $0 == "comma" }).count > 1, !Polish.isFunctionWord(b[l + 1]) {
            var told = words; told.insert(Word(text: "colon", start: words[l].end, end: words[l].end, confidence: 1), at: l + 1)
            return marks(told)
        }
        guard let c = b.firstIndex(of: "colon"), c > 0, c + 2 < b.count, !shut(words[c - 1].text) || words[c - 1].text.last == ",",
              nouns.contains(b[c - 1]) || titles.contains(b[c - 1]) || (max(0, c - 5)..<c).contains(where: { nouns.contains(b[$0]) || titles.contains(b[$0]) }) || b[c...].contains("comma") || c > 2 && b[0] == "what" && words[(c + 1)...].filter({ $0.text.last == "," }).count > 1 && !["cancer", "surgery", "health"].contains(b[c + 1]) else { return nil }
        guard !["my", "the", "his", "her", "a", "your"].contains(b[c - 1]), !Polish.isFunctionWord(b[c + 1]) || ["a", "an", "the", "my", "some"].contains(b[c + 1]) else { return nil }
        var out: [Word] = []
        for (i, x) in words.enumerated() {
            // "… comma publish on Friday period"
            if i > c, i == b.count - 1, b[i] == "period", b[c...].contains("comma") { continue }
            guard i == c || i > c && b[i] == "comma" && i + 1 < b.count, var l = out.last else { out.append(x); continue }
            while l.text.last.map({ ",.:;".contains($0) }) ?? false { l.text.removeLast() }
            l.text += i == c ? ":" : ","; out[out.count - 1] = l
        }
        return out
    }
    /// "make sure you, A, save the file, B, close the app, C, restart the computer"
    private static func lettered(_ w: [String], _ b: [String]) -> Found? {
        let at = letters(w), names = ["a", "b", "c", "d", "e", "f"]
        guard at.count > 1, at.count > 2 || at[0] > 0, zip(at, names).allSatisfy({ b[$0] == $1 }) else { return nil }
        let end = (at.last!..<w.count).first { stops(w[$0]) && $0 > at.last! }.map { $0 + 1 } ?? w.count
        let items = at.indices.map { (at[$0] + 1)..<($0 + 1 < at.count ? at[$0 + 1] : end) }
        guard items.allSatisfy({ (1...25).contains($0.count) }) else { return nil }
        let from = at[0] > 1 ? (0..<(at[0] - 1)).last { stops(w[$0]) }.map { $0 + 1 } ?? 0 : 0
        return Found(head: from..<at[0], items: items, rest: end, numbered: true)
    }
    /// "The options are option A keep the plan, option B upgrade, option C cancel"
    private static func choices(_ w: [String], _ b: [String]) -> Found? {
        var at: [Int] = []
        for i in b.indices.dropLast() where ["option", "plan", "choice", "team", "group"].contains(b[i]) && at.count < 6 && b[i + 1] == ["a", "b", "c", "d", "e", "f"][at.count] && (at.isEmpty || b[at[0]] == b[i]) { at.append(i) }
        guard at.count > 2, at[0] > 1, b[at[0] - 1] == "are" || shut(w[at[0] - 1]), zip(at, at.dropFirst()).allSatisfy({ (3...20).contains($1 - $0) && shut(w[$1 - 1]) }) else { return nil }
        let from = (0..<(at[0] - 1)).last { stops(w[$0]) }.map { $0 + 1 } ?? 0, end = (at.last!..<w.count).first { stops(w[$0]) }.map { $0 + 1 } ?? w.count
        guard b[from..<at[0]].contains(where: { ["options", "plans", "choices", "teams", "groups", "are"].contains($0) }), end - at.last! > 2, !b[at[0]..<end].contains("or") else { return nil }
        return Found(head: from..<at[0], items: at.indices.map { at[$0]..<($0 + 1 < at.count ? at[$0 + 1] : end) }, rest: end, numbered: false)
    }
    /// "Options: A, we wait. B, we sell.": whoever counts with letters speaks of "option B" later on.
    static func withLetters(_ t: String, _ words: [Word]) -> String {
        let w = words.map(\.text), at = letters(w)
        guard at.count > 1, at.allSatisfy({ w[$0].last != ")" }) else { return t }
        var lines = t.components(separatedBy: "\n")
        let rows = lines.indices.filter { lines[$0].firstMatch(of: #/^\d{1,2}\. /#) != nil }
        guard rows.count == at.count, zip(rows, 1...).allSatisfy({ lines[$0].hasPrefix("\($1). ") }), zip(rows, at).allSatisfy({ Polish.bare(String(lines[$0].split(separator: " ").dropFirst().first ?? "")) == Polish.bare(w[$1 + 1]) }) else { return t }
        for (r, a) in zip(rows, at) { lines[r] = String(w[a].first!) + "." + lines[r].drop { $0 != " " } }
        return lines.joined(separator: "\n")
    }
    /// Where "A, … B, … C, …" stand, when they count something.
    static func letters(_ w: [String]) -> [Int] {
        var at: [Int] = []
        for i in w.indices where at.count < 6 && w[i].count == 2 && ",.:)".contains(w[i].last!) {
            // "a) call Finn b) order chairs"
            if w[i].last == ")" { if w[i].lowercased().first == Array("abcdef")[at.count], i + 1 < w.count { at.append(i) }; continue }
            let small = w[i].first == Array("abcdef")[at.count] && (i > 0 && ":.?!".contains(w[i - 1].last ?? " ") || i > 0 && at.count > 0 && shut(w[i - 1]))
            guard small || w[i].first == Array("ABCDEF")[at.count], i + 1 < w.count, i == 0 || shut(w[i - 1]) || ["and", "to", "you", "should"].contains(Polish.bare(w[i - 1])) else { continue }
            at.append(i)
        }
        return at.count > (at.first.map { w[$0].first == "a" && !($0 > 1 && w[$0 - 1].last == ":") } ?? false ? 2 : 1) && zip(at, at.dropFirst()).allSatisfy { $1 - $0 > 1 } ? at : []
    }
    /// "new bullet call the bank new bullet cancel the card", "dash buy milk dash buy eggs", "dot point, …"
    private static func bullets(_ w: [String], _ b: [String]) -> Found? {
        for sign in [["new", "bullet"], ["next", "bullet"], ["dot", "point"], ["bullet"], ["dash"], ["new", "item"], ["next", "item"]] {
            var at: [Int] = [], i = 0
            while i + sign.count < b.count {
                if Array(b[i..<(i + sign.count)]) == sign, sign.count == 1 || !shut(w[i]) { at.append(i); i += sign.count } else { i += 1 }
            }
            guard at.count >= 2, let first = at.first, first == 0 || shut(w[first - 1]) else { continue }
            var items = at.indices.map { (at[$0] + sign.count)..<($0 + 1 < at.count ? at[$0 + 1] : b.count) }
            let last = items[items.count - 1], end = last.first { shut(w[$0]) && ".?!".contains(w[$0].last!) }.map { $0 + 1 } ?? b.count
            items[items.count - 1] = last.lowerBound..<end
            guard items.allSatisfy({ (1...25).contains($0.count) }) else { continue }
            // "Bullet trains", "a dash of salt", "dash to the shop": one word alone needs things to do behind it.
            if sign.count == 1 || sign[1] == "item" { guard items.allSatisfy({ doing.contains(b[$0.lowerBound]) }), sign != ["dash"] || at.count > 2 || shut(w[at[1] - 1]) else { continue } }
            let from = first > 0 ? (0..<(first - 1)).last { ".?!".contains(w[$0].last ?? " ") }.map { $0 + 1 } ?? 0 : 0
            return Found(head: from..<first, items: items, rest: end, numbered: false)
        }
        return nil
    }

    private static let counts = ["two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "2": 2, "3": 3, "4": 4, "5": 5, "6": 6, "7": 7, "8": 8, "9": 9, "10": 10]
    private static let vague: Set<String> = ["few", "some", "several", "couple", "these", "following"]
    static let announcing: Set<String> = Set("things points steps reasons tasks questions ideas options topics items goals issues problems bugs changes ways rules notes priorities choices requests concerns suggestions chores errands roles features updates requirements ingredients supplies names places books movies songs tips examples favours favors risks blockers asks decisions".split(separator: " ").map(String.init))
    private static let having: Set<String> = ["need", "needs", "have", "has", "got", "i've", "we've", "want", "hiring", "looking", "send", "bring", "buy", "get", "grab", "pack", "do", "are", "is", "fix", "cover", "discuss", "check", "here's", "here", "there's", "add", "bringing", "booking", "book", "order", "ordering", "includes", "include", "remember", "handle", "finish"]
    /// Whole clauses may stand under these.
    private static let clauses: Set<String> = ["bugs", "problems", "issues", "reasons", "questions", "goals", "steps", "tasks", "things", "rules", "changes", "points", "notes", "concerns", "requests", "priorities"]
    /// "We're hiring for three roles. A designer, a backend engineer and a community manager."
    private static func announced(_ w: [String], _ b: [String]) -> Found? {
        var from = 0
        while from < w.count {
            let stop = (from..<w.count).first { w[$0].last.map { ".?!:".contains($0) } ?? false } ?? w.count - 1
            defer { from = stop + 1 }
            // "ingredients, two cups of flour, …", "steps to reproduce, open the app, …", "the packing list is as follows, …"
            if let c = (from...stop).first(where: { w[$0].last == "," }), c < stop {
                let h = b[from...c]
                let follows = h.suffix(2).elementsEqual(["as", "follows"])
                let named = h.count == 1 && ["ingredients", "supplies", "attendees", "requirements", "deliverables", "materials", "equipment"].contains(h.first!) || h.starts(with: ["steps", "to"]) && h.count < 6
                if follows || named, let items = items(w, b, c + 1, stop, clauses: h.first == "steps" || follows), items.count > 2 { return Found(head: from..<(c + 1), items: items, rest: stop + 1, numbered: h.first == "steps") }
                // "Hi mum, can you send me a few things? My old camera, …"
            }
            guard stop + 1 < w.count, stop - from < 16, w[stop].last != "!" else { continue }
            let start = (from..<stop).last { w[$0].last == "," && $0 - from < 3 }.map { $0 + 1 } ?? from
            let h = Array(b[start...stop].drop { ["okay", "ok", "so", "and", "also", "hey", "well", "alright", "right", "now"].contains($0) })
            guard h.count > 1, !w[start..<stop].contains(where: { $0.last == "," }) else { continue }
            let next = stop + 1, end = (next..<w.count).first { w[$0].last.map { ".?!".contains($0) } ?? false } ?? w.count - 1
            let asks = w[stop].last == "?"
            // "I have three questions. What's the budget? Who's the owner? When is it due?"
            if h.contains("questions"), h.contains(where: having.contains) || w[stop].last == ":" && h.count < 9 || h.count < 8 && (h[0] == "questions" || h[0] == "my" && h[1] == "questions") && !h.contains(where: { sentenceVerbs.contains($0) && $0 != "are" }), !asks {
                var q: [Range<Int>] = [], i = next
                while i < w.count, let e = (i..<w.count).first(where: { w[$0].last.map { ".?!".contains($0) } ?? false }), w[e].last == "?", e - i < 25 { q.append(i..<(e + 1)); i = e + 1 }
                let n = h.lazy.compactMap { counts[$0] }.first
                if q.count >= 2, n == nil ? q.count > 2 : q.count == n { return Found(head: from..<next, items: q, rest: i, numbered: true) }
            }
            // "New list. Apples. Bananas. Cherries."
            if h.suffix(2).elementsEqual(["new", "list"]) || h == ["start", "a", "list"] || h == ["make", "a", "list"] {
                var q: [Range<Int>] = [], i = next
                while i < w.count, let e = (i..<w.count).first(where: { w[$0].last.map { ".?!".contains($0) } ?? false }), w[e].last == ".", e - i < 4, !b[i...e].contains(where: { sentenceVerbs.contains($0) || subjects.contains($0) }) { q.append(i..<(e + 1)); i = e + 1 }
                if q.count > 2 { return Found(head: from..<from, items: q, rest: i, numbered: false) }
            }
            let wide = h.contains(where: clauses.contains) || h.starts(with: ["here's", "how"])
            // "Can you add these to the backlog: dark mode, export to PDF, and offline support?"
            let adding = h.count > 2 && ["can", "could", "will", "would"].contains(h[0]) && (h.contains("these") || w[stop].last == ":" && h.contains("following"))
            guard w[end].last != "?" || end == next || adding && w[stop].last == ":", let items = items(w, b, next, end, clauses: wide || h.contains("these")) else { continue }
            // How many were promised?
            var n: Int?, many = false
            func thing(_ p: Int) -> Bool { announcing.contains(h[p]) && h.count - p < 5 }
            for k in h.indices {
                guard let c = counts[h[k]] ?? (vague.contains(h[k]) ? 0 : nil), let p = (k + 1..<min(h.count, k + 4)).first(where: { h[$0].hasSuffix("s") && h[$0].count > 3 && !["this", "is"].contains(h[$0]) }), !["minutes", "hours", "days", "weeks", "months", "years", "times", "dollars", "euros", "percent"].contains(h[p]) else { continue }
                if c > 0 { n = c } else if thing(p) { many = true }
            }
            let list = h.contains("list") && (h.contains("of") || h.contains("for") || ["here's", "this", "here"].contains(h[0])) && !h.contains { ["on", "off", "from", "not", "isn't"].contains($0) }
            let here = ["here's", "here"].contains(h[0]) && (h.contains("what") || h.contains("are") || h.contains("is") && h.contains("list")) && h.count > 3
            // "Next steps: Sara drafts the email, Raj reviews it, and I send it."
            let headed = w[stop].last == ":" && wide && h.count < 5
            let these = adding && (asks || w[stop].last == ":")
            let verbs = h.contains(where: having.contains) && !h.contains { $0.hasSuffix("ed") && $0 != "need" || ["was", "were", "had", "went", "saw", "love", "loves", "if", "when", "not", "don't"].contains($0) }
            guard items.count > 2, n == items.count && verbs || n == nil && many && verbs || n == nil && (list || here || these || headed) else { continue }
            if asks, !(these || many || n != nil) { continue }
            // "I have three kids. Anna, Ben and Cleo."
            if items.dropFirst().allSatisfy({ $0.count < 3 && w[$0.lowerBound].first?.isUppercase == true }) { continue }
            return Found(head: from..<next, items: items, rest: end + 1, numbered: h.contains("steps"))
        }
        return nil
    }
    /// Not a heading for a list: "Note: …", "Address: …", "The verdict: …".
    private static let telling: Set<String> = Set("note notes fact question reminder remember warning tip tips news answer problem reason result results update updates word words point rule rules verdict summary status truth ps p.s re subject address location venue place from date time when where hours phone email name contact advice motto step mood weather lesson lessons quote moral conclusion caveat spoiler score dimensions size sizes colour colours color colors present absent winner winners example hint fyi correction edit title headline caption slogan".split(separator: " ").map(String.init))
    /// "Morning meds: metformin, lisinopril, aspirin and vitamin D.", "Hardware store: screws, wall plugs, and a tape measure.", "Handover: bed four needs fluids, bed seven is nil by mouth, …"
    private static func short(_ w: [String], _ b: [String]) -> Found? {
        var from = 0
        while from < w.count {
            let stop = (from..<w.count).first { w[$0].last.map { ".?!:".contains($0) } ?? false } ?? w.count - 1
            defer { from = stop + 1 }
            guard w[stop].last == ":", stop + 4 < w.count, stop - from < 9 else { continue }
            let h = Array(b[from...stop].drop { ["okay", "ok", "so", "and", "also", "hey", "well", "alright", "right", "now"].contains($0) })
            guard let f = h.first, let l = h.last, h.count < 8, !["the", "a", "an", "his", "her", "their", "my", "your", "its", "this", "that", "these", "those", "as", "like", "one", "two", "three", "remember"].contains(f), !h.contains(where: telling.contains) else { continue }
            // "For the exam, revise:"
            let task = ["revise", "buy", "bring", "pack", "get", "read", "check", "order", "study"].contains(l) && h.count > 1
            if let c = (from..<stop).first(where: { w[$0].last == "," && !["okay", "ok", "so", "alright", "right", "well", "hey", "also", "now"].contains(b[$0]) }) { guard task, c == stop - 1, ["for", "before", "after"].contains(f) else { continue } }
            guard !h.contains(where: { sentenceVerbs.contains($0) || Tidy.helpers.contains($0) || subjects.contains($0) || $0.contains("'") && !$0.hasSuffix("'s") || ["said", "says", "say", "went", "had", "has", "have", "not", "no"].contains($0) }) else { continue }
            let end = (stop + 1..<w.count).first { w[$0].last.map { ".?!:".contains($0) } ?? false } ?? w.count - 1
            let asked = w[end].last == "?"
            guard w[end].last != ":", w[end].last != "!", asked == h.contains("questions"), !(end + 1 < w.count && w[end].last?.isLetter == true) else { continue }
            // "bed four needs fluids, bed seven is nil by mouth, bed nine goes home today"
            if !asked, h.count < 3 {
                var alike: [Range<Int>] = [], a = stop + 1
                for k in a...end where k == end || w[k].last == "," { alike.append((b[a] == "and" && a < k ? a + 1 : a)..<(k + 1)); a = k + 1 }
                let one = b[alike[0].lowerBound]
                if alike.count > 2, !Polish.isFunctionWord(one), !subjects.contains(one), !Polish.isNumber(one), alike.allSatisfy({ $0.count > 2 && $0.count < 10 && b[$0.lowerBound] == one }) { return Found(head: from..<(stop + 1), items: alike, rest: end + 1, numbered: false) }
            }
            guard let q = parts(w, b, stop + 1, end, questions: asked), let items = asked ? q.items : withoutCues(q.items, b), items.count > 2, items.allSatisfy({ $0.count < 9 }) else { continue }
            if asked { guard q.told else { continue }; return Found(head: from..<(stop + 1), items: items, rest: end + 1, numbered: false, asks: true) }
            if Set(items.map { b[$0].joined(separator: " ") }).count < items.count { continue }
            if q.told {
                // All of them something to do, or all said of the same kind of thing.
                let work = items.allSatisfy { doing.contains(b[$0.lowerBound]) } && items.filter { $0.count > 1 }.count > 1
                guard work || items.allSatisfy({ $0.count > 2 && b[$0.lowerBound] == b[items[0].lowerBound] && !subjects.contains(b[$0.lowerBound]) }) && h.count < 3 else { continue }
            } else {
                // Names, numbers and "red, white and blue" stay in their sentence.
                if items.dropFirst().filter({ w[$0.lowerBound].first?.isUppercase == true }).count * 2 >= items.count { continue }
                if items.contains(where: { $0.count == 1 && (Polish.isNumber(b[$0.lowerBound]) || Kinds.colours.contains(b[$0.lowerBound]) || feels.contains(b[$0.lowerBound])) }) { continue }
                let single = items.filter { $0.count == 1 }
                if single.count * 2 >= items.count, single.filter({ Kinds.of(["it", "is", w[$0.lowerBound].trimmingCharacters(in: .punctuationCharacters)])[2] == .adjective || b[$0.lowerBound].hasSuffix("ly") }).count * 2 >= single.count { continue }
                guard items.allSatisfy({ r in r.count < 7 && !b[r].contains { subjects.contains($0) || ["because", "but", "if", "who", "which", "that", "except"].contains($0) } }) else { continue }
            }
            return Found(head: from..<(stop + 1), items: items, rest: end + 1, numbered: false)
        }
        return nil
    }
    private static let feels: Set<String> = Set("love money time luck patience hope faith trust peace happiness fun joy fear anger speed quality price honesty courage power fame".split(separator: " ").map(String.init))
    /// The things between two words, cut at the commas and at the last "and"; nil when it is an ordinary sentence.
    private static func items(_ w: [String], _ b: [String], _ from: Int, _ stop: Int, clauses: Bool) -> [Range<Int>]? {
        var out: [Range<Int>] = [], a = from
        for k in from...stop where k == stop || w[k].last == "," { out.append(a..<(k + 1)); a = k + 1 }
        guard out.count > 1 else { return nil }
        var led = false
        out = out.compactMap { r in
            var r = r
            while r.count > 1, ["and", "then", "also", "plus"].contains(b[r.lowerBound]) { led = true; r = r.dropFirst() }
            return r
        }
        if b[from...stop].contains("or") && !clauses { return nil }
        if !led, let l = out.last, let m = l.dropFirst().dropLast().last(where: { b[$0] == "and" }), !pairs.contains(b[m - 1] + " " + b[m + 1]) { out[out.count - 1] = l.lowerBound..<m; out.append((m + 1)..<l.upperBound) }
        guard out.allSatisfy({ r in
            let f = b[r.lowerBound]
            if r.count > 12 || ["because", "but", "so", "which", "who", "if", "when", "or", "while", "yes", "no", "yeah", "maybe", "thanks", "sorry", "actually", "well"].contains(f) { return false }
            return clauses || r.count < 9 && !notAnItem.contains(f) && !b[r].contains { sentenceVerbs.contains($0) || ["will", "can", "could", "would", "should", "has", "have", "had", "i", "we", "they", "he", "she"].contains($0) }
        }) else { return nil }
        // Clauses have to be built alike: all of them with a verb, or none.
        if clauses {
            // "Tom, Sarah, and the plumber were there too.", "Keep it warm, dry, and clean."
            let verbs = out.filter { r in subjects.contains(b[r.lowerBound]) || b[r].contains { sentenceVerbs.contains($0) || Tidy.helpers.contains($0) || $0.hasSuffix("n't") } }
            if !verbs.isEmpty, out.contains(where: { r in r.count < 3 && !verbs.contains(r) && !doing.contains(b[r.lowerBound]) }) { return nil }
            if doing.contains(b[out[0].lowerBound]), out.dropFirst().allSatisfy({ $0.count < 3 && !doing.contains(b[$0.lowerBound]) }) { return nil }
            let told = out.filter { doing.contains(b[$0.lowerBound]) }.count, said = out.filter { r in b[r].contains { sentenceVerbs.contains($0) || $0.hasSuffix("s") } }.count
            if out.contains(where: { subjects.contains(b[$0.lowerBound]) }), told < out.count, said < out.count { return nil }
        }
        return out
    }
    /// What a heading is about: "next steps", "gift ideas for Ava", "today's blockers", "camping checklist".
    private static let heads: Set<String> = announcing.union(titles).union(nouns).union(Set("blockers asks risks feedback decisions takeaways directions instructions highlights essentials must-haves need-to-haves findings learnings plans objections complaints symptoms gifts".split(separator: " ").map(String.init)))
    /// These say enough on their own in front of single things.
    private static let plain: Set<String> = ["agenda", "ingredients", "supplies", "reminders", "directions", "instructions", "todo", "to-do", "todos", "checklist", "errands", "chores", "attendees", "blockers", "takeaways"]
    /// "Action items, Priya updates the roadmap, Tom emails the client, and I'll fix the bug.", "To pack, passport, charger, and a jumper.",
    /// "There are a few risks to flag, the vendor might be late, …", "Here's what we need for the barbecue, burgers, buns, and ice."
    private static func headed(_ w: [String], _ b: [String]) -> Found? {
        var from = 0
        while from < w.count {
            let stop = (from..<w.count).first { stops(w[$0]) } ?? w.count - 1
            defer { from = stop + 1 }
            guard w[stop].last != "?", let c = (from..<min(stop, from + 14)).first(where: { w[$0].last == "," && !["okay", "ok", "so", "alright", "right", "well", "hey", "also", "and", "now"].contains(b[$0]) }), stop > c + 2 else { continue }
            let start = (from..<c).first { w[$0].last == "," }.map { $0 + 1 } ?? from
            let h = Array(b[start...c].drop { ["okay", "ok", "so", "and", "also", "hey", "well", "alright", "right", "now", "um", "uh"].contains($0) })
            guard !h.isEmpty else { continue }
            var n: Int?, vagueness = false
            for k in h.indices.dropLast() where counts[h[k]] != nil || vague.contains(h[k]) {
                guard let p = (k + 1..<min(h.count, k + 4)).first(where: { heads.contains(h[$0]) || h[k] != "a" && h[..<k].contains("these") && h[$0].hasSuffix("s") && h[$0].count > 3 }), h.count - p < 6 else { continue }
                if let c = counts[h[k]] { n = c } else { vagueness = true }
                _ = p
            }
            // A heading has no verb of its own: "things to ask the doctor", "feedback from the call".
            let cut = h.indices.first { $0 > 0 && ["for", "from", "to", "of", "on", "in", "at", "about", "before", "after", "today", "tomorrow", "tonight", "this", "i", "we", "you"].contains(h[$0]) } ?? h.count
            let verb = h.enumerated().contains { k, x in sentenceVerbs.contains(x) || Tidy.helpers.contains(x) && x != "do" || x.hasSuffix("n't") || subjects.contains(x) && k < cut || ["that", "which", "who", "aside", "like", "not", "no", "such", "including", "mailing"].contains(x) }
            let title = !verb && h.count < 10 && heads.contains(h[cut - 1]) && !["the", "a", "an", "these", "those", "some", "any", "no", "all", "other", "and"].contains(h[0]) && !(cut < h.count && ["of", "in", "at"].contains(h[cut]))
            let task = h.count == 2 && h[0] == "to" && (doing.contains(h[1]) || ["do", "bring", "get"].contains(h[1]))
            let promise = h.contains(where: having.contains) && !h.contains { ["such", "including", "like"].contains($0) || $0.hasSuffix("ed") && $0 != "need" || ["was", "were", "had", "went", "saw", "love", "loves", "if", "when", "not", "don't", "he", "she", "they"].contains($0) }
            let here = ["here's", "here"].contains(h[0]) && h.count > 3 && (h.contains("what") || h.contains("are") || h.contains(where: heads.contains))
            let following = h.last == "following" || h.suffix(2).elementsEqual(["as", "follows"])
            let needs = h.count > 2 && ["need", "needs"].contains(h.last!) && ["i", "we", "you", "it", "recipe", "cake"].contains(h[h.count - 2])
            guard title || task || here || following || needs || promise && (n != nil || vagueness) else { continue }
            var a = c + 1, lead = c
            // "Meeting notes, decisions, we're keeping the vendor, …"
            if title, h.count > 1, titles.union(heads).contains(b[a]), w[a].last == ",", stop > a + 4, subjects.contains(b[a + 1]) || b[a + 1].contains("'") { lead = a; a += 1 }
            guard let q = parts(w, b, a, stop, questions: h.contains("questions")), let items = q.told && h.contains("questions") ? q.items : withoutCues(q.items, b) else { continue }
            guard n == nil ? items.count > 2 : items.count == n && (n! > 2 || title) else { continue }
            // "Tasks, bugs, and chores": without a word about what it is, only what is told or to be done makes a list.
            if title, h.count == 1, !q.told, !plain.contains(h[0]) { continue }
            // "Items on the left, items on the right, …" goes on in the same way.
            if title, items.contains(where: { b[$0].contains(h[cut - 1]) }) { continue }
            if !title, !task, items.dropFirst().allSatisfy({ $0.count < 3 && w[$0.lowerBound].first?.isUppercase == true }) { continue }
            return Found(head: from..<(lead + 1), items: items, rest: stop + 1, numbered: ["steps", "directions", "instructions"].contains(h[cut - 1]) && title && h[0] != "next" && items.allSatisfy { doing.contains(b[$0.lowerBound]) } || following && items.dropFirst().allSatisfy { b[$0.lowerBound - 1] == "then" })
        }
        return nil
    }
    /// The pieces between the commas: all of them things, or all of them something told. nil when they are parts of one sentence.
    private static func parts(_ w: [String], _ b: [String], _ from: Int, _ stop: Int, questions: Bool) -> (items: [Range<Int>], told: Bool)? {
        var out: [Range<Int>] = [], a = from, led = false
        for k in from...stop where k == stop || w[k].last == "," { out.append(a..<(k + 1)); a = k + 1 }
        out = out.map { r in
            var r = r
            while r.count > 1, ["and", "then", "also", "plus"].contains(b[r.lowerBound]) { led = true; r = r.dropFirst() }
            return r
        }
        func says(_ r: Range<Int>) -> Bool {
            let f = b[r.lowerBound], x = Array(b[r])
            if r.count < 2 || ["how", "what", "whether", "when", "who", "where", "why"].contains(f) && !questions { return false }
            if subjects.contains(f) || doing.contains(f) || ["they're", "they've", "they'll", "we've", "i've", "you're", "that's"].contains(f) || questions && ["how", "what", "whether", "when", "who", "where", "why", "is", "are", "can", "do", "does", "should", "will"].contains(f) { return true }
            if x.contains(where: { sentenceVerbs.contains($0) || Tidy.helpers.contains($0) || $0.hasSuffix("n't") }) { return true }
            return Kinds.of(w[r].map { $0.trimmingCharacters(in: .punctuationCharacters) }).dropFirst().contains(.verb) && r.count > 2
        }
        if !led, let l = out.last, let m = l.dropFirst().dropLast().last(where: { b[$0] == "and" }), !pairs.contains(b[m - 1] + " " + b[m + 1]) {
            let x = l.lowerBound..<m, y = (m + 1)..<l.upperBound
            // "the budget is tight and we're short": two; "check the docs and the wiki" is one thing to do.
            if out.dropLast().contains(where: says) == says(y) || ["whether", "how", "what"].contains(b[y.lowerBound]) { out[out.count - 1] = x; out.append(y) }
        }
        guard out.count > 1, !b[from...stop].contains("or") || questions else { return nil }
        for r in out {
            let f = b[r.lowerBound]
            if cues.contains(b[r].joined(separator: " ")) { continue }
            if r.count > 16 || ["because", "but", "so", "which", "if", "or", "while", "yes", "yeah", "maybe", "thanks", "sorry", "actually", "well", "please", "etc", "though", "although", "was", "were", "has", "have", "had", "then", "that"].contains(f) || !questions && ["is", "are", "will", "can", "could", "should", "would", "when", "who"].contains(f) { return nil }
        }
        let real = out.filter { !cues.contains(b[$0].joined(separator: " ")) }, told = real.filter(says)
        if told.count == real.count { return (out, true) }
        guard told.allSatisfy({ !subjects.contains(b[$0.lowerBound]) && $0.count < 9 && !b[$0].contains(where: { sentenceVerbs.contains($0) || Tidy.helpers.contains($0) }) }) else { return nil }
        guard real.allSatisfy({ r in r.count < 10 && (["whether", "how", "what"].contains(b[r.lowerBound]) || !notAnItem.contains(b[r.lowerBound]) && !b[r].contains { ["i", "we", "they", "he", "she"].contains($0) }) }) else { return nil }
        return (out, false)
    }
    /// "to do list call mum pay the electricity bill and pick up the dry cleaning": every piece begins with something to do.
    private static func chores(_ w: [String], _ b: [String]) -> Found? {
        guard let l = b.prefix(6).firstIndex(where: { ["list", "todos", "to-dos"].contains($0) }), l > 0, l + 6 < b.count, b[l] != "list" || ["do", "to-do", "todo", "task", "chores", "chore"].contains(b[l - 1]), doing.contains(b[l + 1]), !shut(w[l]) else { return nil }
        let stop = (l + 1..<w.count).first { stops(w[$0]) } ?? w.count - 1
        guard !w[l..<stop].contains(where: shut) else { return nil }
        var items: [Range<Int>] = [], a = l + 1
        for k in (l + 2)..<max(l + 2, stop) where doing.contains(b[k]) && k - a > 1 && (!Polish.isFunctionWord(b[k - 1]) || b[k - 1] == "and") && Kinds.isDoing(b[k]) {
            items.append(a..<(b[k - 1] == "and" ? k - 1 : k)); a = k
        }
        items.append(a..<(stop + 1))
        return items.count > 2 && items.allSatisfy { $0.count > 1 && $0.count < 9 } ? Found(head: 0..<(l + 1), items: items, rest: stop + 1, numbered: false) : nil
    }
    /// "Here's the plan. First we fix the login bug, then we ship the update, and finally we tell the users."
    private static func course(_ w: [String], _ b: [String]) -> Found? {
        guard let f = b.indices.first(where: { b[$0] == "first" && $0 > 1 && ".:".contains(w[$0 - 1].last ?? " ") }), f + 3 < b.count else { return nil }
        let from = (0..<(f - 1)).last { ".?!".contains(w[$0].last ?? " ") }.map { $0 + 1 } ?? 0
        guard f - from < 10, b[from..<f].contains(where: { ["plan", "process", "steps", "recipe", "routine", "order", "how", "workflow", "schedule", "roadmap", "strategy"].contains($0) }), !b[from..<f].contains(where: { ["was", "were", "went"].contains($0) }) else { return nil }
        let stop = (f..<w.count).first { ".?!".contains(w[$0].last ?? " ") } ?? w.count - 1
        guard w[stop].last != "?" else { return nil }
        var items: [Range<Int>] = [], a = f + 1, i = f + 1
        while i <= stop {
            var n = i
            if b[n] == "and" { n += 1 }
            if i > a, w[i - 1].last == "," || n > i, n < stop {
                let next = ["then", "next", "finally", "lastly"].contains(b[n]) ? n + 1 : b[n] == "after" && b[n + 1] == "that" ? n + 2 : 0
                if next > 0, next <= stop { items.append(a..<i); a = next; i = next; continue }
            }
            i += 1
        }
        items.append(a..<(stop + 1))
        guard items.count > 2, items.allSatisfy({ r in r.count > 1 && r.count < 20 && (doing.contains(b[r.lowerBound]) || subjects.contains(b[r.lowerBound]) && !(b[r.lowerBound + 1].hasSuffix("ed") || ["was", "were", "had", "went"].contains(b[r.lowerBound + 1]))) }) else { return nil }
        return Found(head: from..<f, items: items, rest: stop + 1, numbered: true)
    }

    /// "shopping list eggs oat milk coffee beans and dark chocolate": said without a pause. Every word has to be something from a shop.
    private static func aisle(_ w: [String], _ b: [String]) -> Found? {
        guard let l = b.prefix(6).firstIndex(of: "list"), l > 0, ["shopping", "grocery"].contains(b[l - 1]), l + 3 < b.count, b[..<(l - 1)].allSatisfy({ ["new", "my", "the", "a", "make", "okay", "ok", "so", "here's", "add", "to"].contains($0) }) else { return nil }
        let stop = (l + 1..<w.count).first { ".?!".contains(w[$0].last ?? " ") } ?? w.count - 1
        var items: [Range<Int>] = [], i = l + 1
        while i <= stop {
            if b[i] == "and" { i += 1; continue }
            var e = i
            // "a bag of onions", "two avocados"
            if ["a", "an", "some"].contains(b[e]) || Polish.isNumber(b[e]) { e += 1 }
            if e + 2 < b.count, b[e + 1] == "of" { e += 2 }
            while e < stop, sorts.contains(b[e]), !shut(w[e]), !food.contains(b[e]) || foodPairs.contains(b[e] + " " + b[e + 1]) { e += 1 }
            guard e < b.count, food.contains(b[e]) else { return nil }
            items.append(i..<(e + 1)); i = e + 1
        }
        return items.count > 2 ? Found(head: 0..<(l + 1), items: items, rest: stop + 1, numbered: false) : nil
    }
    private static let foodPairs: Set<String> = ["milk chocolate", "coffee beans", "cream cheese", "orange juice", "apple juice", "tomato sauce", "tomato juice", "paper towels", "paper napkins", "soap refill", "cream crackers"]
    private static let sorts: Set<String> = Set("oat almond coconut soy whole skim coffee green black red white yellow dark milk brown sweet olive sesame sunflower peanut baby cherry spring bell bin laundry cling fresh frozen greek cream cottage orange apple tomato soap dish toilet paper kitchen hand hot sour sparkling ground minced smoked canned dried organic free-range cat dog".split(separator: " ").map(String.init))
    static let food: Set<String> = Set("bags foil milk eggs bread butter cheese yogurt yoghurt cream beans chocolate tea coffee rice pasta noodles flour sugar salt pepper oil vinegar honey jam apples bananas oranges lemons lemon limes lime grapes berries strawberries blueberries avocado avocados mango mangoes tomatoes potatoes onions onion garlic ginger carrots cucumber cucumbers lettuce spinach broccoli cauliflower peppers mushrooms zucchini corn peas lentils chickpeas tofu tempeh chicken beef pork bacon ham sausages fish salmon tuna shrimp prawns feta mozzarella parmesan cheddar hummus olives nuts almonds cashews peanuts walnuts cereal oats granola crackers cookies chips juice water soda beer wine basil parsley cilantro coriander mint oregano cinnamon ketchup mustard mayo mayonnaise soap shampoo toothpaste detergent sponges napkins paper towels tissues batteries candles food litter wraps tortillas bagels buns turkey lamb kale celery beets pears peaches plums cherries watermelon pineapple dates raisins sauce stock broth yeast".split(separator: " ").map(String.init))
}
