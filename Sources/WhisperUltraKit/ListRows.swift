import Foundation

/// Lists whose lines carry a name or a count of their own: "Option A we rent a van. Option B …", "The plan for the week is Monday swimming, Tuesday dentist, …",
/// "There are three problems. One is speed, it's just slow. Two is …", "first we heat the oven second we mix the dough third …", "Agenda next point budget next point …".
extension Lists {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let counts = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
    private static let places = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"]
    private static let days = set("monday tuesday wednesday thursday friday saturday sunday")
    private static let owners = set("the a an my our your his her their this that these those")
    private static let being = set("is was are were has had isn't wasn't costs works looks goes went sounds means takes of or and to")
    private static let worries = set("worries worry complaints fears concerns reasons problems issues questions things points ideas options goals changes conditions requests rules steps priorities bugs notes demands risks wishes suggestions topics")
    private static let plans = set("todo to-do do plan steps order agenda things following follows these this instructions tasks jobs chores recipe list priorities reasons points how")
    private static func shuts(_ s: String) -> Bool { s.last.map { ",.:;?!".contains($0) } ?? false }
    private static func first(_ w: [String], _ i: Int) -> Int { i < 1 ? 0 : (0..<i).last { stops(w[$0]) }.map { $0 + 1 } ?? 0 }
    private static func last(_ w: [String], _ i: Int) -> Int { (i..<w.count).first { stops(w[$0]) } ?? w.count - 1 }

    static func rows(_ words: [Word], _ w: [String], _ b: [String]) -> String? {
        if let f = eachIs(w, b) ?? inOrder(w, b) ?? thens(w, b) ?? these(w, b) ?? pairsOf(w, b) ?? actions(w, b) ?? toDo(w, b) ?? whoDoes(w, b) { return written(words, w, b, f) }
        return options(w, b) ?? scenes(w, b) ?? week(w, b)
    }

    /// Where the list is over although no stop was heard: "…, and then text me when it's done", "…, thanks a lot".
    static func farewell(_ w: [String], _ b: [String], _ r: Range<Int>) -> Int? {
        r.dropFirst().first { k in
            guard k + 1 < b.count else { return false }
            let x = Array(b[k..<min(b.count, k + 5)])
            // "Second, the tap drips. Please call me back when you can."
            if stops(w[k - 1]) { return [["we", "look", "forward"], ["i", "look", "forward"], ["looking", "forward"], ["thank", "you"], ["thanks"], ["let", "me", "know"], ["kind", "regards"], ["best", "regards"], ["please", "let", "me"], ["please", "call", "me"], ["please", "get", "back"], ["please", "tell", "me"], ["please", "write", "back"]].contains { x.starts(with: $0) } }
            guard w[k - 1].last == "," else { return false }
            if x[0] == "thanks" || x[0] == "thank" || x[0] == "cheers" { return true }
            guard x[0] == "and", x.count > 3 else { return false }
            return x[1] == "then" && ["text", "tell", "let", "call", "ring", "message", "ping", "email"].contains(x[2]) && ["me", "us", "him", "her", "them"].contains(x[3]) || x[1] == "when" && ["that's", "it's", "you're", "that", "they're"].contains(x[2]) && x.contains(where: { ["done", "finished", "ready"].contains($0) })
        }
    }

    /// "I have two worries. The first is money, we have until May. The second is time."
    private static func eachIs(_ w: [String], _ b: [String]) -> Found? {
        var from = 0
        while from < w.count {
            let stop = last(w, from)
            defer { from = stop + 1 }
            guard stop - from < 16, stop + 6 < w.count, ".:".contains(w[stop].last ?? " "), b[from...stop].contains(where: worries.contains) else { continue }
            let said = b[from...stop].compactMap { counts.firstIndex(of: $0) }.last.map { $0 + 1 }
            guard said != nil || b[from...stop].contains(where: { ["few", "some", "several", "couple", "these"].contains($0) }) else { continue }
            var items: [Range<Int>] = [], i = stop + 1
            while i < w.count, items.count < places.count {
                let e = last(w, i), n = items.count
                var k = i
                if b[k] == "and", k < e { k += 1 }
                if b[k] == "the", k < e { k += 1 }
                guard k + 2 <= e, b[k] == places[n] || n < counts.count && b[k] == counts[n], w[e].last != "?", e - i < 40 else { break }
                k += 1
                if ["one", "thing", "reason", "problem", "worry", "issue", "point", "goal", "question", "is"].contains(b[k]), b[k] != "is", k < e { k += 1 }
                guard b[k] == "is", k < e, !shuts(w[k]), !["not", "that's"].contains(b[k + 1]) else { break }
                k += 1
                if b[k] == "that", k < e, subjects.contains(b[k + 1]) || owners.contains(b[k + 1]) { k += 1 }
                items.append(k..<(e + 1)); i = e + 1
            }
            guard items.count > 1, said == nil ? items.count > 2 : said == items.count else { continue }
            return Found(head: from..<(stop + 1), items: items, rest: i, numbered: true)
        }
        return nil
    }

    /// "first we heat the oven second we mix the dough third we bake it", "please check these things, first the tests, second the version number, third …"
    private static func inOrder(_ w: [String], _ b: [String]) -> Found? {
        guard let one = b.indices.first(where: { b[$0] == "first" || b[$0] == "firstly" }), one < 26, one + 5 < b.count, !["the", "my", "his", "her", "at", "our", "their", "your", "came", "in"].contains(one > 0 ? b[one - 1] : "") else { return nil }
        let from = first(w, one), lastly = b[one] == "firstly", stop = last(w, one)
        var at = [(one, one + 1)], ends: [Int] = []
        while at.count < places.count {
            let name = places[at.count] + (lastly ? "ly" : "")
            let next = at.count + 1 < places.count ? places[at.count + 1] + (lastly ? "ly" : "") : ""
            guard let k = (at[at.count - 1].1 + 1..<max(at[at.count - 1].1 + 1, stop)).first(where: { b[$0] == name && !(owners.contains(b[$0 - 1]) || ["a", "per", "one", "every"].contains(b[$0 - 1])) }) else { break }
            // "third delete my account, just kidding, third send the contract": the last one counts.
            let to = (k + 1..<max(k + 1, stop)).first { b[$0] == next } ?? stop
            let again = (k + 1..<max(k + 1, to)).last { b[$0] == name && shuts(w[$0 - 1]) } ?? k
            ends.append(k); at.append((k, again + 1))
        }
        guard at.count > 2 else { return nil }
        let after = at.map { b[$0.1] }, head = b[from..<one]
        let paused = at.dropFirst().allSatisfy { shuts(w[$0.0 - 1]) }
        let same = Set(after).count == 1 && ["i", "we", "you"].contains(after[0])
        let named = !head.isEmpty && head.suffix(6).contains(where: { plans.contains($0) || worries.contains($0) })
        let done = after.allSatisfy(doing.contains) && !at.contains(where: { being.contains($0.1 + 1 < b.count ? b[$0.1 + 1] : "") && b[$0.1] != "make" }) && (head.isEmpty || named || head.allSatisfy { ["okay", "ok", "so", "right"].contains($0) })
        guard lastly || same || done || named && (paused || after.allSatisfy(owners.contains)), !after.contains(where: { being.contains($0) || ["place", "class", "time", "half", "quarter", "floor", "name", "thing"].contains($0) }) else { return nil }
        var end = stop + 1
        if let f = farewell(w, b, at[at.count - 1].1..<end) { end = f }
        let items = at.indices.map { at[$0].1..<($0 < ends.count ? ends[$0] : end) }
        guard items.allSatisfy({ (1...25).contains($0.count) }) else { return nil }
        // "First I missed the bus, second I lost my keys, third …" tells what happened.
        let told = items.filter { r in r.count > 1 && ["i", "we", "you"].contains(b[r.lowerBound]) && (b[r.lowerBound + 1].hasSuffix("ed") && b[r.lowerBound + 1] != "need" || Tidy.pasts.contains(b[r.lowerBound + 1]) || ["was", "were", "had", "did"].contains(b[r.lowerBound + 1])) }.count
        guard told * 2 <= items.count || named else { return nil }
        return Found(head: !named && done && head.isEmpty ? one..<one : from..<one, items: items, rest: end, numbered: true)
    }

    /// "Can you add these to the tracker, login button does nothing on iPad, prices show in the wrong currency, and the confirmation email arrives twice"
    private static func these(_ w: [String], _ b: [String]) -> Found? {
        guard let t = b.firstIndex(of: "these"), t > 0, t + 6 < b.count, ["add", "put", "fix", "log", "note", "include", "file"].contains(b[t - 1]) || b[t - 1] == "down" else { return nil }
        let from = first(w, t), stop = last(w, t)
        guard w[stop].last != "?" || !b[from...stop].contains("which"), let c = (t..<min(stop, t + 6)).first(where: { shuts(w[$0]) }), w[c].last == ",", c == t || ["to", "in", "on", "under", "for", "bugs", "things", "tasks", "items", "issues"].contains(b[t + 1]) else { return nil }
        var items: [Range<Int>] = [], a = c + 1
        for k in (c + 1)...stop where k == stop || w[k].last == "," { items.append((b[a] == "and" && a < k ? a + 1 : a)..<(k + 1)); a = k + 1 }
        guard items.count > 2, let l = items.last, l.lowerBound > 0, b[l.lowerBound - 1] == "and", items.allSatisfy({ r in (1...15).contains(r.count) && !["i", "if", "when", "because", "but", "so", "please", "thanks", "which", "or", "and", "then", "no", "sorry", "actually"].contains(b[r.lowerBound]) }) else { return nil }
        return Found(head: from..<(c + 1), items: items, rest: stop + 1, numbered: false)
    }
    /// "Wedding jobs. Flowers, Renske. Music, me. Cake, Darnell."
    private static func pairsOf(_ w: [String], _ b: [String]) -> Found? {
        let stop = last(w, 0)
        guard stop > 0, stop < 5, stop + 6 < w.count, ".:".contains(w[stop].last ?? " "), b[0...stop].contains(where: { ["jobs", "tasks", "roles", "chores", "duties", "rota", "assignments", "responsibilities"].contains($0) }), !b[0...stop].contains(where: { sentenceVerbs.contains($0) || subjects.contains($0) }) else { return nil }
        var items: [Range<Int>] = [], i = stop + 1
        while i < w.count {
            let e = last(w, i)
            guard let c = (i..<min(e, i + 3)).first(where: { shuts(w[$0]) }), w[c].last == ",", e - c < 9, w[e].last != "?", !["and", "thanks", "okay", "so", "also", "but", "well"].contains(b[i]) else { break }
            items.append(i..<(e + 1)); i = e + 1
        }
        return items.count > 2 ? Found(head: 0..<(stop + 1), items: items, rest: i, numbered: false) : nil
    }
    /// "Action points Priyanka to chase the quote, Joaquim to update the drawings, and I'll tell the client"
    private static func actions(_ w: [String], _ b: [String]) -> Found? {
        guard b.count > 9, b[0] == "action" && ["points", "items"].contains(b[1]) || b[0] == "next" && b[1] == "steps", !shuts(w[1]) else { return nil }
        let stop = last(w, 2)
        var items: [Range<Int>] = [], a = 2
        for k in 2...stop where k == stop || w[k].last == "," { items.append((b[a] == "and" && a < k ? a + 1 : a)..<(k + 1)); a = k + 1 }
        guard items.count > 2, items.allSatisfy({ (3...15).contains($0.count) }), items.filter({ b[$0.lowerBound + 1] == "to" && Polish.isNameLike(w[$0.lowerBound]) }).count * 2 > items.count else { return nil }
        return Found(head: 0..<2, items: items, rest: stop + 1, numbered: false)
    }

    /// "The agenda is as follows the broken lift then the service charge then parking then any other business"
    private static func thens(_ w: [String], _ b: [String]) -> Found? {
        guard let f = b.indices.dropLast(5).first(where: { $0 > 1 && b[$0] == "follows" && b[$0 - 1] == "as" }) else { return nil }
        let from = first(w, f - 1), start = f + 1, stop = last(w, start), at = (start + 1..<max(start + 1, stop)).filter { b[$0] == "then" }
        guard at.count > 1, f - from < 14 else { return nil }
        let items = [start..<at[0]] + at.indices.map { (at[$0] + 1)..<($0 + 1 < at.count ? at[$0 + 1] : stop + 1) }
        guard items.allSatisfy({ (1...10).contains($0.count) && !subjects.contains(b[$0.lowerBound]) }) else { return nil }
        return Found(head: from..<start, items: items, rest: stop + 1, numbered: false)
    }

    /// "To do today call the bank, water the plants, post the parcel", also in one breath
    private static func toDo(_ w: [String], _ b: [String]) -> Found? {
        var i = 0
        while i < 3, i < b.count, ["okay", "ok", "so", "my"].contains(b[i]) { i += 1 }
        let start = i > 0 && b[i - 1] == "my" ? i - 1 : i
        // "make me a checklist lock the back door turn off the heating …"
        if let c = b.prefix(8).firstIndex(of: "checklist"), c > i, c + 6 < b.count, ["make", "write", "create", "give", "here's"].contains(b[i]), !shuts(w[c]) { i = c + 1 } else {
            guard i + 5 < b.count, b[i] == "todo" || b[i] == "to-do" || b[i] == "to" && b[i + 1] == "do" else { return nil }
            i += b[i] == "to" ? 2 : 1
            if b[i] == "list" { i += 1 }
        }
        while i < b.count, ["today", "tomorrow", "tonight", "this", "next", "week", "weekend", "before", "lunch", "morning", "afternoon", "for"].contains(b[i]) || days.contains(b[i]) { i += 1 }
        guard i + 4 < b.count, doing.contains(b[i]) else { return nil }
        let stop = last(w, i)
        var at = [i]
        for k in (i + 2)..<max(i + 2, stop) where doing.contains(b[k]) && (w[k - 1].last == "," || b[k - 1] == "and" && k - at[at.count - 1] > 2 || k - at[at.count - 1] > 2 && (owners.contains(b[k + 1]) || ["off", "on", "out", "up", "down"].contains(b[k + 1]) && k + 2 < b.count && owners.contains(b[k + 2])) && !owners.contains(b[k - 1]) && !Polish.isFunctionWord(b[k - 1])) { at.append(k) }
        guard at.count > 2, stop > at[at.count - 1] else { return nil }
        // A comma that starts no new thing to do makes it a sentence.
        guard !(i..<stop).contains(where: { w[$0].last == "," && !at.contains($0 + 1) && !(b[$0 + 1] == "and" && at.contains($0 + 2)) }) else { return nil }
        return Found(head: start..<i, items: at.indices.map { at[$0]..<($0 + 1 < at.count ? at[$0 + 1] : stop + 1) }, rest: stop + 1, numbered: false)
    }

    /// "Chores for the weekend Ana does the windows Ben does the oven and Cal does the shed"
    private static func whoDoes(_ w: [String], _ b: [String]) -> Found? {
        guard b.count > 9, let c = b.prefix(4).firstIndex(where: { ["chores", "jobs", "rota", "tasks"].contains($0) }) else { return nil }
        let stop = last(w, c), at = (c + 1..<max(c + 1, stop)).filter { b[$0 + 1] == "does" && w[$0].first?.isUppercase == true && !Polish.isPlan(b[$0]) }
        guard at.count > 2, at[0] - c < 7, !b[c..<at[0]].contains(where: { sentenceVerbs.contains($0) }) else { return nil }
        let items = at.indices.map { at[$0]..<($0 + 1 < at.count ? at[$0 + 1] : stop + 1) }
        guard items.allSatisfy({ (3...12).contains($0.count) }) else { return nil }
        return Found(head: 0..<at[0], items: items, rest: stop + 1, numbered: false)
    }

    // MARK: Lines with a name

    private static func lines(_ w: [String], head: Range<Int>, _ rows: [(name: Range<Int>, text: Range<Int>)], rest: Int) -> String {
        func cut(_ r: Range<Int>, _ marks: String) -> String { var t = w[r].joined(separator: " "); while let l = t.last, marks.contains(l) { t.removeLast() }; return t }
        var out = head.lowerBound > 0 ? w[..<head.lowerBound].joined(separator: " ") + "\n\n" : ""
        if !head.isEmpty { out += Polish.capitalised(cut(head, ",.:; ")) + ":\n" }
        out += rows.map { n, t in
            var r = t; while r.count > 1, ["and", "then"].contains(Polish.bare(w[r.upperBound - 1])) { r = r.lowerBound..<(r.upperBound - 1) }
            return "- " + Polish.capitalised(cut(n, ",.: ")) + ": " + cut(r, ",.; ")
        }.joined(separator: "\n")
        return rest < w.count ? out + "\n\n" + Polish.capitalised(w[rest...].joined(separator: " ")) : out
    }
    /// "Option A we rent a van. Option B we hire movers."
    private static func options(_ w: [String], _ b: [String]) -> String? {
        let letters = ["a", "b", "c", "d", "e"]
        guard let one = b.indices.dropLast(6).first(where: { ["option", "plan", "variant"].contains(b[$0]) && b[$0 + 1] == "a" && w[$0 + 1].first == "A" && ($0 == 0 || stops(w[$0 - 1])) }) else { return nil }
        var rows: [(name: Range<Int>, text: Range<Int>)] = [], i = one
        while i + 2 < b.count, rows.count < letters.count, b[i] == b[one], b[i + 1] == letters[rows.count] {
            let e = last(w, i)
            guard e > i + 3, e - i < 30, w[e].last == "." || e == w.count - 1, !shuts(w[i + 1]), ["we", "i", "you", "they"].contains(b[i + 2]) || doing.contains(b[i + 2]) else { return nil }
            rows.append((i..<(i + 2), (i + 2)..<(e + 1))); i = e + 1
        }
        return rows.count > 1 ? lines(w, head: one..<one, rows, rest: i) : nil
    }
    /// "Script outline scene one me on the roof scene two the phone rings scene three nobody is there"
    private static func scenes(_ w: [String], _ b: [String]) -> String? {
        for name in ["scene", "shot", "act", "slide", "verse"] {
            func isIt(_ k: Int, _ n: Int) -> Bool { k + 2 < b.count && b[k] == name && n < counts.count && (b[k + 1] == counts[n] || b[k + 1] == "\(n + 1)") && !being.contains(b[k + 2]) && !Tidy.helpers.contains(b[k + 2]) }
            guard let one = b.indices.first(where: { isIt($0, 0) }), one < 9 || stops(w[one - 1]), one == 0 || !Polish.isFunctionWord(b[one - 1]) || shuts(w[one - 1]) else { continue }
            var at = [one]
            while let k = (at[at.count - 1] + 3..<max(at[at.count - 1] + 3, b.count)).first(where: { isIt($0, at.count) }) { at.append(k) }
            guard at.count > 2 else { continue }
            let from = first(w, one), head = from < one && !b[from..<one].contains(where: { sentenceVerbs.contains($0) || subjects.contains($0) }) ? from..<one : one..<one
            guard from == one || !head.isEmpty else { continue }
            let end = last(w, at[at.count - 1]) + 1
            let rows = at.indices.map { k in (name: at[k]..<(at[k] + 2), text: (at[k] + 2)..<(k + 1 < at.count ? at[k + 1] : end)) }
            guard rows.allSatisfy({ (2...30).contains($0.text.count) && !w[$0.text].dropLast().contains(where: stops) }) else { continue }
            // "Status. Scene one …": a sentence before it can be its heading.
            let before = head.isEmpty && one > 1 ? first(w, one - 1) : one
            return lines(w, head: head.isEmpty && one - before < 5 ? before..<one : head, rows, rest: end)
        }
        return nil
    }
    /// "The plan for the week is Monday swimming, Tuesday dentist, Wednesday nothing"
    private static func week(_ w: [String], _ b: [String]) -> String? {
        guard let one = b.indices.first(where: { days.contains(b[$0]) }), one > 1, one + 5 < b.count else { return nil }
        let from = first(w, one), stop = last(w, one)
        guard from < one, one - from < 12, b[from..<one].contains(where: { ["plan", "week", "schedule", "menu", "meals", "dinners", "rota", "timetable", "programme", "program", "training"].contains($0) }), shuts(w[one - 1]) || ["is", "are", "this"].contains(b[one - 1]) else { return nil }
        let at = (one..<stop).filter { days.contains(b[$0]) && ($0 == one || w[$0 - 1].last == "," || b[$0 - 1] == "and" && $0 > 1 && w[$0 - 2].last == ",") }
        guard at.count > 2, Set(at.map { b[$0] }).count == at.count, (one...stop).filter({ days.contains(b[$0]) }).count == at.count else { return nil }
        let rows = at.indices.map { k in (name: at[k]..<(at[k] + 1), text: (at[k] + 1)..<(k + 1 < at.count ? at[k + 1] : stop + 1)) }
        guard !at.contains(where: { shuts(w[$0]) }), rows.allSatisfy({ (1...15).contains($0.text.count) && !being.contains(b[$0.text.lowerBound]) && !["morning", "night", "evening", "afternoon", "the"].contains(b[$0.text.lowerBound]) || b[$0.text.lowerBound] == "the" && $0.text.count > 1 && !Polish.isNumber(b[$0.text.lowerBound + 1]) && !Repair.isOrdinal(b[($0.text.lowerBound + 1)...($0.text.lowerBound + 1)]) }) else { return nil }
        return lines(w, head: from..<one, rows, rest: stop + 1)
    }
}
