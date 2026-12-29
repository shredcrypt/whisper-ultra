import Foundation

extension Tidy {
    // MARK: Lists

    private static let counts: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    private static let counted: Set<String> = ["room", "floor", "flat", "gate", "page", "pitch", "class", "number", "past", "to", "at", "quarter", "is", "now", "platform", "step", "table", "of", "by"]

    /// The text with its spoken list written as one, or nil when there is none in it.
    func list(_ words: [Word]) -> String? {
        guard words.count >= 6, !words.contains(where: { $0.text.contains("\n") }), let m = marks(words.map(\.text)), let begins = m.firstIndex(of: .begins) else { return nil }
        let w = words.map(\.text), b = w.map(Polish.bare)
        // The things on it, up to where something else begins.
        var items: [Range<Int>] = [], i = begins, a = begins, counted = false, straight: Set<Int> = [], short: Set<Int> = []
        while i < w.count, m[i] == .begins {
            var e = i + 1; while e < w.count, m[e] == .inside { e += 1 }
            items.append(i..<e)
            var n = e; while n < w.count, m[n] == .goes { n += 1 }
            // "it moves to room eight two it starts at quarter past three": the "eight" and the "three" belong to what was said.
            let said = (e..<n).filter { Self.counts.contains(b[$0]) }
            if let v = said.first, said.count > 1 || Self.counted.contains(b[e - 1]), v == e {
                items[items.count - 1] = i..<(said.count > 1 ? said.last! : v + 1); counted = true
                if said.count == 1 { break }
            }
            guard n < w.count, m[n] == .begins, b[e..<n].allSatisfy(Self.links.contains) else { break }
            if e == n, w[e - 1].last?.isLetter == true { straight.insert(n) }
            counted = counted || b[e..<n].contains { ["second", "secondly", "two", "third", "three"].contains($0) }
            // "one we leave early two we avoid the motorway": both or neither.
            if n > e, ["we", "i", "you"].contains(b[n - 1]), b[a] == b[n - 1] { short.insert(n) }
            i = n
        }
        items = items.map { short.contains($0.lowerBound) ? ($0.lowerBound - 1)..<$0.upperBound : $0 }
        // "first the battery drains fast and second the screen flickers when it's humid": only what is counted begins a new one. "check the pool pump": one thing to do.
        for k in items.indices.dropFirst().reversed() where straight.contains(items[k].lowerBound) {
            let x = items[k - 1], y = items[k].lowerBound
            // "read the whole safety | sheet and …", "look at the new | sign up form"
            let part = !counted && x.count > 1 && (items[k].count == 1 && x.count > 2 || Self.small.contains(b[y - 1]) || y > 1 && Self.small.contains(b[y - 2]) && Kinds.of(["it", "is", w[y - 1]])[2] == .adjective)
            // "walk past the whole market | stall like you own it"
            let one = !counted && x.count > 3 && y > 2 && !Polish.isFunctionWord(b[y - 1]) && (Self.small.contains(b[y - 2]) || Self.small.contains(b[y - 3])) && items[k].count > 1 && ["like", "as", "with", "from", "until", "before", "and", "again"].contains(b[y + 1]) && Kinds.isThing(b[y])
            if part || one || counted || x.count > 2 && Kinds.isDoing(b[x.lowerBound]) && !Kinds.isDoing(b[y]) && !Polish.isNumber(b[y]) && !Self.small.contains(b[y]) { items[k - 1] = x.lowerBound..<items[k].upperBound; items.remove(at: k) }
        }
        // "plasters, vitamins, throat lozenges": every pause was heard, so the last two words are one thing.
        if !counted, items.count > 2, let k = items.indices.dropFirst().first(where: { straight.contains(items[$0].lowerBound) }), items.indices.dropFirst().filter({ straight.contains(items[$0].lowerBound) }).count == 1,
           items.indices.dropFirst().filter({ ",;".contains(w[items[$0].lowerBound - 1].last ?? " ") || Self.links.contains(b[items[$0].lowerBound - 1]) }).count == items.count - 2, w[items[1].lowerBound - 1].last == "," || k == 1 && w[items[2].lowerBound - 1].last == ",", !Kinds.isDoing(b[items[k].lowerBound]) || items[k].count == 1, items[k - 1].count + items[k].count < 5,
           !(Lists.food.contains(b[items[k].lowerBound - 1]) && Lists.food.contains(b[items[k].lowerBound])) { items[k - 1] = items[k - 1].lowerBound..<items[k].upperBound; items.remove(at: k) }
        // "Things I need from the pharmacy: plasters, | nasal spray, | vitamin D": what stands right behind the colon is the first.
        if items.count > 1, a > 2, w[a - 1].last == ",", let c = (max(0, a - 6)..<(a - 1)).last(where: { ",.:;?!".contains(w[$0].last ?? " ") }), w[c].last == ":" { items.insert((c + 1)..<a, at: 0); a = c + 1 }
        for k in items.indices.dropFirst().reversed() where items[k - 1].count == 1 && items[k].count == 1 && items[k - 1].upperBound == items[k].lowerBound && Lists.doubles.contains(b[items[k - 1].lowerBound] + " " + b[items[k].lowerBound]) { items[k - 1] = items[k - 1].lowerBound..<items[k].upperBound; items.remove(at: k) }
        // "we need two things, one laptop, one monitor", "three things I love about her she's kind": that still leads to the list.
        var promised: Int?
        if items.count > 1 {
            let r = items[0], count = ["two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "2": 2, "3": 3, "4": 4, "5": 5, "6": 6][b[r.lowerBound]]
            if r.count == 2, let count, count == items.count - 1, Lists.announcing.contains(b[r.lowerBound + 1]) { items.removeFirst(); a = items[0].lowerBound; promised = count }
            else if r.count == 1, straight.contains(items[1].lowerBound), ["her", "him", "them", "it", "you", "this", "that", "us", "me"].contains(b[r.lowerBound]) { items.removeFirst(); a = items[0].lowerBound }
        }
        // "check the pump it's making that noise again" is told, not listed.
        if !counted, items.contains(where: { Kinds.isDoing(b[$0.lowerBound]) }), items.contains(where: { straight.contains($0.lowerBound) && Self.subjects.contains(b[$0.lowerBound].split(whereSeparator: { "'’".contains($0) }).first.map(String.init) ?? "") }) { return nil }
        // "whisk olive oil and lemon juice, add a spoon of mustard, …": where no pause was heard, it is the same thing going on.
        // "ice, cups": two things.
        for k in items.indices.reversed() where items.count > 1 {
            let r = items[k], cut = r.dropLast().filter { w[$0].last == "," }
            guard let c = cut.first, r.count <= 3, cut.count == 1, !b[r].contains(where: { Polish.isFunctionWord($0) || Polish.isPlan($0) }) else { continue }
            items[k] = r.lowerBound..<(c + 1); items.insert((c + 1)..<r.upperBound, at: k + 1)
        }
        if items.count > 3, items.dropLast().filter({ ",.;".contains(w[$0.upperBound - 1].last ?? " ") }).count * 2 >= items.count - 1 {
            var k = 0
            while k < items.count - 2 { if ",.;:".contains(w[items[k].upperBound - 1].last ?? " ") || Self.small.contains(b[items[k + 1].lowerBound]) { k += 1 } else { items[k] = items[k].lowerBound..<items[k + 1].upperBound; items.remove(at: k + 1) } }
        }
        // "It's cheap, it's close, it's quiet and it's clean" are four.
        if items.count >= 2, let l = items.last, let k = l.dropFirst().dropLast().last(where: { b[$0] == "and" }), items.allSatisfy({ b[$0.lowerBound] == b[k + 1] }), l.upperBound - k > 2 { items[items.count - 1] = l.lowerBound..<k; items.append((k + 1)..<l.upperBound) }
        var taken: Int?
        // "tofu, sorry, tempeh"
        guard let right = Lists.withoutCues(items, b) else { return nil }
        // "Start with the hard questions, then the easy ones." is one thing to do.
        if right.contains(where: { ["with", "the", "a", "an", "of", "my", "your", "our", "and", "to"].contains(b[$0.upperBound - 1]) }) { return nil }
        // "be my worst critic, like somebody who hates me, and rip it apart" is one sentence.
        if right.contains(where: { b[$0.lowerBound] == "like" && $0.count > 2 }) { return nil }
        // "I need, like, three more volunteers for the book sale, preferably people who …" goes on about the same thing.
        if right.contains(where: { r in ["preferably", "ideally", "especially", "particularly", "hopefully"].contains(b[r.lowerBound]) || r.count == 1 && ["like", "basically", "maybe", "um", "uh"].contains(b[r.lowerBound]) }) { return nil }
        items = right
        // "…, and clean the oven. Scratch the lamps." read as one thing more
        while items.count > 3, let l = items.last, ".?!".contains(w[l.lowerBound - 1].last ?? " "), let x = Lists.named(by: l.lowerBound, w, b, Array(items.dropLast()), numbered: counted), x.end == l.upperBound, x.instead == nil { items.removeLast(); items.remove(at: x.item); taken = l.upperBound }
        guard items.count >= (taken == nil && promised != 2 && !(counted && b[max(0, a - 6)..<a].contains("two")) ? 3 : 2), let end = taken ?? items.last?.upperBound else { return nil }
        // "Can you send me the invoice, the receipt, and the contract?" is a question.
        if w[end - 1].last == "?" { return nil }
        // "I have to go, so lock the door, …": what follows the "so" is said to somebody, not on the list.
        if !counted, items.contains(where: { r in r.contains { ["so", "but", "otherwise"].contains(b[$0]) && $0 > a && (w[$0 - 1].last == "," || $0 == r.upperBound - 1) } }) || !counted && items.dropFirst().contains(where: { ["so", "but", "otherwise"].contains(b[$0.lowerBound - 1]) }) { return nil }
        // In front of it: whole sentences, then the one that leads to the list.
        var lead = a; while lead > 0, m[lead - 1] == .goes, Self.links.contains(b[lead - 1]) { lead -= 1 }
        guard lead >= 1 else { return nil }
        let from = (0..<lead - 1).last { Lists.stops(w[$0]) }.map { $0 + 1 } ?? 0
        guard lead - from >= 2 || from > 0, w[lead - 1].last != "?" else { return nil }
        // "a list of fruits, …", "the list for the trip, …" are sentences; "I'm looking for …" leads to a list.
        if ["of", "the", "a", "an", "and"].contains(b[lead - 1]) || (b[lead - 1] == "for" && !b[from..<lead].contains { ["looking", "asking", "shopping"].contains($0) }) { return nil }
        // "The recipe needs flour, sugar, eggs, …": what stands right behind the "needs" is on the list too.
        if promised == nil, w[lead - 1].last == ",", !Lists.announcing.contains(b[lead - 1]), let v = (max(from, lead - 9)..<(lead - 1)).last(where: { ["buy", "get", "need", "needs", "bring", "pack", "order", "includes", "include"].contains(b[$0]) || ["is", "are"].contains(b[$0]) && !Set(b[from..<$0]).isDisjoint(with: ["list", "tasks", "groceries", "goals", "ingredients"]) }), v > from, !b[(v + 1)..<lead].contains(where: { Polish.isPlan($0) && !Polish.isNumber($0) || ["this", "that", "these", "those", "following", "it", "as", "to", "for", "from", "if", "when", "then", "you", "i", "we"].contains($0) }) {
            var more: [Range<Int>] = [], s = v + 1
            for k in (v + 1)..<lead where w[k].last == "," { more.append(s..<(k + 1)); s = k + 1 }
            // "Our goals are simple, sleep, eat, and swim."
            if ["is", "are"].contains(b[v]), more.first?.count == 1, Kinds.of(["it", "is", b[v + 1]])[2] == .adjective { return nil }
            if more.allSatisfy({ $0.count <= 3 }) { items.insert(contentsOf: more, at: 0); lead = v + 1 }
        }
        // "a list of fruits, …" and "the to-do list feature, …" too.
        if b[lead - 1] == "list" || b[from..<lead].suffix(4).contains("list") && b[from..<lead].suffix(3).contains("of") { return nil }
        // "Can you buy milk, eggs, and bread on the way home?" stays a sentence. After "to" it belongs to the last thing: "- Buy a gift before Friday".
        var rest = end
        var head = Array(w[from..<lead])
        if !counted, Self.parting(b, head: from..<lead, items) { return nil }
        // "Can you add these to the list? Milk, eggs, …"
        if from > 0, lead - from <= 2, w[lead - 1].last == ",", !Set(b[..<from].suffix(9)).isDisjoint(with: ["these", "following"]) { items.insert(from..<lead, at: 0); head = [] }
        if !".?!".contains(w[end - 1].last ?? " "), end < w.count {
            let stop = (end..<w.count).first { ".?!".contains(w[$0].last ?? " ") } ?? w.count - 1
            guard stop - end < 7, Self.tails.contains(b[end]), b[lead - 1] == "to", w[stop].last != "?" else { return nil }
            items[items.count - 1] = items.last!.lowerBound..<(stop + 1); rest = stop + 1
        }
        guard head.isEmpty || Self.leads(w, b, from, lead, items, counted: counted) else { return nil }
        // "Scratch the bank."
        while let x = Lists.named(by: rest, w, b, items, numbered: counted), items.count > 1 { if let y = x.instead { items[x.item] = y } else { items.remove(at: x.item) }; rest = x.end }
        var out = from > 0 ? w[..<from].joined(separator: " ") + (head.isEmpty ? "" : "\n\n") : ""
        var h = head.joined(separator: " "); while let l = h.last, ",;.—–?! ".contains(l) { h.removeLast() }
        if !head.isEmpty { out += Polish.capitalised(h) + (h.hasSuffix(":") ? "" : ":") }
        // "bread, milk, and maybe some wine": the "maybe" is part of what was said.
        for k in items.indices.dropFirst() where b[items[k].lowerBound - 1] == "maybe" { items[k] = (items[k].lowerBound - 1)..<items[k].upperBound }
        for (k, r) in items.enumerated() { out += "\n" + (counted ? "\(k + 1). " : "- ") + Lists.item(Array(w[r]), full: false) }
        if rest < w.count { let r = Array(words[rest...]); out += "\n\n" + (list(r) ?? Polish.capitalised(r.map(\.text).joined(separator: " "))) }
        return out
    }

    /// "I have to go, love you, miss you and see you soon.", "I have to work late, don't wait up, eat without me and go to bed.": what I have to do is over after the first of them.
    private static func parting(_ b: [String], head: Range<Int>, _ items: [Range<Int>]) -> Bool {
        let h = b[head]; guard h.last == "to" || h.last == "must" || h.last == "should", let who = h.last(where: { ["i", "we", "you", "they", "he", "she"].contains($0) }), who == "i" || who == "we" else { return false }
        if who == "i", items.contains(where: { b[$0].contains("you") }), !h.contains("you") { return true }      // "I need to call you back, finish this and go."
        return items.dropFirst().contains { r in
            let x = Array(b[r]), two = x.prefix(2).joined(separator: " ")
            return ["don't", "thanks", "sorry", "bye", "goodbye", "love", "miss"].contains(x[0]) && (x.count < 2 || x[0] == "don't" || ["you", "for", "again", "so", "to"].contains(x[1])) || x.contains("me")
                || ["do not", "see you", "talk soon", "thank you", "take care", "sleep well", "sleep tight", "drive safe", "drive safely", "stay safe", "have fun", "be good", "be safe", "good luck", "good night", "speak soon"].contains(two)
        }
    }

    /// Do these words lead to a list? "I need to", "For the trip we need", "My goals are" do. "If it rains, we'll", "I want to", "Everything I need is here" begin a sentence,
    /// and a sentence broken into lines is worse than a list left in one.
    private static func leads(_ w: [String], _ b: [String], _ from: Int, _ lead: Int, _ items: [Range<Int>], counted: Bool) -> Bool {
        let h = Array(b[from..<lead].drop { ["okay", "ok", "so", "and", "also", "hey", "well", "alright", "right", "now"].contains($0) })
        guard let l = h.last, let first = h.first else { return true }
        // "We need to talk: the kids, the house, and the money are all a mess.": the last one is the end of a sentence.
        func says(_ r: Range<Int>) -> Bool { b[r].contains { ["is", "are", "was", "were", "am"].contains($0) } }
        if w[lead - 1].last == ":" { return !(items.last.map(says) ?? false) || items.dropLast().contains(where: says) }
        // "The first tip is …" is the first one already.
        if h.count < 6, h.starts(with: ["the", "first"]) || first == "first" { return false }
        let count = h.contains(where: Polish.isNumber) || h.contains { ["these", "following", "few", "several", "some"].contains($0) }
        if count, h.suffix(4).contains(where: ["things", "problems", "reasons", "steps", "tasks", "points", "questions", "ideas", "options", "topics", "goals", "issues", "bugs", "changes", "ways", "these", "following"].contains) { return true }
        if ["if", "when", "whenever", "unless", "because", "while", "once", "everything", "all", "what", "anything", "things", "he", "she", "they", "it", "nobody", "everyone"].contains(first) { return false }
        if h.contains(where: ["if", "want", "wanted", "wish", "love", "hope", "dream", "he", "she", "they", "used", "don't", "didn't", "never", "always"].contains) && !(h.suffix(3).elementsEqual(["want", "you", "to"]) || h.contains("forget")) { return false }
        // Something to do, with something it is done to: "call the bank", not "eat, rest, and call me later".
        let thin = items.filter { r in r.count == 1 || r.count == 2 && ["up", "down", "in", "out", "off", "on", "back", "home", "well", "hard", "more", "less", "better", "early", "late", "together", "again", "fun", "away", "now", "later", "me", "us", "it", "fast", "slowly"].contains(b[r.lowerBound + 1]) }.count
        // "call Nora, ask her about the keys, and then decide": one thing after the other, told in a sentence.
        let back = items.count == 3 && items.dropFirst().contains { r in r.contains { ["her", "him", "them", "it"].contains(b[$0]) } }
        let work = thin <= (items.count > 4 ? 2 : 1) && !back
        if l == "to", h.count > 1 { return work && ["need", "have", "got", "me", "you", "remember", "forget", "needs", "has", "supposed"].contains(h[h.count - 2]) }
        // "The tagline should read less noise, more music, and …", "Can you open the page and move the field, then make sure …": sentences.
        if ["should", "must"].contains(l), !h.contains(where: { ["i", "we", "you", "please"].contains($0) }) { return false }
        if l == "you", h.count < 5, h.contains(where: { ["can", "could", "would", "will"].contains($0) }) { return false }
        if ["should", "must", "please", "you"].contains(l) { return work }
        if first == "to", w[lead - 1].last == "," { return thin < 2 }            // "To make the dressing, …"
        if counted { return true }
        if ["is", "are", "include", "includes"].contains(l) { return h.contains { ["list", "agenda", "tasks", "goals", "to-dos", "todos", "ingredients", "groceries", "chores", "errands", "steps", "priorities", "topics", "deliverables"].contains($0) } }
        // Things: what is bought and packed, not love, light, and money, and not Tom and the kids.
        let feelings = items.filter { r in r.contains { Self.feelings.contains(b[$0]) } }.count
        let people = items.contains { r in w[r.lowerBound].first?.isUppercase == true && r.lowerBound > from && b[r.lowerBound].count > 1 && w[r.lowerBound].dropFirst().contains(where: \.isLowercase) || r.contains { ["wife", "husband", "me", "him", "her", "us", "you"].contains(b[$0]) } }
        if feelings * 2 >= items.count || people { return false }
        if ["buy", "pack", "order", "grab", "purchase"].contains(l) || h.suffix(2).elementsEqual(["pick", "up"]) { return true }
        guard ["need", "needs", "bring", "get", "take", "require", "requires", "have", "for"].contains(l) else { return false }
        let place = b[max(0, from - 12)..<lead].contains { ["store", "shop", "supermarket", "market", "shopping", "groceries", "grocery", "recipe"].contains($0) }
        let purpose = h.indices.dropLast().contains { h[$0] == "for" && ["the", "our", "my", "this", "tomorrow", "today", "tonight", "dinner", "lunch", "breakfast"].contains(h[$0 + 1]) }
        return place || purpose || items.contains { Polish.isNumber(w[$0.lowerBound]) } || items.count > 4
            // "a box of tea", "a bag of …": that is shopping.
            || items.contains { r in r.count > 3 && b[r.lowerBound + 2] == "of" && ["bag", "bottle", "box", "bunch", "can", "carton", "dozen", "gallon", "half", "jar", "kilo", "litre", "liter", "loaf", "pack", "packet", "pint", "pound", "quart", "quarter", "tin", "tub"].contains(b[r.lowerBound + 1]) }
    }
    private static let feelings: Set<String> = Set("love light trust honesty time patience sleep rest peace hope faith luck courage energy focus help silence quiet money respect care speed kindness support attention space freedom sun rain sunshine air oxygen heat hug hugs holiday vacation break fun joy discipline motivation confidence".split(separator: " ").map(String.init))
}
