import Foundation

/// What is said about a list once it is finished: "Oh, and call the printer.", "Also add parmesan.", "Scratch the glue, we have some.", "Remove the last one."
extension Lists {
    private static func words(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let leading = words("oh okay ok wait actually hmm sorry yeah also and plus no um uh right well")
    private static let more = words("and also plus")
    /// "And thanks for the help.", "And then we'll see.": no thing for a list.
    private static let talk = words("thanks thank cheers then now so please that's that this it's it i'm i'll i we you he she they let's let hopefully maybe yes yeah no not love see bye sorry good great happy merry welcome if when because but what who how why where which there here never always just only ask tell all everything nothing done finally lastly first second regards best kind talk")
    private static let taking: [[String]] = ["take off", "take out", "cross off", "cross out", "scratch", "remove", "delete", "drop", "skip", "forget the", "forget about", "we don't need", "i don't need", "no need for", "leave out"].map { $0.split(separator: " ").map(String.init) }

    /// `t` is a text with a list in it. What the next sentence adds is put on the list, and what it takes back is taken off.
    static func after(_ t: String) -> String {
        var t = t
        for _ in 0..<6 { guard let next = changed(t) else { break }; t = next }
        return t
    }
    private static func isItem(_ l: String) -> Bool { l.hasPrefix("- ") || l.firstMatch(of: #/^\d{1,2}\. /#) != nil }
    private static func thing(_ l: String) -> String { l.hasPrefix("- ") ? String(l.dropFirst(2)) : String(l.drop { $0 != " " }.dropFirst()) }

    private static func changed(_ t: String) -> String? {
        var parts = t.components(separatedBy: "\n\n")
        guard let k = parts.indices.dropLast().first(where: { k in let l = parts[k].split(separator: "\n").map(String.init); return l.count > 1 && isItem(l[l.count - 1]) && isItem(l[l.count - 2]) && !parts[k + 1].contains("\n") }) else {
            // "Oh, and add limes" that is on the list already
            guard let k = parts.indices.first(where: { parts[$0].contains("\n- Add ") }) else { return nil }
            var l = parts[k].split(separator: "\n").map(String.init)
            let at = l.indices.filter { l[$0].hasPrefix("- Add ") }, rest = l.indices.filter { isItem(l[$0]) && !at.contains($0) }
            guard at.count == 1, at[0] == l.count - 1, rest.count > 1, !rest.contains(where: { chore(thing(l[$0])) }) else { return nil }
            l[at[0]] = "- " + Polish.capitalised(String(l[at[0]].dropFirst(6))); parts[k] = l.joined(separator: "\n")
            return parts.joined(separator: "\n\n")
        }
        var lines = parts[k].split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let at = lines.indices.filter { isItem(lines[$0]) }, items = at.map { thing(lines[$0]) }
        let w = parts[k + 1].split(separator: " ").map(String.init)
        // Whole sentences as items: that is a text with numbers, not a list of things.
        guard let end = w.firstIndex(where: { stops($0) }) ?? (w.count < 6 ? w.count - 1 : nil), end < 14, w[end].last != "?", items.allSatisfy({ $0.count < 70 }) else { return nil }
        let b = w.map(Polish.bare)
        var i = 0; while i < end, leading.contains(b[i]) { i += 1 }
        let said = Set(b[..<i])
        func rest() { let r = Array(w[(end + 1)...]); if r.isEmpty { parts.remove(at: k + 1) } else { parts[k + 1] = Polish.capitalised(r.joined(separator: " ")) } }
        // Taken back
        if let cue = taking.filter({ i + $0.count <= end && b[i..<(i + $0.count)].elementsEqual($0) }).max(by: { $0.count < $1.count }) {
            var a = i + cue.count, z = (a..<end).first(where: { ends(w[$0]) }) ?? end
            // A reason may follow: "Scratch the glue, we have some."
            guard z == end || ["we", "i", "he", "she", "they", "it", "it's", "we've", "i've", "that's", "you"].contains(b[z + 1]) else { return nil }
            while a < z, ["the", "a", "an", "some", "that", "my", "our"].contains(b[a]) { a += 1 }
            for x in [["from", "the", "list"], ["off", "the", "list"], ["please"], ["again"], ["then"], ["off"], ["out"]] where z - a >= x.count && b[(z - x.count + 1)...z].elementsEqual(x) { z -= x.count }
            let what = Array(b[a...z])
            func core(_ s: String) -> [String] { s.split(separator: " ").map { Polish.bare(String($0)) }.drop { ["the", "a", "an", "some", "my", "our"].contains($0) }.map { $0 } }
            var hits: [Int] = []
            if [["last", "one"], ["last", "item"], ["last", "point"], ["last", "thing"]].contains(what) { hits = [items.count - 1] }
            else { hits = items.indices.filter { let c = core(items[$0]); return c == what || c.count == 1 && what.count == 1 && (c[0] + "s" == what[0] || c[0] == what[0] + "s") } }
            guard hits.count == 1, items.count > 1 else { return nil }
            lines.remove(at: at[hits[0]])
            var n = 0
            if parts[k].contains("\n1. ") || parts[k].hasPrefix("1. ") { for j in lines.indices where isItem(lines[j]) { n += 1; lines[j] = "\(n). " + thing(lines[j]) } }
            parts[k] = lines.joined(separator: "\n"); rest()
            return parts.joined(separator: "\n\n")
        }
        // Added
        var added = false
        if ["add", "put"].contains(b[i]), i < end { added = true; i += 1 }
        guard i <= end else { return nil }
        var z = end
        for x in [["to", "the", "list"], ["to", "that"], ["on", "the", "list"], ["as", "well"], ["too"], ["please"]] where z - i >= x.count && b[(z - x.count + 1)...z].elementsEqual(x) { z -= x.count }
        let what = Array(b[i...z]), chores = items.filter(chore).count * 2 > items.count
        // "Shopping list: ham, cheese. Actually no ham. | Mustard."
        let head = Set((parts[k].hasPrefix("- ") ? "" : String(lines[0])).split(separator: " ").map { Polish.bare(String($0)) })
        let alone = i == 0 && !chores && what.count <= 3 && w[end].last == "." && !head.isDisjoint(with: ["shopping", "grocery", "groceries", "buy", "need", "packing", "pack"]) && what.allSatisfy { !Polish.isFunctionWord($0) && !Polish.isPlan($0) } && Kinds.isThing(what.last!)
        guard added || alone || !said.isDisjoint(with: more), (1...6).contains(what.count), !w[i..<z].contains(where: { $0.last.map { ".:;".contains($0) } ?? false }),
              added && !["a", "that", "this", "it", "more"].contains(what.last!) || !talk.contains(what[0]), !what.contains(where: { sentenceVerbs.contains($0) || subjects.contains($0) || $0.hasSuffix("n't") }) else { return nil }
        if chores {
            guard isChore(what[0]) || added, !what.contains(where: { ["if", "when", "because", "unless"].contains($0) }) else { return nil }
            if added, !isChore(what[0]) { i -= 1 }
        } else {
            // A thing: "oat milk", "two cans of beans".
            guard what.allSatisfy({ !Polish.isFunctionWord($0) || ["a", "an", "some", "the", "of", "and", "my", "our"].contains($0) }), added || !Kinds.isDoing(what[0]) || Kinds.isThing(what[0]) else { return nil }
            // "I need to buy a drill and some paint. Also call the painter.": something else to do.
            if !added, what.count > 2, Kinds.isDoing(what[0]), ["the", "a", "an", "my", "our"].contains(what[1]) { return nil }
        }
        var new = Array(w[i...z]); while let l = new[new.count - 1].last, ",.!;:".contains(l), new[new.count - 1].count > 1 { new[new.count - 1].removeLast() }
        guard !items.contains(where: { $0.lowercased() == new.joined(separator: " ").lowercased() }) else { return nil }
        let l = lines[at.last!]
        lines.insert((l.hasPrefix("- ") ? "- " : "\(at.count + 1). ") + Polish.capitalised(new.joined(separator: " ")) + (l.last == "." ? "." : ""), at: at.last! + 1)
        parts[k] = lines.joined(separator: "\n"); rest()
        return parts.joined(separator: "\n\n")
    }
    private static func chore(_ s: String) -> Bool { s.split(separator: " ").first.map { isChore(Polish.bare(String($0))) } ?? false }
}
