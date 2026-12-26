import Foundation

/// Turns "this is what I meant" into spelling rules. It only takes over what is safe: a rule that would change
/// something else that was heard correctly is not made.
public enum Learning {
    /// What one correction put into the dictionary, so that it can be taken out again.
    public struct Learned: Codable, Equatable, Sendable {
        public var term: String, aliases: [String], isNew: Bool
        public init(term: String, aliases: [String], isNew: Bool) { self.term = term; self.aliases = aliases; self.isNew = isNew }
    }
    public struct Lesson: Equatable, Sendable {
        public var entries: [DictionaryEntry] = []
        public var full = ""                        // the whole sentence as it was meant
        public init() {}
    }
    /// A stretch of words that differs, with the words left and right of it.
    struct Change: Equatable { var heard: [String], meant: [String], before: String?, after: String?, at = 0 }     // `at`: its first heard word

    /// `edit`: it was changed in the other app, not typed into the history. That can also mean another person was meant after all, so a
    /// real name that was left standing in an older recording ("Marianna") is not replaced because of it; the new name is learned all the same.
    public static func lesson(_ note: VoiceNote, meant: String, others: [VoiceNote], settings: Settings, edit: Edit? = nil) -> Lesson {
        let heardText = note.heardWords.map(\.text).joined(separator: " ")
        var out = edit?.swaps.isEmpty == true ? Lesson() : lesson(note, meant: edit.flatMap { put($0.swaps, into: heardText) } ?? meant, others: others, settings: settings, real: Set((edit?.swaps ?? []).filter(\.known).map { Polish.key($0.heard) }), coined: Set((edit?.swaps ?? []).filter(\.coined).map { Polish.key($0.meant) }), edited: edit != nil)
        for w in edit?.words ?? [] where !out.entries.contains(where: { $0.id == w.lowercased() }) {
            if let e = safe(DictionaryEntry(term: w), unlessSeenBefore: true, repeated: false, note: note, full: out.full.isEmpty ? heardText : out.full, past: others.filter { $0.id != note.id }, settings: settings, plus: out.entries) { out.entries.append(e) }
        }
        return out
    }
    private static func lesson(_ note: VoiceNote, meant: String, others: [VoiceNote], settings: Settings, real: Set<String>, coined: Set<String>, edited: Bool) -> Lesson {
        var out = Lesson()
        let heard = ContextPolish.tokenizeWords(note.heardWords.map(\.text).joined(separator: " "))
        let wanted = ContextPolish.tokenizeWords(meant)
        out.full = meant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty, !wanted.isEmpty, heard.count <= 600, wanted.count <= 600 else { return out }

        // Only the wrong bit was typed ("Pamance"): find where it belongs.
        var target = wanted, part: Range<Int>?
        if heard.count >= 4, wanted.count * 10 < heard.count * 6 {
            guard let r = place(wanted, in: heard) else { return out }
            part = r
            target = Array(heard[..<r.lowerBound]) + wanted + heard[r.upperBound...]
            out.full = target.joined(separator: " ")
        }
        // The word list knows English only, so in any other language the pair is kept for later and nothing is guessed.
        guard Polish.isEnglish(target, language: note.language) else {
            let said = note.heardWords.map(\.text).joined()
            // Chinese has no spaces: "王小明" typed on its own belongs to the place in the sentence that sounds like it.
            if part == nil, let whole = Chinese.whole(meant, in: said) { out.full = whole }
            let past = others.filter { $0.id != note.id }
            if part == nil { for e in Chinese.lesson(heard: said, meant: out.full, past: past) {
                // Only a rule that does what it says: another one may already use the same misheard word.
                guard let good = safe(e, unlessSeenBefore: false, repeated: false, note: note, full: out.full, past: past, settings: settings, plus: out.entries) else { continue }
                var s = settings; _ = s.mergeDictionary(out.entries + [good])
                if Polish.text(Polish(settings: s).run(note.heardWords)).contains(good.term) { out.entries.append(good) }
            } }
            return out
        }

        let written = " " + ContextPolish.tokenizeWords(note.text).joined(separator: " ") + " "
        let found = part.map { r in [Change(heard: Array(heard[r]), meant: wanted, before: r.lowerBound > 0 ? heard[r.lowerBound - 1] : nil, after: r.upperBound < heard.count ? heard[r.upperBound] : nil)].flatMap { shrink($0) } }
            ?? changes(heard, target)
        // Far more changed than stayed: that is a new sentence, not a correction.
        let changed = found.reduce(0) { $0 + max($1.heard.count, $1.meant.count) }
        guard part != nil || heard.count < 3 || changed * 2 <= max(heard.count, target.count) + 1 else { return out }

        let past = others.filter { $0.id != note.id }
        let pastChanges = past.filter { $0.meant != nil }.map { n in
            changes(ContextPolish.tokenizeWords(n.heardWords.map(\.text).joined(separator: " ")), ContextPolish.tokenizeWords(n.full ?? n.meant ?? ""))
        }
        for c in found {
            guard let e = entry(c, startsSentence: target.first == c.meant.first, coined: coined.contains(Polish.key(c.meant.joined())), pastChanges + [found.filter { $0 != c }]),
                  !written.contains(" " + e.entry.term + " ") || !e.entry.aliases.isEmpty else { continue }
            if written.contains(" " + e.entry.term + " ") { continue }          // it already comes out right
            func check(_ x: DictionaryEntry) -> DictionaryEntry? { safe(x, unlessSeenBefore: e.risky || x.aliases.contains { real.contains(Polish.key($0)) }, repeated: e.repeated, note: note, full: out.full, past: past, settings: settings, plus: out.entries) }
            if let good = check(e.entry) ?? (edited && !e.entry.term.contains(" ") ? check(DictionaryEntry(term: e.entry.term)) : nil) { out.entries.append(good) }
        }
        return out
    }

    // MARK: Where the words differ

    /// Words that stayed the same line up; each stretch between them is one change.
    static func changes(_ a: [String], _ b: [String], whole: Bool = false) -> [Change] {      // `whole`: with the ordinary words at the edges
        let ka = a.map(Polish.key), kb = b.map(Polish.key), n = a.count, m = b.count
        guard n > 0, m > 0 else { return [] }
        var d = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { d[i][0] = Int32(i) }
        for j in 0...m { d[0][j] = Int32(j) }
        for i in 1...n { for j in 1...m { d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (ka[i - 1] == kb[j - 1] ? 0 : 1)) } }
        var i = n, j = m, same: [(Int, Int)] = []
        while i > 0, j > 0 {
            if ka[i - 1] == kb[j - 1], d[i][j] == d[i - 1][j - 1] { i -= 1; j -= 1; same.append((i, j)) }
            else if d[i][j] == d[i - 1][j - 1] + 1 { i -= 1; j -= 1 }
            else if d[i][j] == d[i - 1][j] + 1 { i -= 1 } else { j -= 1 }
        }
        same.reverse()
        var out: [Change] = [], pa = 0, pb = 0
        for (x, y) in same + [(n, m)] {
            if x > pa || y > pb {
                let c = Change(heard: Array(a[pa..<x]), meant: Array(b[pb..<y]), before: pa > 0 ? a[pa - 1] : nil, after: x < n ? a[x] : nil, at: pa)
                out += whole ? [c] : shrink(c)
            }
            // Same letters, other spelling: "pamance" → "Pamance".
            if x < n, a[x] != b[y], !whole { out.append(Change(heard: [a[x]], meant: [b[y]], before: x > 0 ? a[x - 1] : nil, after: x + 1 < n ? a[x + 1] : nil, at: x)) }
            pa = x + 1; pb = y + 1
        }
        return out
    }
    /// "to Pemans" → "for Pamance" is about the name. Word pairs at the edges that are both ordinary are not part of it.
    private static func shrink(_ c: Change) -> [Change] {
        var c = c
        while c.heard.count > 1, c.meant.count > 1, isOrdinary(c.heard[0]), isOrdinary(c.meant[0]), c.meant.contains(where: { !isOrdinary($0) }) {
            c.before = c.heard.removeFirst(); c.meant.removeFirst(); c.at += 1
        }
        while c.heard.count > 1, c.meant.count > 1, isOrdinary(c.heard.last!), isOrdinary(c.meant.last!), c.meant.contains(where: { !isOrdinary($0) }) {
            c.after = c.heard.removeLast(); c.meant.removeLast()
        }
        return [c]
    }
    /// Where a few typed words fit best, if they sound like something that was heard.
    static func place(_ part: [String], in heard: [String]) -> Range<Int>? {
        let want = Array(Polish.key(part.joined()))
        guard want.count >= 2 else { return nil }
        var best: (Double, Range<Int>)?, second = 1.0
        for n in max(1, part.count - 2)...min(heard.count, part.count + 2) {
            for at in 0...(heard.count - n) {
                let got = Array(Polish.key(heard[at..<(at + n)].joined()))
                guard !got.isEmpty else { continue }
                let long = Double(max(got.count, want.count))
                var score = Double(Polish.distance(got, want)) / long
                if Polish.soundex(String(got)) == Polish.soundex(String(want)) { score *= 0.6 }
                if let b = best, score >= b.0 { if !b.1.overlaps(at..<(at + n)) { second = min(second, score) }; continue }
                if let b = best, !b.1.overlaps(at..<(at + n)) { second = min(second, b.0) }
                best = (score, at..<(at + n))
            }
        }
        // Two places that fit equally well: better none than the wrong one.
        guard let b = best, b.0 <= 0.5, b.0 == 0 || second - b.0 > 0.05 else { return nil }
        return b.1
    }
    static func isOrdinary(_ w: String) -> Bool { EnglishWords.contains(Polish.bare(w)) || w.allSatisfy { $0.isNumber } }

    // MARK: From a change to a rule

    private static func entry(_ c: Change, startsSentence: Bool, coined: Bool, _ past: [[Change]]) -> (entry: DictionaryEntry, risky: Bool, repeated: Bool)? {
        guard (1...3).contains(c.heard.count), (1...3).contains(c.meant.count) else { return nil }
        var term = c.meant.joined(separator: " "), heard = c.heard.joined(separator: " ")
        for s in ["'s", "’s"] where term.hasSuffix(s) {
            term.removeLast(2)
            for h in ["'s", "’s"] where heard.hasSuffix(h) { heard.removeLast(2) }
            if !["'", "’"].contains(where: heard.contains), heard.last == "s", heard.count > 3 { heard.removeLast() }
        }
        guard term.count >= 2, term.count <= 40 else { return nil }
        let again = past.filter { $0.contains { same($0, c) } }.count
        let heardOrdinary = c.heard.allSatisfy(isOrdinary)

        // A name or a term.
        if ContextPolish.looksLikeLearnWorthyTerm(term), !term.allSatisfy({ $0.isNumber || ":.,".contains($0) }) {
            guard soundsLike(heard, term) else { return nil }
            // An ordinary word became an unknown one in small letters: far more likely a slip while typing than a name.
            let strong = coined || term.contains { $0.isNumber || ".@".contains($0) } || term.dropFirst().contains(where: \.isUppercase)
                || (term.first?.isUppercase == true && !startsSentence)
            if heardOrdinary, !strong { return nil }
            if Polish.key(heard) == Polish.key(term) { return (DictionaryEntry(term: term), false, true) }
            // "back" can never stand for a name: it is said too often. The name itself still helps when it is nearly heard.
            if heardOrdinary, c.heard.count == 1 { return (DictionaryEntry(term: term), false, true) }
            return (DictionaryEntry(term: term, aliases: [heard]), heardOrdinary, again > 0)
        }
        // Two ordinary words mixed up ("voice others" for "voice words"): only together with their neighbour, and only the second time.
        // The second time may be next to another word; then no older recording may be touched by it.
        let twice = again > 0 || past.contains { $0.contains { pair($0) == pair(c) } }
        guard twice, heardOrdinary, c.heard.count <= 2, c.meant.count <= 2 else { return nil }      // the same slip twice says enough
        func good(_ w: String?) -> String? { w.flatMap { $0.count >= 4 && isOrdinary($0) && !Polish.isFunctionWord($0) ? $0.lowercased() : nil } }
        if let b = good(c.before) { return (DictionaryEntry(term: b + " " + term.lowercased(), aliases: [b + " " + heard.lowercased()]), true, again > 0) }
        if let a = good(c.after) { return (DictionaryEntry(term: term.lowercased() + " " + a, aliases: [heard.lowercased() + " " + a]), true, again > 0) }
        return nil
    }
    private static func pair(_ c: Change) -> [String] { [c.heard, c.meant].map { $0.map(Polish.key).joined(separator: " ") } }
    private static func same(_ a: Change, _ b: Change) -> Bool {
        guard pair(a) == pair(b) else { return false }
        if a.meant.contains(where: { !isOrdinary($0) }) { return true }
        return (a.before != nil && Polish.key(a.before!) == Polish.key(b.before ?? "")) || (a.after != nil && Polish.key(a.after!) == Polish.key(b.after ?? ""))
    }

    // MARK: Is it safe?

    /// Replays older recordings with and without the rule. What was corrected by hand must not get worse, and a rule made of
    /// ordinary words may not touch anything that was left uncorrected.
    private static func safe(_ e: DictionaryEntry, unlessSeenBefore risky: Bool, repeated: Bool, note: VoiceNote, full: String, past: [VoiceNote], settings: Settings, plus: [DictionaryEntry]) -> DictionaryEntry? {
        var was = settings; _ = was.mergeDictionary(plus)
        var now = was; _ = now.mergeDictionary([e])
        guard now.dictionary != was.dictionary else { return nil }
        let a = Polish(settings: was), b = Polish(settings: now)
        func run(_ p: Polish, _ n: VoiceNote) -> String { Polish.text(p.run(n.heardWords)) }
        guard errors(run(b, note), full) <= errors(run(a, note), full) else { return nil }
        for n in past {
            let x = run(a, n), y = run(b, n)
            if x == y { continue }
            if let right = n.full ?? n.meant { if errors(y, right) > errors(x, right) { return nil } }
            else if risky, !repeated { return nil }
        }
        return e
    }
    /// Words that are wrong, missing or too many, with spelling and capitals counted, marks left out.
    public static func errors(_ got: String, _ right: String) -> Int {
        let a = ContextPolish.tokenizeWords(got), b = ContextPolish.tokenizeWords(right)
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        func capless(_ w: [String]) -> [String] { w.enumerated().map { i, s in i == 0 ? Polish.capitalised(s) : s } }
        let x = capless(a), y = capless(b)
        var row = Array(0...y.count)
        for i in 1...x.count {
            var prev = row[0]; row[0] = i
            for j in 1...y.count { let up = row[j]; row[j] = min(up + 1, row[j - 1] + 1, prev + (x[i - 1] == y[j - 1] ? 0 : 1)); prev = up }
        }
        return row[y.count]
    }

    // MARK: Into the dictionary, and out again

    public static func add(_ entries: [DictionaryEntry], to s: inout Settings) -> [Learned] {
        entries.compactMap { e in
            let old = s.dictionary.first { $0.id == e.id }
            _ = s.mergeDictionary([e])
            guard let new = s.dictionary.first(where: { $0.id == e.id }), new != old else { return nil }
            let had = Set((old?.aliases ?? []).map { $0.lowercased() })
            return Learned(term: new.term, aliases: new.aliases.filter { !had.contains($0.lowercased()) }, isNew: old == nil)
        }
    }
    public static func remove(_ learned: [Learned], from s: inout Settings) {
        for l in learned {
            guard let i = s.dictionary.firstIndex(where: { $0.id == l.term.lowercased() }) else { continue }
            let gone = Set(l.aliases.map { $0.lowercased() })
            s.dictionary[i].aliases.removeAll { gone.contains($0.lowercased()) }
            if l.isNew, s.dictionary[i].aliases.isEmpty { s.dictionary.remove(at: i) }
        }
    }
}
