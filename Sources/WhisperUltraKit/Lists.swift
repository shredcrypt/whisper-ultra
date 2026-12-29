import Foundation

/// Writes a spoken list as a list: "grocery list, milk, eggs, and bread", "one, … two, …", "first, … second, … third, …",
/// "bullet point … bullet point …". Plain rules, English only. A sentence that merely has commas in it stays a sentence.
public enum Lists {
    typealias Word = LiveTranscript.Word
    struct Found { var head: Range<Int>, items: [Range<Int>], rest: Int, numbered: Bool, command = false, asks = false }

    /// For a box with one line: "Buy:\n- milk\n- eggs" → "Buy: milk, eggs".
    public static func oneLine(_ s: String) -> String {
        var out = ""
        for l in s.split(separator: "\n") {
            let t = l.replacing(#/^\s*([-•*]|\d{1,2}[.)])\s+/#, with: "").trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { continue }
            if !out.isEmpty { out += ".,;:!?…".contains(out.last!) ? " " : ", " }
            out += t
        }
        return out
    }
    /// The text with its lists, or nil when nothing in it is a list.
    static func text(_ words: [Word]) -> String? {
        guard words.count >= 4, !words.contains(where: { $0.text.contains("\n") }) else { return nil }
        let w = words.map(\.text), b = w.map(Polish.bare)
        // "To-do list. One, … Two, …": the counting says more than the commas.
        let m = marked(w, b), n = named(w, b)
        guard var f = (m == nil || (n.map { $0.rest <= m!.items[0].lowerBound } ?? false) ? n : m) ?? measured(w, b) else { return nil }
        f = begunAnew(withSizes(f, b), w, b)
        var out = f.command ? "" : head(Array(w[f.head]))
        // The sentences before "Grocery list:" are a paragraph of their own.
        let start = f.head.lowerBound
        if start > 0 { out = w[..<start].joined(separator: " ") + (out.isEmpty ? "" : "\n\n" + out) }
        let long = f.items.contains { !single(w, b, $0) }          // whole paragraphs keep their full stops
        // "Two, book the room. Actually scratch two."
        var ranges = f.items, gone: Set<Int> = [], rest = f.rest
        for k in ranges.indices where !single(w, b, ranges[k]) {
            guard let e = ranges[k].dropLast().last(where: { stops(w[$0]) }), let x = named(by: e + 1, w, b, ranges, numbered: f.numbered, gone), x.end >= ranges[k].upperBound, x.instead == nil else { continue }
            gone.insert(x.item); ranges[k] = ranges[k].lowerBound..<(e + 1)
        }
        while rest < w.count, let x = named(by: rest, w, b, ranges, numbered: f.numbered, gone), gone.count + 1 < ranges.count {
            if let y = x.instead { ranges[x.item] = y } else { gone.insert(x.item) }
            rest = x.end
        }
        let still = ranges.indices.filter { !gone.contains($0) }.map { ranges[$0] }
        let full = gone.isEmpty ? long : still.contains { !single(w, b, $0) }
        let items = still.map { item(Array(w[$0]), full: full) }
        for (i, t) in items.enumerated() { out += (out.isEmpty ? "" : "\n") + (f.numbered ? "\(i + 1). " : "- ") + t }
        if rest < words.count {
            let rest = Array(words[rest...])
            out += "\n\n" + (text(rest) ?? Polish.capitalised(rest.map(\.text).joined(separator: " ")))
        }
        return out
    }
    /// "Steps: open settings, then tap privacy, then turn off tracking.", "First open the terminal, then pull the changes, then restart the server."
    /// Only what somebody is told to do: "First we went to Rome, then we flew to Paris, then home" is a story.
    static func steps(_ words: [Word]) -> String? {
        guard !words.contains(where: { $0.text.contains("\n") }) else { return nil }
        if let t = without(words) { return text(t) ?? steps(t) ?? Tidy.shared.list(t) ?? Polish.text(t) }
        let w = words.map(\.text), b = w.map(Polish.bare)
        var from = 0
        while from < w.count {
            var stop = (from..<w.count).first { stops(w[$0]) } ?? w.count - 1
            defer { from = stop + 1 }
            let colon = (from..<min(stop, from + 7)).first { w[$0].last == ":" }
            guard w[stop].last != "?", let start = colon.map({ $0 + 1 }) ?? (from..<min(stop, from + 3)).first(where: { b[$0] == "first" }).flatMap({ f in b[from..<f].allSatisfy { ["okay", "ok", "so"].contains($0) } ? f + 1 : nil }) else { continue }
            var begins = [start], ends: [Int] = [], k = start + 1
            while k < w.count {
                if k > stop {
                    // "First, boil the water. Then add the pasta. Finally, drain it."
                    guard colon == nil, let n = then(w, b, k), n < w.count, doing.contains(b[n]) || begins.count > 1 && ["finally", "lastly"].contains(b[n - 1]) && !Polish.isFunctionWord(b[n]) else { break }
                    stop = (k..<w.count).first { stops(w[$0]) } ?? w.count - 1
                    if w[stop].last == "?" { stop = k - 1; break }
                    ends.append(k); begins.append(n); k = n + 1; continue
                }
                if b[k] == "then", k < stop, w[k - 1].last == "," || b[k - 1] == "and" { ends.append(k); begins.append(k + 1) }
                k += 1
            }
            ends.append(stop + 1)
            guard begins.count >= 3, zip(begins, ends).allSatisfy({ s, e in
                colon == nil ? e > s && doing.contains(b[s]) && w[s].first?.isUppercase != true || s == start && doing.contains(b[s])
                    : e - s >= 2 && !Polish.isFunctionWord(b[s]) && !subjects.contains(b[s]) && !b[s].hasSuffix("ed") && !["came", "comes", "went", "goes", "home"].contains(b[s]) }) else { continue }
            var out = from > 0 ? w[..<from].joined(separator: " ") + (colon == nil ? "\n" : "\n\n") : ""
            if let colon { out += Polish.capitalised(w[from...colon].joined(separator: " ")) + "\n" }
            out += zip(begins, ends).enumerated().map { "\($0 + 1). " + Polish.capitalised(item(Array(w[$1.0..<$1.1]), full: false)) }.joined(separator: "\n")
            if stop + 1 < w.count { out += "\n\n" + Polish.capitalised(w[(stop + 1)...].joined(separator: " ")) }
            return out
        }
        return nil
    }
    /// "then", "next,", "after that", "finally," in front of the next step: where the step itself begins.
    private static func then(_ w: [String], _ b: [String], _ at: Int) -> Int? {
        var i = at
        if b[i] == "and", i + 1 < b.count { i += 1 }
        if ["then", "next", "finally", "lastly"].contains(b[i]) { return i + 1 }
        return b[i] == "after" && i + 1 < b.count && b[i + 1] == "that" ? i + 2 : nil
    }
    /// What people tell others, or themselves, to do.
    static func isChore(_ w: String) -> Bool { doing.contains(w) }
    static let doing: Set<String> = Set("preheat pause fit tighten postpone avoid add format answer approve archive arrange ask assign attach backup bake beat blend block boil book bring brush build buy call cancel change charge check chill choose chop clean clear click clone close collect commit compare compile configure confirm connect contact cook copy create cut debug define delete deliver deploy design disable discuss download draft drain drop dry edit email empty enable enter export feed file fill find finish fix fold follow fry get give go grab grate grill hang heat hide hire import improve insert inspect install invite iron launch learn lock log make mark measure merge message mix mount move mow open order organize organise pack paint pay peel pick plan plug post pour practice prepare press print publish pull push put raise read rebuild record redo refactor refund register release remove rename renew repair replace reply report request reset resize restart return review rinse roll rotate run save schedule search season select sell send serve set setup share ship shut sign simmer slice sort spread sprinkle start stir stop submit swap sweep switch sync tag take tap tell test text thank tidy toast track train transfer translate try turn type unplug unlock unpack update upgrade upload use vacuum validate verify visit wait walk wash water whisk wipe wire wrap write rehearse combine crack marinate season reboot reproduce double-check".split(separator: " ").map(String.init))

    // MARK: "Scratch the eggs", said about a list

    /// Said when something was wrong; never a thing on a list.
    static let cues: Set<String> = ["sorry", "wait", "actually", "oops", "whoops", "no", "no wait", "wait no", "sorry no", "actually no", "i mean", "correction", "hold on", "rather", "or rather", "scratch that"]
    /// "tofu, sorry, tempeh": what stood in front of the cue was wrong. nil when the cue has nothing to put right.
    static func withoutCues(_ items: [Range<Int>], _ b: [String]) -> [Range<Int>]? {
        var out: [Range<Int>] = []
        for (k, r) in items.enumerated() {
            guard cues.contains(b[r].joined(separator: " ")) else { out.append(r); continue }
            guard k > 0, k + 1 < items.count, !out.isEmpty else { return nil }
            out.removeLast()
        }
        // "money, because we're running low, the lease, and my mum" are three things, "I locked the door, …, and when I came back it was open" is none.
        let more: Set<String> = ["because", "cause", "which", "who", "not", "but", "so", "since", "although", "though", "especially", "except", "ideally", "preferably", "unless", "until", "including", "even"]
        for k in out.indices.dropFirst().reversed() where more.contains(b[out[k].lowerBound]) && out[k - 1].upperBound == out[k].lowerBound && out[k].count > 1 { out[k - 1] = out[k - 1].lowerBound..<out[k].upperBound; out.remove(at: k) }
        let turns = out.filter { ["when", "if", "while", "whenever", "after", "before", "once"].contains(b[$0.lowerBound]) }.count
        if turns > 0, turns < out.count { return nil }
        return out
    }
    private static let leaving: [[String]] = [["scratch"], ["skip"], ["forget"], ["forget", "about"], ["cross", "off"], ["cross", "out"], ["never", "mind"], ["not"], ["no"], ["without"], ["remove"], ["delete"], ["drop"], ["take", "out"], ["take", "off"], ["leave", "out"]]
    /// These are also things to do with something: they have to name the thing itself, "scratch the bank" may mean "Call the bank".
    private static let also: Set<String> = ["remove", "delete", "drop", "take", "leave", "skip"]
    private static let articles: Set<String> = ["the", "a", "an", "some", "my", "our", "that", "those"]

    /// "Actually, scratch the eggs." at word `at`: which item it names, when it is exactly one, and where the sentence ends.
    static func named(by at: Int, _ w: [String], _ b: [String], _ items: [Range<Int>], numbered: Bool, _ gone: Set<Int> = []) -> (item: Int, end: Int, instead: Range<Int>?)? {
        guard at < w.count else { return nil }
        var i = at
        while i < w.count, ["actually", "oh", "wait", "sorry", "okay", "ok", "hmm", "and"].contains(b[i]) || (b[i] == "no" && w[i].last == ",") { i += 1 }
        let end = (i..<w.count).first { stops(w[$0]) } ?? w.count - 1
        guard i < end, end - i <= 8, w[end].last != "?", let cue = leaving.filter({ i + $0.count <= end && Array(b[i..<(i + $0.count)]) == $0 }).max(by: { $0.count < $1.count }), !ends(w[i + cue.count - 1]) else { return nil }
        i += cue.count
        var to = end + 1, instead: Range<Int>?
        // "No, not bread, rice."
        if cue == ["not"], let c = (i...end).first(where: { w[$0].last == "," }), c < end {
            to = c + 1; instead = (["but", "make", "just"].contains(b[to]) && to < end ? to + 1 : to)..<(end + 1)
            guard instead!.count <= 4, !b[instead!].contains(where: { sentenceVerbs.contains($0) || subjects.contains($0) }) else { return nil }
        }
        for t in [["from", "the", "list"], ["off", "the", "list"], ["on", "the", "list"], ["please"], ["again"], ["though"], ["then"], ["too"]] where to - i > t.count && Array(b[(to - t.count)..<to]) == t { to -= t.count }
        func core(_ r: Range<Int>) -> [String] { Array(b[r].drop { articles.contains($0) || connectors.contains($0) }) }
        let what = core(i..<to)
        guard (1...4).contains(what.count) else { return nil }
        var hits: [Int]
        // "scratch two", "remove number two", "scratch the last one"
        let place = what.filter { !["number", "item", "point", "step", "one"].contains($0) || what.count == 1 }
        if place == ["last"] { hits = [items.count - 1] }
        else if place.count == 1, let n = (numbered || what.count > 1 ? numbers.firstIndex(of: place[0]) ?? Int(place[0]).map { $0 - 1 } : nil) ?? (what.last == "one" ? ordinals.firstIndex(of: place[0]) : nil) { hits = items.indices.contains(n) ? [n] : [] }
        else {
            func same(_ a: [String], _ c: [String]) -> Bool { a == c || a.count == c.count && a.dropLast() == c.dropLast() && (a.last! + "s" == c.last! || c.last! + "s" == a.last!) }
            hits = items.indices.filter { same(core(items[$0]), what) }
            if hits.isEmpty, !also.contains(cue[0]) || instead != nil { hits = items.indices.filter { k in let c = core(items[k]); return c.count > what.count && (0...(c.count - what.count)).contains { same(Array(c[$0..<($0 + what.count)]), what) } } }
        }
        return hits.count == 1 && !gone.contains(hits[0]) ? (hits[0], end + 1, instead) : nil
    }
    /// "Invite Ben, Cara, Dev, scratch Dev, and Eli.", "Get milk, eggs, bread. No, not bread, rice.": the same in a plain sentence. nil when nothing is taken out.
    private static func without(_ words: [Word]) -> [Word]? {
        let w = words.map(\.text), b = w.map(Polish.bare)
        for i in b.indices.dropFirst(3) where ["scratch", "not"].contains(b[i]) && ends(w[i - 1]) && !ends(w[i]) {
            // Back over "no wait," to the end of what was said before.
            var c = i; while c > 1, ["no", "wait", "actually", "sorry", "oh"].contains(b[c - 1]) { c -= 1 }
            guard ends(w[c - 1]) else { continue }
            let from = (0..<(c - 1)).last { stops(w[$0]) }.map { $0 + 1 } ?? 0
            var parts: [Range<Int>] = [], a = from
            for k in from..<c where ends(w[k]) { parts.append(a..<(k + 1)); a = k + 1 }
            guard parts.count >= 3, parts.dropFirst().allSatisfy({ $0.count <= 4 }) else { continue }
            func core(_ r: Range<Int>) -> [String] { Array(b[r].drop { articles.contains($0) || connectors.contains($0) }) }
            let close = (i..<w.count).first { ends(w[$0]) } ?? w.count - 1, what = core((i + 1)..<(close + 1))
            let hits = parts.indices.filter { $0 == 0 ? parts[0].count > what.count && Array(b[parts[0]].suffix(what.count)) == what : core(parts[$0]) == what }
            guard !what.isEmpty, what.count <= 3, hits.count == 1, let h = hits.first else { continue }
            var out = words, keep = Array(words.indices)
            let gone = h == 0 ? (parts[0].upperBound - what.count)..<parts[0].upperBound : parts[h]
            // "No, not bread, rice.": the rice stands where the bread was.
            if b[i] == "not", w[close].last == ",", stops(w[c - 1]), let stop = (close + 1..<w.count).first(where: { stops(w[$0]) }), stop - close <= 3, !b[(close + 1)...stop].contains(where: { sentenceVerbs.contains($0) || subjects.contains($0) }) {
                guard h > 0 else { continue }
                var new = Array(words[(close + 1)...stop]); let mark = w[gone.upperBound - 1].last!
                while let l = new[new.count - 1].text.last, ",.;:!?".contains(l) { new[new.count - 1].text.removeLast() }
                new[new.count - 1].text.append(mark)
                return Array(words[..<gone.lowerBound]) + new + Array(words[gone.upperBound..<c]) + Array(words[(stop + 1)...])
            }
            // "Scratch the eggs, they were bad." says more than that.
            guard h > 0 || parts.count > 3, !stops(w[c - 1]) || stops(w[close]), stops(w[close]) || close + 1 < w.count && !subjects.contains(b[close + 1]) else { continue }
            keep.removeAll { gone.contains($0) || (c...close).contains($0) }
            // The mark that ended the sentence stays its end.
            if w[close].last != ",", let l = keep.last(where: { $0 < c }) { while let m = out[l].text.last, ",.;:".contains(m) { out[l].text.removeLast() }; out[l].text.append(w[close].last!) }
            return keep.map { out[$0] }
        }
        return nil
    }

    /// Does this text end in a list line, or start with one?
    static func isLine(_ s: Substring) -> Bool { s.range(of: #"^\s*(-|•|\d{1,2}\.|[A-Ha-h]\.) \S"#, options: .regularExpression) != nil }

    static func ends(_ s: String) -> Bool { s.last.map { ",.:;?!—–".contains($0) } ?? false }
    /// Does the sentence end here? Not at "Mr." or "Dr."
    static func stops(_ s: String) -> Bool { s.last.map { "?!".contains($0) } ?? false || s.hasSuffix(".") && !["mr.", "mrs.", "ms.", "dr.", "prof.", "e.g.", "i.e.", "vs.", "approx."].contains(s.lowercased()) }

    /// One sentence at most. "Call the bank. And" is one: the "and" belongs to the next item.
    private static func single(_ w: [String], _ b: [String], _ r: Range<Int>) -> Bool {
        let e = r.last { !connectors.contains(b[$0]) || $0 > r.lowerBound && ["the", "a"].contains(b[$0 - 1]) } ?? r.lowerBound
        return !(r.lowerBound..<e).contains { stops(w[$0]) }
    }

    /// "I need three things." → "I need three things:"
    private static func head(_ w: [String]) -> String {
        var t = w.joined(separator: " ")
        while let l = t.last, ",;.—– ".contains(l) { t.removeLast() }
        if let l = t.last, !":?!".contains(l) { t += ":" }
        return Polish.capitalised(t)
    }
    static func item(_ w: [String], full: Bool) -> String {
        var w = w
        while w.count > 1, let l = w.last, connectors.contains(Polish.bare(l)), !["the", "a"].contains(Polish.bare(w[w.count - 2])) { w.removeLast() }
        var t = w.joined(separator: " ")
        while let l = t.last, ",;: ".contains(l) { t.removeLast() }
        if t.last == ".", !full, !w.last!.dropLast().contains(".") || Codes.files.contains(w.last!.dropLast().split(separator: ".").last?.lowercased() ?? "") { t.removeLast() }
        // "iPhone" and "example.com" keep their own spelling.
        if let f = w.first, f.trimmingCharacters(in: .punctuationCharacters).allSatisfy({ $0.isLowercase || "'’-".contains($0) }) { t = Polish.capitalised(t) }
        return t
    }
    private static let connectors: Set<String> = ["and", "then", "also", "plus"]

    // MARK: "one, … two, …", "first, … second, …", "number one … number two …", "bullet point … bullet point …"

    private static let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    private static let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]
    private static let last: Set<String> = ["finally", "lastly"]
    private static let determinersOrSubjects: Set<String> = ["the", "a", "an", "my", "our", "your", "it", "we", "i", "you", "they", "he", "she", "please"]
    /// "first charge … second format … third pack …", "one finish … two rehearse … three get …"
    private static func inRow(_ b: [String]) -> Bool {
        let names = b[0] == "one" ? ["one", "two", "three", "four", "five", "six"] : ["first", "second", "third", "fourth", "fifth", "sixth"]
        var n = 0
        for i in b.indices.dropLast() where n < names.count && b[i] == names[n] && doing.contains(b[i + 1]) { n += 1 }
        return n > 2
    }
    private enum Style: Equatable { case bullet, plain, ordinal, called(String) }
    private static let counted: Set<String> = ["step", "point", "item", "option", "reason", "question", "task", "problem", "idea", "goal", "priority", "topic", "issue", "bug", "rule", "lesson", "tip", "fact", "mistake"]
    /// What follows shows that the number is part of the sentence: "step one is …", "one of them …".
    private static let goesOn: Set<String> = ["is", "was", "are", "were", "of", "or", "to", "in", "on", "at", "for", "has", "had", "will", "would", "goes", "went", "comes", "came", "that", "which", "who", "about", "says", "said", "should", "can", "could", "might", "needs", "isn't", "wasn't"]
    static let subjects: Set<String> = ["i", "i'm", "i'd", "i'll", "we", "we'll", "we're", "you", "you'll", "he", "she", "they", "it", "it's", "there", "there's", "let's", "please"]

    private static func marked(_ w: [String], _ b: [String]) -> Found? {
        // "one finish the slides two rehearse the talk three get some sleep": no pauses at all.
        let bare = !w.dropLast().contains(where: ends) && w.count > 8 && (b[0] == "one" || b[0] == "first") && Self.inRow(b)
        // "bullet point dizzy when I stand up bullet point ringing in the ear bullet point …"
        let said = zip(b, b.dropFirst()).filter { $0 == ("bullet", "point") }.count > 2
        func fresh(_ i: Int) -> Bool {          // a clause begins here
            if bare, i + 1 < b.count, doing.contains(b[i + 1]) { return true }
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
                // "Dash fix auth. Dash update docs.", "Bullet fix the login, bullet update the docs"
                if fresh(i), j == i, b[i] == "bullet" || b[i] == "dash" || b[i] == "hyphen", i + 1 < w.count, b[i] == "dash" ? ends(w[i]) || doing.contains(b[i + 1]) : b[i] == "hyphen" ? ends(w[i]) : !ends(w[i]) && !shots.contains(b[i + 1]) && !Polish.isFunctionWord(b[i + 1]) { return after(1) }
                guard j < w.count, b[j] == "bullet", i == 0 || ends(w[i - 1]) || !Polish.isFunctionWord(b[i - 1]) || connectors.contains(b[i - 1]) || said && !["the", "a", "each", "every", "this", "that", "one", "first", "last", "my", "your", "per", "of"].contains(b[i - 1]) else { return nil }
                if j + 1 < w.count, b[j + 1] == "point" { return after(j + 2 - i) }
                return fresh(i) && (ends(w[j]) || j > i) ? after(j + 1 - i) : nil
            case .called(let name):
                // "Rule number one, no phones at the table. Rule number two, …"
                if name != "number", n <= numbers.count, i + 3 < w.count, b[i] == name, b[i + 1] == "number", numbered(i + 2, n), !ends(w[i]), !ends(w[i + 1]), ends(w[i + 2]), i == 0 || ends(w[i - 1]) || connectors.contains(b[i - 1]) { return after(3) }
                if name == "number", i > 0, Self.counted.contains(b[i - 1]), !ends(w[i - 1]) { return nil }
                // "Winner number one: Sam. Winner number two: Jo."
                if name == "number", i > 0, !ends(w[i - 1]), !Polish.isFunctionWord(b[i - 1]), !connectors.contains(b[i - 1]), b.indices.contains(where: { $0 != i && $0 > 0 && b[$0] == "number" && b[$0 - 1] == b[i - 1] }) { return nil }
                guard n <= numbers.count, i + 1 < w.count, b[i] == name, numbered(i + 1, n), !ends(w[i]), i == 0 || n > 2 || ends(w[i - 1]) || !Polish.isFunctionWord(b[i - 1]) || connectors.contains(b[i - 1]) else { return nil }
                // "Option one costs more" is a sentence.
                return ["number", "step", "point", "item", "priority"].contains(name) || ends(w[i + 1]) ? after(2) : nil
            case .plain:
                if bare, b[0] == "one", n <= numbers.count, numbered(i, n), i + 1 < w.count, doing.contains(b[i + 1]) { return 1 }
                // "I need three things one, fix the login, two, …" comes without a mark in front.
                // "Directions, one come off at junction 12, two go left, three look for the gate"
                if n <= numbers.count, fresh(i), numbered(i, n), !ends(w[i]), i > 0, i + 2 < w.count, doing.contains(b[i + 1]) || ["i", "we", "you"].contains(b[i + 1]) || ["come", "head", "keep", "exit", "look", "walk", "drive", "cross", "take", "stay", "ring", "park"].contains(b[i + 1]),
                   b[max(0, i - (n == 1 ? 8 : 60))..<i].contains(where: { announced.contains($0) || ["directions", "instructions", "plan", "recipe", "list", "agenda"].contains($0) }) { return 1 }
                guard n <= numbers.count, fresh(i) || (n == 1 && (announced.contains(b[i - 1]) || ["to", "you", "should", "must"].contains(b[i - 1]))), numbered(i, n), ends(w[i]) else { return nil }
                return after(1)
            case .ordinal:
                guard fresh(i) else { return nil }
                if n >= 3, b[i] == "last", i + 3 < w.count, b[i + 1] == "of", b[i + 2] == "all" { return after(3) }
                // "First of all …, second of all …, and last it should …"
                if n >= 2, b[i] == "last", !ends(w[i]), i + 2 < w.count, determinersOrSubjects.contains(b[i + 1]), zip(b[..<i], b[..<i].dropFirst()).contains(where: { $0 == ("of", "all") }) { return after(1) }
                if n >= 3, last.contains(b[i]) { return ends(w[i]) || i + 1 < w.count && (b[..<i].contains("firstly") || doing.contains(b[i + 1]) || subjects.contains(b[i + 1])) ? after(1) : nil }
                guard n <= ordinals.count, b[i] == ordinals[n - 1] || b[i] == ordinals[n - 1] + "ly" || b[i] == ["1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th", "9th", "10th"][n - 1] else { return nil }
                if i + 2 < w.count, b[i + 1] == "of", b[i + 2] == "all" { return after(3) }
                if ends(w[i]) || (i + 1 < w.count && subjects.contains(b[i + 1])) { return after(1) }
                guard i + 1 < w.count else { return nil }
                // "First thing, fix auth. Second thing, update docs."
                if ["thing", "one", "up", "task", "step", "point", "item", "reason", "question", "option", "problem", "topic"].contains(b[i + 1]), ends(w[i + 1]) { return after(2) }
                // "First fix auth, second update docs", but not "First order was late, second order was fine"
                if doing.contains(b[i + 1]) || n >= 3 && !goesOn.contains(b[i + 1]) && !["time", "place", "one", "class"].contains(b[i + 1]), i + 2 >= w.count || ends(w[i + 1]) || !goesOn.subtracting(["in", "on", "to", "at", "for", "of", "or", "that", "about"]).contains(b[i + 2]) { return after(1) }
                // "Firstly the price is wrong", "Priorities: first revenue, second retention"
                return b[i].hasSuffix("ly") || (n == 1 ? i > 0 && w[i - 1].hasSuffix(":") : w[..<i].contains { $0.hasSuffix(":") }) ? after(1) : nil
            }
        }
        var best: Found?
        for style in [Style.bullet, .called("number"), .called("step"), .called("point"), .called("item"), .called("option"), .called("reason"), .called("question"), .called("task"), .called("problem"), .called("idea"), .called("goal"), .called("priority"), .called("topic"), .called("issue"), .called("bug"), .called("rule"), .called("lesson"), .called("tip"), .called("fact"), .called("mistake"), .plain, .ordinal] {
            var at: [(from: Int, to: Int)] = [], i = 0, closed = false
            while i < w.count, !closed {
                if let len = mark(i, at.count + 1, style) { closed = style == .ordinal && last.contains(b[i]); at.append((i, i + len)); i += len } else { i += 1 }
            }
            guard at.count >= 2 else { continue }
            let head = 0..<at[0].from
            // Two are enough when they are plainly counted, or when they were announced; "First, thanks. Second, sorry." is a letter.
            var items = at.indices.map { k in at[k].to..<(k + 1 < at.count ? at[k + 1].from : w.count) }
            if style == .ordinal, at.count < 3, !announces(w, b, head), !items.dropLast().allSatisfy({ single(w, b, $0) && $0.count <= 12 }) { continue }
            if style != .bullet, at.count < 3, !announces(w, b, head), !items.allSatisfy({ told(b, $0) || style != .ordinal && !["i", "i'm", "you", "you're"].contains(b[$0.lowerBound]) }) { continue }
            // "First, I was angry. Second, I was tired. Third, I hadn't eaten." tells what happened.
            if style == .ordinal, !announces(w, b, head), items.filter({ happened(b, $0) }).count * 2 > items.count { continue }
            guard items.allSatisfy({ (1...60).contains($0.count) }) || (items.dropLast().allSatisfy { (1...60).contains($0.count) } && !items.last!.isEmpty) else { continue }
            guard items.allSatisfy({ r in r.contains { !connectors.contains(b[$0]) } }) else { continue }
            // The last point ends where the others do: after one sentence, when they are one sentence each.
            var rest = w.count
            if items.dropLast().allSatisfy({ single(w, b, $0) }), let e = items.last!.first(where: { stops(w[$0]) }) { rest = e + 1; items[items.count - 1] = items.last!.lowerBound..<rest }
            if style != .bullet, let e = farewell(w, b, items.last!) { rest = e; items[items.count - 1] = items.last!.lowerBound..<e }
            guard items.last!.count <= 60 else { continue }
            // "She asked question one: who? He asked question two: when?"
            if case .called = style, items.dropLast().allSatisfy({ r in r.dropLast().last(where: { stops(w[$0]) }).map { ["he", "she", "they", "we", "i", "you"].contains(b[$0 + 1]) && r.upperBound - $0 < 6 } ?? false }) { continue }
            let f = Found(head: lead(w, head), items: items, rest: rest, numbered: style != .bullet)
            if best == nil || f.items[0].lowerBound < best!.items[0].lowerBound { best = f }
        }
        return best
    }
    /// "bullet train", "bullet journal"
    private static let shots: Set<String> = ["train", "trains", "journal", "journals", "point", "points", "list", "lists", "hole", "holes", "wound", "wounds", "proof", "chess", "ant", "ants", "shell", "shells", "vest", "casing", "speed"]
    /// "fix auth", "we fix the bug", "I need to call the bank"
    private static func told(_ b: [String], _ r: Range<Int>) -> Bool {
        var i = r.lowerBound
        while i < r.upperBound - 1, ["i", "we", "you", "i'll", "we'll", "you'll", "let's", "please", "need", "have", "should", "must", "to", "will", "just"].contains(b[i]) { i += 1 }
        return doing.contains(b[i])
    }
    private static func happened(_ b: [String], _ r: Range<Int>) -> Bool {
        guard r.count >= 2, ["i", "we", "he", "she", "they", "you"].contains(b[r.lowerBound]) else { return false }
        let v = b[r.lowerBound + 1]
        return v.hasSuffix("ed") && v != "need" || past.contains(v)
    }
    private static let past: Set<String> = ["was", "were", "had", "did", "hadn't", "didn't", "wasn't", "weren't", "couldn't", "went", "came", "got", "saw", "took", "made", "left", "lost", "found", "felt", "fell", "ate", "drank", "slept", "woke", "ran", "met", "told", "said", "thought", "bought", "drove", "flew", "forgot", "broke", "sat", "stood", "kept", "gave", "sent", "wrote", "knew"]
    private static let announced: Set<String> = ["things", "points", "steps", "reasons", "tasks", "questions", "ideas", "options", "topics", "items", "goals", "issues", "problems", "bugs", "changes", "parts", "ways", "rules", "notes", "following", "priorities", "action", "choices", "scenarios", "requests", "concerns", "suggestions", "mistakes", "features", "wishes"]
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

    static let nouns: Set<String> = ["list", "checklist", "to-dos", "todos", "agenda", "groceries", "ingredients", "bullets"]
    /// Kinds of list that people say before they say what is on it.
    private static let kinds: Set<String> = ["grocery", "groceries", "shopping", "to-do", "todo", "do", "packing", "task", "tasks", "reading", "wish", "bucket", "bullet", "bulleted", "point", "numbered", "number", "checklist", "to-dos", "todos", "ingredients", "bullets"]
    private static let opening: Set<String> = ["okay", "ok", "so", "hey", "alright", "right", "well", "and", "now", "here's", "here", "is", "this", "it's", "for", "a", "an", "the", "my", "our", "your", "new", "today's", "tomorrow's", "make", "create", "start", "write", "need", "have", "got", "made", "wrote", "i", "we", "i've", "let's", "me", "let", "quick", "little", "short", "long", "weekly", "daily"]
    private static let tail: Set<String> = ["for", "today", "tomorrow", "tonight", "this", "of", "on"]
    /// What a list item never begins with.
    static let notAnItem: Set<String> = ["i", "i'm", "i've", "i'll", "i'd", "we", "we're", "we'll", "we've", "you", "you're", "he", "she", "they", "it", "it's", "its", "that", "that's", "which", "who", "whose", "where", "when", "while", "if", "but", "so", "because", "then", "or", "is", "are", "was", "were", "has", "had", "have", "will", "would", "can", "could", "should", "please", "thanks", "thank", "anyway", "okay", "ok", "yeah", "yes", "no", "not", "as", "since", "though", "although", "etc", "let", "let's", "there", "there's", "this", "these", "those", "how", "what", "why", "to", "in", "on", "at", "with", "for", "from", "by", "right", "too", "though", "however", "maybe", "hopefully", "just", "also",
                                                 "went", "bought", "came", "got", "made", "saw", "took", "did", "gave", "left", "found", "told", "said", "ran", "sent", "forgot", "wrote", "put", "lost", "kept", "began", "thought"]
    static let sentenceVerbs: Set<String> = ["is", "are", "was", "were", "am", "isn't", "aren't", "wasn't", "weren't"]
    /// "and" belongs to the thing itself.
    static let pairs: Set<String> = ["mac cheese", "macaroni cheese", "salt pepper", "butter jelly", "butter jam", "fish chips", "cookies cream", "half half", "gin tonic", "ham eggs", "bacon eggs", "chips salsa", "q a", "r d", "rock roll", "black white", "back forth", "wine cheese", "oil vinegar", "rice beans"]

    /// Headings that need no "list": "Tasks.", "Action items:", "Pros:".
    static let titles: Set<String> = ["tasks", "items", "points", "steps", "chores", "errands", "priorities", "goals", "ideas", "reminders", "reminder", "features", "agenda", "ingredients", "todo", "to-do", "requirements", "supplies", "topics", "deliverables", "pros", "cons", "attendees", "participants", "advantages", "disadvantages", "upsides", "downsides", "fixes", "bugs"]
    /// "Tasks. Fix the bug. Write tests.", "Action items. Sam to send the deck.", "Buy: eggs, butter, flour.", "Add these to the sprint: …", "Here's the list. Milk. Eggs."
    private static func titled(_ w: [String], _ b: [String]) -> Found? {
        var from = 0
        while from < w.count {
            guard let e = (from..<w.count).first(where: { stops(w[$0]) || w[$0].hasSuffix(":") }), e + 1 < w.count else { return nil }
            defer { from = e + 1 }
            guard e - from < 12, w[e].last == "." || w[e].last == ":" else { continue }
            let colon = w[e].hasSuffix(":")
            var f = from; while f < e, opening.contains(b[f]) || ["these", "are", "today", "next", "main", "action", "top", "that's"].contains(b[f]) { f += 1 }
            let t = titles.contains(b[f]) && (b[f] != "items" && b[f] != "points" && b[f] != "steps" || colon || f > 0 && ["action", "next"].contains(b[f - 1])) && !b[from..<f].contains(where: { ["i", "we", "i've", "need", "have", "got", "made", "wrote"].contains($0) })
                && (f == e || tail.contains(b[f + 1]) && e - f <= 5)
            let here = b[f] == "list" && f == e && f > from && ["here's", "here", "this", "that's", "is"].contains(b[f - 1]) == false && ["here's", "here", "this", "that's"].contains(b[from..<f].first { !["okay", "ok", "so", "and"].contains($0) } ?? "")
            // "Can you fix these: …"
            var v = from; while v < e, ["please", "okay", "ok", "so", "and", "also", "can", "could", "you", "then"].contains(b[v]) { v += 1 }
            let these = colon && (b[from...e].contains("these") || b[from...e].contains("following")), ask = colon && doing.contains(b[v]) && e - v <= 6 && !b[v...e].contains(where: ["it", "this", "that", "what"].contains)
            guard t || here || these || ask else { continue }
            let action = t || these || ask
            let sides = ["pros", "cons", "advantages", "disadvantages", "upsides", "downsides"].contains(b[f])
            guard let f = build(w, b, from, e + 1, least: colon || sides ? 2 : 3, long: action, clauses: these || sides), f.items.count >= 3 || t else { continue }
            return Found(head: from..<(e + 1), items: f.items, rest: f.rest, numbered: b[from...e].contains("steps") || b[from...e].contains("top"))
        }
        return nil
    }
    /// "For the dough you need 500 grams flour, 10 grams salt, and some water."
    private static func measured(_ w: [String], _ b: [String]) -> Found? {
        for v in b.indices where ["need", "needs", "buy", "add"].contains(b[v]) && v + 2 < w.count && !ends(w[v]) && Polish.isNumber(w[v + 1]) {
            let from = (0..<v).last { stops(w[$0]) }.map { $0 + 1 } ?? 0, stop = (v..<w.count).first { stops(w[$0]) } ?? w.count - 1
            guard v > from, w[stop].last != "?", !b[from..<v].contains(where: { ["he", "she", "they", "if", "when", "might", "would", "didn't", "don't", "only"].contains($0) }) else { continue }
            var parts: [Range<Int>] = [], a = v + 1
            for k in (v + 1)...stop where k == stop || ends(w[k]) { parts.append(a..<(k + 1)); a = k + 1 }
            // "We need two things, one laptop, one monitor."
            if let p = parts.first, announcing.contains(b[p.upperBound - 1]) { continue }
            guard parts.count >= 3, let items = things(parts, w, b, short: false), items.count >= 3, items.allSatisfy({ $0.count >= 2 && $0.count <= 6 }), items.filter({ Polish.isNumber(w[$0.lowerBound]) }).count >= 2,
                  items.allSatisfy({ Polish.isNumber(w[$0.lowerBound]) || ["a", "an", "some", "half", "the"].contains(b[$0.lowerBound]) || $0.count <= 3 }) else { continue }
            return Found(head: from..<(v + 1), items: items, rest: stop + 1, numbered: false)
        }
        return nil
    }

    private static func named(_ w: [String], _ b: [String]) -> Found? {
        let l = listed(w, b), t = titled(w, b)
        guard let l, let t else { return l ?? t }
        return t.items[0].lowerBound < l.items[0].lowerBound ? t : l
    }
    private static func listed(_ w: [String], _ b: [String]) -> Found? {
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
                // "My to-do list for today is laundry, dishes, …": the lead ends at the "is", that is for `Tidy`.
                if let e = mark, tail.contains(b[l + 1]), w[e].hasSuffix(","), b[(l + 1)..<e].contains(where: { ["is", "are", "includes"].contains($0) }) { continue }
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
    private static func build(_ w: [String], _ b: [String], _ from: Int, _ start: Int, least: Int, long: Bool = false, clauses: Bool = false) -> Found? {
        var items: [Range<Int>] = [], rest = start, i = start, start = start
        // Sentence by sentence: "Milk, eggs, bread." or "Milk. Eggs. Bread."
        while i < w.count {
            let stop = (i..<w.count).first { stops(w[$0]) } ?? w.count - 1
            var parts: [Range<Int>] = [], a = i
            for k in i...stop where k == stop || ends(w[k]) { parts.append(a..<(k + 1)); a = k + 1 }
            // "Grocery list, we need milk, we need eggs, and we need bread."
            let bare = parts.map { p -> Range<Int> in
                let s = b[p.lowerBound] == "and" && p.count > 1 ? p.lowerBound + 1 : p.lowerBound
                return need(b, w, s).flatMap { $0 < p.upperBound ? $0..<p.upperBound : nil } ?? p
            }
            if parts.count > 1, i == start || items.isEmpty, zip(parts, bare).dropFirst().allSatisfy({ $0 != $1 }) {
                if parts[0] == bare[0], need(b, w, from) == nil, let n = (from..<start).last(where: { ["i", "we"].contains(b[$0]) && need(b, w, $0) == start }), n > from { start = n }
                parts = bare
            }
            guard let good = things(parts, w, b, short: !long && (!items.isEmpty || parts.count == 1), clauses: clauses), !items.isEmpty || w[stop].last != "?" || !long else { break }
            items += good; i = stop + 1; rest = i
            if items.count >= 3, good.count > 1 { break }
        }
        guard let right = withoutCues(items, b) else { return nil }
        items = right
        guard items.count >= least, start > from else { return nil }
        // "Check the docs, the wiki" after "the list": more of the same sentence.
        if b[from] == "the", b[items[0].lowerBound] == "the" { return nil }
        let said = b[from..<start].filter { !["okay", "ok", "so", "a", "make", "create", "start", "new"].contains($0) }.joined(separator: " ")
        let command = ["bullet list", "bulleted list", "bullet point list", "bullet points", "bullets", "numbered list", "number list"].contains(said)
        let numbered = b[from..<start].contains { ["numbered", "number", "top", "ranking", "steps"].contains($0) }
        return Found(head: from..<start, items: items, rest: rest, numbered: numbered, command: command)
    }
    /// The things on the list, or nil when one of them is no thing at all.
    private static func things(_ parts: [Range<Int>], _ w: [String], _ b: [String], short: Bool, clauses: Bool = false) -> [Range<Int>]? {
        var out: [Range<Int>] = []
        for (k, p) in parts.enumerated() {
            var r = p
            let led = b[r.lowerBound] == "and" || b[r.lowerBound] == "plus"
            if led { r = r.dropFirst() }
            if let f = r.first, b[f] == "also" || b[f] == "then", led { r = r.dropFirst() }
            guard let f = r.first, r.count <= (short ? 5 : 8), cues.contains(b[f]) && r.count == 1 || !notAnItem.contains(b[f]) || r.count > 1 && !ends(w[f]) && (b[f] == "no" || clauses && subjects.contains(b[f])), clauses || !b[r].contains(where: sentenceVerbs.contains) else { return nil }
            // "See you tomorrow." ends the list, and "eggs and bread and also some jam please" is no thing.
            if r.count > 1, b[f] == "see" && b[f + 1] == "you" || ["talk", "speak"].contains(b[f]) && ["soon", "later"].contains(b[f + 1]) { return nil }
            if ["bye", "cheers", "goodbye", "done"].contains(b[f]) || r.count == 1 && (titles.contains(b[f]) || nouns.contains(b[f])), parts.count == 1 { return nil }
            if b[r].filter({ $0 == "and" }).count > 1 { return nil }
            // "smoked salmon" is a thing, "called Bob" and "walked to the shop" are what somebody did.
            if b[f].hasSuffix("ed"), b[f].count > 4, r.count > 2 || (r.count == 2 && w[f + 1].first?.isUppercase == true) { return nil }
            // "eggs and bread" at the end are two, "mac and cheese" is one.
            if k == parts.count - 1, !led, parts.count > 1, let m = r.first(where: { b[$0] == "and" }), m > r.lowerBound, m < r.upperBound - 1, m - r.lowerBound <= 3, r.upperBound - m - 1 <= (["a", "an", "the", "some"].contains(b[m + 1]) ? 5 : 3),
               !pairs.contains(b[m - 1] + " " + b[m + 1]) {
                out += [r.lowerBound..<m, (m + 1)..<r.upperBound]
            } else { out.append(r) }
        }
        return out
    }
}
