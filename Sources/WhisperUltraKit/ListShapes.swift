import Foundation

/// Lists with their marks said out loud ("new line dash …", "bullet one, …", "… next item …"), a status in a few words ("Done, … Blocked, …"),
/// and things that a sentence only names: "The order is four kilos of potatoes, …", "Write a page with these sections, …".
extension Lists {
    /// Looked for before everything else: these words can hardly mean anything but a list.
    static func shaped(_ words: [Word]) -> String? {
        guard words.count >= 5, !words.contains(where: { $0.text.contains("\n") }) else { return nil }
        let w = words.map(\.text), b = w.map(Polish.bare)
        if let f = dashes(w, b) ?? numberedBullets(w, b) { return written(words, w, b, f) }
        if let t = signed(words, w, b) ?? rows(words, w, b) { return t }
        if let f = nextItems(w, b) { return written(words, w, b, f) }
        return lettersInLines(words, w, b) ?? status(words, w, b)
    }
    /// Looked for last.
    static func mentioned(_ w: [String], _ b: [String]) -> Found? { told(w, b) ?? things(w, b) }

    private static func pause(_ s: String) -> Bool { s.last.map { ",.:;?!".contains($0) } ?? false }
    /// "New line dash call the bank new line dash cancel the gym"
    private static func dashes(_ w: [String], _ b: [String]) -> Found? {
        var at: [(from: Int, item: Int)] = [], i = 0
        while i < b.count {
            let n = b[i] == "newline" ? 1 : i + 1 < b.count && ["new", "next"].contains(b[i]) && b[i + 1] == "line" ? 2 : 0
            guard n > 0, i + n + 1 < b.count, ["dash", "bullet", "hyphen", "asterisk"].contains(b[i + n]) else { i += 1; continue }
            let to = b[i + n] == "bullet" && b[i + n + 1] == "point" ? i + n + 2 : i + n + 1
            at.append((i, to)); i = to
        }
        guard at.count > 1, let first = at.first else { return nil }
        var items = at.indices.map { at[$0].item..<($0 + 1 < at.count ? at[$0 + 1].from : b.count) }, rest = b.count
        // "…, new line dash oats. New line. See you at five.": a new line without a dash ends the list.
        let l = items[items.count - 1]
        if let k = l.dropFirst().first(where: { $0 + 2 < b.count && ["new", "next"].contains(b[$0]) && ["line", "paragraph"].contains(b[$0 + 1]) && pause(w[$0 - 1]) }) { items[items.count - 1] = l.lowerBound..<k; rest = k + 2 }
        guard items.allSatisfy({ !$0.isEmpty && $0.count < 40 }) else { return nil }
        let from = first.from > 1 ? (0..<(first.from - 1)).last { stops(w[$0]) }.map { $0 + 1 } ?? 0 : 0
        return Found(head: from..<first.from, items: items, rest: rest, numbered: false)
    }
    /// "Make a list, bullet one, new pricing page, bullet two, fix the login bug"
    private static func numberedBullets(_ w: [String], _ b: [String]) -> Found? {
        let count = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        var at: [(from: Int, item: Int)] = []
        for i in b.indices where b[i] == "bullet" && at.count < 9 {
            let n = i + 1 < b.count && b[i + 1] == "point" ? i + 2 : i + 1
            if n + 1 < b.count, b[n] == count[at.count] || b[n] == "\(at.count + 1)", i == 0 || pause(w[i - 1]) || !Polish.isFunctionWord(b[i - 1]) || b[i - 1] == "and" { at.append((i, n + 1)) }
        }
        guard at.count > 1, let first = at.first, let l = at.last else { return nil }
        let end = (l.item..<w.count).first { stops(w[$0]) }.map { $0 + 1 } ?? w.count
        let items = at.indices.map { at[$0].item..<($0 + 1 < at.count ? at[$0 + 1].from : end) }
        guard items.allSatisfy({ !$0.isEmpty && $0.count < 40 }) else { return nil }
        let from = first.from > 1 ? (0..<(first.from - 1)).last { stops(w[$0]) }.map { $0 + 1 } ?? 0 : 0
        return Found(head: from..<first.from, items: items, rest: end, numbered: false)
    }
    /// "Can you order five boxes of paper next item ten black pens next item two staplers"
    private static func nextItems(_ w: [String], _ b: [String]) -> Found? {
        for sign in [["next", "item"], ["new", "item"], ["next", "bullet"], ["next", "point"]] {
            let at = b.indices.dropLast(2).filter { b[$0] == sign[0] && b[$0 + 1] == sign[1] && !pause(w[$0]) && ($0 == 0 || !["the", "a", "my", "your", "our", "each", "every", "this", "that"].contains(b[$0 - 1])) && !["is", "was", "on", "in", "to", "of", "will", "for"].contains(b[$0 + 2]) }
            // "Guest list. Next item Juno. Next item the neighbours.", "Agenda next point budget next point hiring"
            if at.count > 1, let first = at.first, first == 0 || stops(w[first - 1]) || first < 4 && ["agenda", "list", "todo", "plan", "notes", "topics", "order"].contains(b[first - 1]) {
                let from = first < 2 ? 0 : (0..<(first - 1)).last { stops(w[$0]) }.map { $0 + 1 } ?? 0
                let end = (at.last!..<w.count).first { stops(w[$0]) }.map { $0 + 1 } ?? w.count
                let items = at.indices.map { (at[$0] + 2)..<($0 + 1 < at.count ? at[$0 + 1] : end) }
                if first - from < 10, items.allSatisfy({ (1...25).contains($0.count) && !$0.dropLast().contains { stops(w[$0]) } }) { return Found(head: from..<first, items: items, rest: end, numbered: false) }
            }
            guard at.count > 1, let first = at.first, first > 2 else { continue }
            let from = (0..<(first - 1)).last { stops(w[$0]) }.map { $0 + 1 } ?? 0
            // Where the first one begins: behind what is to be done with them, or behind a pause.
            guard let v = (from..<(first - 1)).last(where: { pause(w[$0]) || ["order", "buy", "get", "need", "bring", "pack", "add", "send", "grab", "want"].contains(b[$0]) }) else { continue }
            let end = (at.last!..<w.count).first { stops(w[$0]) }.map { $0 + 1 } ?? w.count
            let items = [(v + 1)..<first] + at.indices.map { (at[$0] + 2)..<($0 + 1 < at.count ? at[$0 + 1] : end) }
            guard items.allSatisfy({ (1...25).contains($0.count) }) else { continue }
            return Found(head: from..<(v + 1), items: items, rest: end, numbered: false)
        }
        return nil
    }
    private static let states: Set<String> = ["done", "finished", "shipped", "in progress", "ongoing", "blocked", "waiting", "on hold", "next", "next up", "up next", "to do", "still open", "open", "not started", "pending", "in review", "yesterday", "today", "tomorrow", "blockers"]
    private static let atWork: Set<String> = Set("update standup status sprint fixed fix fixing shipped ship shipping finished finish finishing merged merge deployed deploy deploying released release launched launch launching tested test testing reviewed review reviewing wrote writing drafted draft drafting designed design designing built build building worked working coding refactored implemented implement debugged debugging sent invoice invoices client clients customer customers bug bugs ticket tickets feature features meeting meetings report reports slides deck page api login app code script server database backend frontend demo release documentation docs proposal presentation project team interviewed interviews onboarding campaign budget".split(separator: " ").map(String.init))
    /// "Status update. Done, the import script. In progress, the billing page. Blocked, the App Store review."
    private static func status(_ words: [Word], _ w: [String], _ b: [String]) -> String? {
        var lines: [String] = [], first = 0, i = 0, seen: Set<String> = []
        while i < w.count {
            let stop = (i..<w.count).first { stops(w[$0]) } ?? w.count - 1
            let n = (1...2).first { i + $0 <= stop && ",:".contains(w[i + $0 - 1].last ?? " ") && states.contains(b[i..<(i + $0)].joined(separator: " ")) }
            if let n, w[stop].last != "?", stop - i < 40, seen.insert(b[i..<(i + n)].joined(separator: " ")).inserted {
                if lines.isEmpty { first = i }
                var label = w[i..<(i + n)].joined(separator: " "); label.removeLast()
                var text = w[(i + n)...stop].joined(separator: " "); if text.last == "." { text.removeLast() }
                lines.append("- " + Polish.capitalised(label) + ": " + text)
            } else if !lines.isEmpty { break }
            i = stop + 1
        }
        // "Yesterday, we went to the zoo. Today, it's raining. Tomorrow, we fly home." is told; a report is about work.
        if seen.isSubset(of: ["yesterday", "today", "tomorrow"]), b.filter({ Self.atWork.contains($0) }).count < 2 { return nil }
        guard lines.count > 2, seen.contains(where: { !["yesterday", "today", "tomorrow", "next"].contains($0) }) || lines.count > 2 && seen.isSuperset(of: ["yesterday", "today"]) else { return nil }
        // "Hey team, status update." leads to it; whole sentences before that stay as they are.
        let from = first > 1 ? (0..<(first - 1)).last { stops(w[$0]) }.map { $0 + 1 } ?? 0 : 0
        var out = from > 0 ? w[..<from].joined(separator: " ") + "\n\n" : ""
        if first > from {
            var head = w[from..<first].joined(separator: " ")
            if first - from < 8, head.last == "." || head.last == "," { head.removeLast(); head += ":" }
            out += head + "\n"
        }
        out += lines.joined(separator: "\n")
        return i < w.count ? out + "\n\n" + Polish.capitalised(w[i...].joined(separator: " ")) : out
    }

    /// "Reminder list for the babysitter. Bedtime is at eight. No screens after dinner. …", "Here's the plan. Friday we drive up. Saturday we hike. …"
    private static func told(_ w: [String], _ b: [String]) -> Found? {
        var from = 0
        while from < w.count {
            let stop = (from..<w.count).first { stops(w[$0]) } ?? w.count - 1
            defer { from = stop + 1 }
            guard stop + 6 < w.count, stop - from < 9, ".:".contains(w[stop].last ?? " ") else { continue }
            let h = Array(b[from...stop].drop { ["okay", "ok", "so", "and", "also", "hey", "well", "alright", "right", "now"].contains($0) })
            var next: [Range<Int>] = [], i = stop + 1
            while i < w.count { let e = (i..<w.count).first { stops(w[$0]) } ?? w.count - 1; next.append(i..<(e + 1)); i = e + 1 }
            // A day in front of every one of them.
            if ["here's", "here", "this"].contains(h.first ?? "") || h.count < 5, h.contains(where: { ["plan", "schedule", "itinerary", "programme", "program", "week"].contains($0) }), !h.contains(where: { ["not", "no", "was", "changed"].contains($0) }) {
                var seen: Set<String> = []
                let days = next.prefix { r in
                    let k = b[r.lowerBound] == "on" ? r.lowerBound + 1 : r.lowerBound
                    return r.count > 2 && r.count < 16 && k < r.upperBound && Polish.isMonthOrDay(b[k]) && w[r.upperBound - 1].last != "?" && seen.insert(b[k]).inserted
                }
                if days.count > 2 { return Found(head: from..<(stop + 1), items: Array(days), rest: days.last!.upperBound, numbered: false) }
            }
            // Everything that comes after it, in short sentences.
            if let l = h.firstIndex(where: { ["list", "rules", "reminders", "notes"].contains($0) }), l > 0 || h[l] != "list", l < 3, h.count > 1, l + 1 == h.count || ["for", "from"].contains(h[l + 1]), !h.contains(where: { sentenceVerbs.contains($0) || subjects.contains($0) || Tidy.helpers.contains($0) || ["not", "no", "make", "send", "add", "check", "see", "read", "update"].contains($0) || $0.contains("'") && !$0.hasSuffix("'s") }),
               (3...10).contains(next.count), next.allSatisfy({ r in (2...12).contains(r.count) && w[r.upperBound - 1].last == "." && !["i", "thanks", "thank", "see", "love", "that", "this", "it", "but", "so", "and", "because"].contains(b[r.lowerBound]) }) {
                return Found(head: from..<(stop + 1), items: next, rest: w.count, numbered: false)
            }
        }
        return nil
    }
    private static let counted: Set<String> = Set("order guests reasons sections attendees participants ingredients requirements supplies deliverables toppings chapters stops slides modules pages".split(separator: " ").map(String.init))
    private static let abstract: Set<String> = Set("love time money patience luck sleep rest hope faith trust help support energy care attention respect peace space".split(separator: " ").map(String.init))
    /// "The order is four kilos of potatoes, one kilo of carrots, …", "The new hire needs a laptop, a badge, …": four things or more, and nothing else in the sentence.
    private static func things(_ w: [String], _ b: [String]) -> Found? {
        var from = 0
        while from < w.count {
            var stop = (from..<w.count).first { stops(w[$0]) } ?? w.count - 1
            defer { from = stop + 1 }
            guard w[stop].last != "?", w[stop].last != "!", stop - from > 6 else { continue }
            var lead: Int?, people = false
            for v in (from + 1)..<min(stop, from + 12) where !(from..<v).contains(where: { stops(w[$0]) }) {
                let h = b[from..<v]
                if ["is", "are", "were"].contains(b[v]), let k = h.firstIndex(where: counted.contains), k < from + 3, h.contains(where: { ["the", "my", "our", "guests", "reasons", "so"].contains($0) }), !h.contains(where: { ["not", "no", "if", "when", "one", "of", "that", "which"].contains($0) }), b[v] != "is" || b[v - 1] == "order" || h.contains("for") && (Polish.isPlan(b[v - 1]) || h.prefix(3).contains("order")) { lead = v; people = ["guests", "attendees", "participants"].contains(b[k]); break }
                if pause(w[v]), v > from + 1, ["these", "following"].contains(b[v - 1]), counted.contains(b[v]) || ["things", "points", "topics", "features", "fields", "columns", "tabs"].contains(b[v]), h.contains("with") || h.contains(where: { ["add", "include", "need", "cover"].contains($0) }) { lead = v; break }
                if !pause(w[v]), ["need", "needs"].contains(b[v]) || ["buy", "get", "pack", "bring"].contains(b[v]) && b[v - 1] == "to" && h.contains(where: { $0.hasPrefix("need") || $0 == "have" }), ["from", "for", "at"].contains(b[from]) && ["the", "my", "our"].contains(b[from + 1]) || b[from] == "the" && b[v] == "needs",
                   !h.contains(where: { ["not", "don't", "if", "when", "that", "who", "which", "doesn't"].contains($0) }), b[v + 1] != "to" { lead = v; break }
            }
            guard let v = lead, v + 4 < stop else { continue }
            // "…, so I'll go tomorrow": that is no longer on it.
            var rest = stop + 1
            if let c = (v + 1..<stop).first(where: { w[$0].last == "," && ["so", "because", "but", "since"].contains(b[$0 + 1]) }) { rest = c + 1; stop = c }
            var items: [Range<Int>] = [], a = v + 1
            for k in (v + 1)...stop where k == stop || w[k].last == "," { items.append((["and", "plus"].contains(b[a]) && a < k ? a + 1 : a)..<(k + 1)); a = k + 1 }
            let led = items.last.map { $0.lowerBound > v + 1 && ["and", "plus"].contains(b[$0.lowerBound - 1]) } ?? false
            if !led { guard b[v].hasSuffix("s") && pause(w[v]) || items.contains(where: { $0.contains { b[$0] == "and" } }) else { continue } }
            if !led, let l = items.last, let m = l.dropFirst().dropLast().last(where: { b[$0] == "and" }) { items[items.count - 1] = l.lowerBound..<m; items.append((m + 1)..<l.upperBound) }
            guard items.count > 3, items.allSatisfy({ r in
                let think = b[r].starts(with: ["i", "think"]) ? r.lowerBound + 2 : r.lowerBound, x = b[think..<max(think, r.upperBound)].drop { $0 == "also" }
                guard let f = x.first, r.count < 11 else { return false }
                if f == "how" { return x.count > 2 && x.count < 6 }
                return (!notAnItem.contains(f) || f == "no" && x.count > 1) && f != "or" && !x.prefix { !["that", "who", "which", "if"].contains($0) }.contains { sentenceVerbs.contains($0) || Tidy.helpers.contains($0) || subjects.contains($0) || x.count == 1 && abstract.contains($0) }
            }) else { continue }
            // Names alone, or single words, stay in their sentence.
            let thin = items.filter { $0.count == 1 }.count, names = items.dropFirst().filter { r in w[r.lowerBound].first?.isUppercase == true }.count
            if !people, names * 2 > items.count { continue }
            if thin * 2 > items.count, !(pause(w[v]) && counted.contains(b[v])), b[from] != "from", b[from] != "for" { continue }
            defer { from = rest }
            return Found(head: from..<(v + 1), items: items, rest: rest, numbered: false)
        }
        return nil
    }
}
