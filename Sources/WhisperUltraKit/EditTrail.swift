import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Follows dictated texts inside a text box while the person goes on writing before, after and inside them.
/// It only compares two readings of the box; it knows nothing about keys or apps.
public struct EditTrail: Sendable {
    public struct Part: Sendable, Equatable {
        public let id: UUID
        public let pasted: String
        public internal(set) var text: String           // how it reads now
        var range: Range<Int>                           // in the box, in UTF-16 units
        var open = false                                // its last word was taken away: what is typed there next belongs to it
        var changedAt: Double, seenAt: Double
        var calm: String                                // the last version that stood still, so never a half-typed word
        var told: String                                // the last version that was handed over
        var spot = 0..<0                                // where the last change was made
        var glimpsed = ""                               // handed over early, because the cursor had left the changed word
        /// The cursor has left the word, but he may not be done with the sentence yet.
        public internal(set) var early = false
    }
    /// Shorter than a pause between two words, longer than one between two letters.
    static let calmAfter = 600.0
    /// So long after the last change he is done with it.
    static let doneAfter = 2500.0
    public private(set) var parts: [Part] = []
    /// Finished while the next text was being put in; handed over with the next reading.
    private var ready: [Part] = []
    private var now: [UInt16] = []
    public init() {}

    /// A text was just put into the box. False when it is not in there (yet).
    public mutating func add(_ id: UUID, _ pasted: String, near: Int, in value: String, at t: Double) -> Bool {
        let clean = pasted.trimmingCharacters(in: .whitespacesAndNewlines), want = Self.units(clean), box = Self.units(value)
        guard !want.isEmpty, box.count <= 400_000, let r = Self.find(want, in: box, near: near) else { return false }
        // A word was fixed and the next sentence dictated right away: that fix is finished now.
        ready += read(value, at: t, sent: false)
        // The new text is never part of an older one, even when it stands where a word was just taken out.
        for i in parts.indices where parts[i].range.overlaps(r) || parts[i].range.upperBound == r.lowerBound {
            parts[i].open = false
            if parts[i].range.lowerBound < r.lowerBound { parts[i].range = parts[i].range.lowerBound..<min(parts[i].range.upperBound, r.lowerBound); parts[i].text = text(parts[i].range) }
        }
        now = box
        let there = String(decoding: box[r], as: UTF16.self)
        parts.append(Part(id: id, pasted: clean, text: there, range: r, changedAt: t, seenAt: t, calm: there, told: there))
        if parts.count > 8, let last = parts.removeFirst().final(sent: false) { ready.append(last) }
        return true
    }

    /// Takes in how the box reads now. Gives back the texts that are finished: they stood still long enough, or they are gone
    /// from the box (sent). `sent`: Return was pressed after the last letter was seen, so the last version is a whole one.
    /// `cursor`: where it stands, only asked for when a change stands still.
    public mutating func read(_ value: String, at t: Double, sent: Bool, cursor: () -> Int? = { nil }) -> [Part] {
        let box = Self.units(value)
        var out = ready; ready = []
        if box != now {
            var p = 0, s = 0
            let short = min(now.count, box.count)
            while p < short, now[p] == box[p] { p += 1 }
            while s < short - p, now[now.count - 1 - s] == box[box.count - 1 - s] { s += 1 }
            let cut = p..<(now.count - s), added = box.count - s - p
            now = box
            var stay: [Part] = []
            for var part in parts {
                let r = part.range, lost = max(0, min(r.upperBound, cut.upperBound) - max(r.lowerBound, cut.lowerBound))
                // All of it went at once: sent. (An empty box may show a hint such as "Message", so a letter can seem to stay.)
                if lost > 2, lost * 4 >= r.count * 3, lost > 6 || lost == r.count {
                    if let last = part.final(sent: sent) { out.append(last) }
                    continue
                }
                let a: Int, b: Int, inside = part.open && cut.isEmpty && cut.lowerBound == r.upperBound
                if !inside, cut.upperBound <= r.lowerBound {                 // in front of it
                    a = r.lowerBound - cut.count + added; b = r.upperBound - cut.count + added
                } else if !inside, cut.lowerBound >= r.upperBound {          // behind it
                    a = r.lowerBound; b = r.upperBound
                } else {
                    a = min(r.lowerBound, cut.lowerBound)
                    b = cut.lowerBound + added + max(0, r.upperBound - cut.upperBound)
                    if !cut.isEmpty, cut.upperBound >= r.upperBound { part.open = true }
                }
                part.range = max(0, a)..<min(box.count, max(a, b))
                let new = text(part.range)
                if new != part.text { part.text = new; part.changedAt = t; part.spot = p..<(p + added) }
                else if cut.upperBound <= part.spot.lowerBound { let by = added - cut.count; part.spot = (part.spot.lowerBound + by)..<(part.spot.upperBound + by) }
                stay.append(part)
            }
            parts = stay
        }
        for i in parts.indices {
            parts[i].seenAt = t
            if t - parts[i].changedAt >= Self.calmAfter { parts[i].calm = parts[i].text }
            if t - parts[i].changedAt >= Self.doneAfter, parts[i].calm != parts[i].told { parts[i].told = parts[i].calm; out.append(parts[i]) }
            else if t - parts[i].changedAt >= Self.calmAfter, parts[i].calm != parts[i].told, parts[i].calm != parts[i].glimpsed, let c = cursor(), left(parts[i].spot, c) {
                parts[i].glimpsed = parts[i].calm
                var p = parts[i]; p.early = true; out.append(p)
            }
        }
        return out
    }
    /// Nobody watches any longer: what stood still counts.
    public mutating func end() -> [Part] {
        defer { parts = []; now = []; ready = [] }
        return ready + parts.compactMap { $0.final(sent: false) }
    }
    public var changedAt: Double { parts.map(\.changedAt).max() ?? 0 }

    /// Is the cursor outside the word that was changed?
    private func left(_ spot: Range<Int>, _ cursor: Int) -> Bool {
        func space(_ i: Int) -> Bool { [32, 9, 10, 13].contains(now[i]) || Self.isSpaceless(now[i]) }
        var a = min(spot.lowerBound, now.count), b = min(spot.upperBound, now.count)
        while a > 0, !space(a - 1) { a -= 1 }
        while b < now.count, !space(b) { b += 1 }
        return cursor < a || cursor > b
    }
    private static func isSpaceless(_ u: UInt16) -> Bool { (0x3000...0x30FF).contains(u) || (0x3400...0x9FFF).contains(u) || (0xF900...0xFAFF).contains(u) || (0xFF00...0xFFEF).contains(u) }
    /// With the letters that touch it: "Pamance" + "s" typed right behind it is one word.
    private func text(_ r: Range<Int>) -> String {
        // Chinese and Japanese have no spaces: what stands next to it there is another word.
        func letter(_ u: UInt16) -> Bool { !Self.isSpaceless(u) && (UnicodeScalar(u).map { CharacterSet.alphanumerics.contains($0) } ?? true) }
        var a = r.lowerBound, b = min(r.upperBound, now.count)
        if a < b {
            while a > 0, letter(now[a]), letter(now[a - 1]), r.lowerBound - a < 40 { a -= 1 }
            while b < now.count, letter(now[b - 1]), letter(now[b]), b - r.upperBound < 40 { b += 1 }
        }
        return a < b ? String(decoding: now[a..<b], as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }
    /// Boxes in web pages turn spaces into fixed ones, and some straighten or curl quotes; one unit stays one unit.
    private static func units(_ s: String) -> [UInt16] {
        s.utf16.map { $0 == 0xA0 ? 32 : $0 == 0x2019 || $0 == 0x2018 ? 39 : $0 == 0x201C || $0 == 0x201D ? 34 : $0 }
    }
    private static func find(_ want: [UInt16], in box: [UInt16], near: Int) -> Range<Int>? {
        if let r = exact(want, in: box, near: near) { return r }
        // Some boxes lay the lines of a list out in their own way: then only the letters are compared.
        func gap(_ u: UInt16) -> Bool { u == 32 || (9...13).contains(u) || u == 0x2028 || u == 0x2029 }
        let letters = want.filter { !gap($0) }, at = box.indices.filter { !gap(box[$0]) }
        guard !letters.isEmpty, letters.count < want.count, let r = exact(letters, in: at.map { box[$0] }, near: at.firstIndex { $0 >= near } ?? at.count) else { return nil }
        return at[r.lowerBound]..<(at[r.upperBound - 1] + 1)
    }
    private static func exact(_ want: [UInt16], in box: [UInt16], near: Int) -> Range<Int>? {
        guard want.count <= box.count else { return nil }
        let last = box.count - want.count
        func fits(_ at: Int) -> Bool { box[at] == want[0] && box[at..<(at + want.count)].elementsEqual(want) }
        let from = min(max(0, near), last)
        for d in 0...max(from, last - from) {
            if from + d <= last, fits(from + d) { return (from + d)..<(from + d + want.count) }
            if from - d >= 0, d > 0, fits(from - d) { return (from - d)..<(from - d + want.count) }
        }
        return nil
    }
}
extension EditTrail.Part {
    /// The last version worth looking at, once; nil when nothing changed since it was handed over.
    fileprivate func final(sent: Bool) -> Self? {
        var p = self
        p.text = sent || seenAt - changedAt >= EditTrail.calmAfter ? text : calm
        guard p.text != told else { return nil }
        p.told = p.text
        return p
    }
}

extension Learning {
    /// What an edit in another app says about the hearing: `meant` is the text with only the misheard words put right (what was
    /// merely reworded stays as it was said), `words` are names that were never heard, `changes` the pairs behind it.
    public struct Edit: Equatable, Sendable {
        public var meant: String?, words: [String] = [], swaps: [Swap] = []
        /// `known`: what was heard is a real word or name ("Marianna"), so it may have been said for real another time.
        /// `coined`: a new word in small letters ("stremio") that is no slip on a key.
        public struct Swap: Equatable, Sendable { public var heard: String, meant: String, known = false, coined = false
            /// "armor" for "murmur": both are said every day, so one fix alone replaces nothing.
            public var everyday: Bool { heard.contains(where: Chinese.isHan) ? known : (heard + " " + meant).split(separator: " ").allSatisfy { Learning.isOrdinary(String($0)) } }
            /// "反映" for "反應": both are said every day, and no fix ever changes that in other sentences.
            public var stays: Bool { heard.contains(where: Chinese.isHan) && Chinese.fixes(heard, meant) == nil }
        }
    }
    /// Call it on the main thread: it asks the Mac's spelling checker. `terms`: the dictionary; "pamance" typed in small letters is Pamance.
    public static func edit(_ pasted: String, _ edited: String, terms: [String] = []) -> Edit {
        if Chinese.isText(pasted) { return Chinese.edit(pasted, edited) }
        var out = Edit()
        let tokens = pasted.split(whereSeparator: \.isWhitespace).map(String.init), at = tokens.indices.filter { !ContextPolish.tokenizeWords(tokens[$0]).isEmpty }
        let proper = Dictionary(terms.filter { !$0.contains(" ") && $0 != $0.lowercased() }.map { ($0.lowercased(), $0) }, uniquingKeysWith: { x, _ in x }), said = Set(ContextPolish.tokenizeWords(pasted))
        let a = ContextPolish.tokenizeWords(pasted), b = ContextPolish.tokenizeWords(edited).map { w in said.contains(w) || isOrdinary(w) ? w : proper[w.lowercased()] ?? w }
        guard !a.isEmpty, !b.isEmpty, a.count == at.count, a.count <= 600, b.count <= 1200 else { return out }
        var found = changes(a, b)
        // Hardly anything stayed: he wrote something else.
        let gone = changes(a, b, whole: true).reduce(0) { $0 + $1.heard.count }
        guard a.count < 3 || gone * 2 <= a.count + 1 else { return out }
        // He took the last word away, typed it again and wrote on: only the part that sounds like it can stand for it.
        for i in found.indices where !found[i].heard.isEmpty && found[i].meant.count > found[i].heard.count {
            let part = best(found[i].meant, for: found[i].heard)
            if found[i].after == nil || found[i].meant.count > found[i].heard.count + 2 || ContextPolish.isPlausibleMishearing(heard: found[i].heard.joined(separator: " "), fixed: part.joined(separator: " ")) { found[i].meant = part }
        }
        var words = tokens          // one entry per word of `pasted`; a replaced one can hold several, or be empty
        for c in found.sorted(by: { $0.at > $1.at }) {
            if misheard(c) {
                let first = at[c.at], last = at[c.at + c.heard.count - 1]
                let lead = String(tokens[first].prefix { !$0.isLetter && !$0.isNumber && $0 != "@" }), tail = String(tokens[last].reversed().prefix { ",.?!;:()[]{}<>\"'“”‘’".contains($0) }.reversed())
                for i in first...last { words[i] = "" }
                words[first] = lead + c.meant.joined(separator: " ") + tail
                out.swaps.insert(.init(heard: c.heard.joined(separator: " "), meant: c.meant.joined(separator: " "), known: c.heard.allSatisfy(isKnown), coined: c.meant.contains { !isOrdinary($0) } && !c.meant.contains(where: isSlip)), at: 0)
            } else {
                for (i, w) in c.meant.enumerated() where isNewName(w, startsSentence: c.at == 0 && i == 0) && !out.words.contains(w) { out.words.append(w) }
            }
        }
        if !out.swaps.isEmpty { out.meant = layout(words, like: pasted) }
        return out
    }
    /// Was a word swapped for another one? Words that were only added or taken away are his own writing.
    public static func reworded(_ pasted: String, _ edited: String) -> Bool {
        if Chinese.isText(pasted) { return Chinese.reworded(pasted, edited) }
        return changes(ContextPolish.tokenizeWords(pasted), ContextPolish.tokenizeWords(edited)).contains { c in !c.meant.isEmpty && c.heard.contains { h in !c.meant.contains { Polish.key($0) == Polish.key(h) } } }
    }
    /// A list stays a list: the line breaks of the text come back between its words.
    private static func layout(_ words: [String], like pasted: String) -> String {
        var gaps: [String] = [], gap = "", inWord = false
        for c in pasted.trimmingCharacters(in: .whitespacesAndNewlines) {
            if c.isWhitespace { gap.append(c); inWord = false } else if !inWord { gaps.append(gap.contains(where: \.isNewline) ? gap : gaps.isEmpty ? "" : " "); gap = ""; inWord = true }
        }
        return zip(gaps, words).reduce("") { $1.1.isEmpty ? $0 : $0 + $1.0 + $1.1 }
    }
    /// Can something be learned from a change to this text? The rules know English and Chinese.
    public static func canLearn(from text: String, language: String) -> Bool {
        Polish.isEnglish(text.split(separator: " ").map(String.init), language: language) || (["zh", "auto"].contains(Settings.normalizeLanguage(language)) && Chinese.isText(text))
    }
    public static func knows(language: String) -> Bool { ["en", "zh", "auto"].contains(Settings.normalizeLanguage(language)) }
    /// Was the word that a learned rule wrote changed back into the one it replaces?
    public static func undoes(_ e: Edit, _ l: Learned, _ pasted: String, _ edited: String) -> (heard: String, meant: String)? {
        if let s = e.swaps.first(where: { s in l.term == s.heard && l.aliases.contains { $0.caseInsensitiveCompare(s.meant) == .orderedSame } }) { return (s.heard, s.meant) }
        guard Chinese.isText(pasted), l.term.contains(where: Chinese.isHan), pasted.contains(l.term), !edited.contains(l.term), let a = l.aliases.first(where: { !pasted.contains($0) && edited.contains($0) }) else { return nil }
        return (l.term, a)
    }
    /// The same swaps, made in what the model really heard. Nil when the words are not in there.
    static func put(_ swaps: [Edit.Swap], into heard: String) -> String? {
        if Chinese.isText(heard) { return Chinese.put(swaps, into: heard) }
        var w = ContextPolish.tokenizeWords(heard)
        for s in swaps {
            let old = ContextPolish.tokenizeWords(s.heard).map(Polish.key)
            guard !old.isEmpty, old.count <= w.count, let i = (0...(w.count - old.count)).last(where: { i in w[i..<(i + old.count)].map(Polish.key) == old }) else { return nil }
            w.replaceSubrange(i..<(i + old.count), with: s.meant.split(separator: " ").map(String.init))
        }
        return w.joined(separator: " ")
    }
    private static func best(_ meant: [String], for heard: [String]) -> [String] {
        let h = Array(Polish.key(heard.joined()))
        var out = meant, low = 9.0
        for n in 1...min(meant.count, heard.count + 2) { for at in 0...(meant.count - n) {
            let part = Array(meant[at..<(at + n)]), m = Array(Polish.key(part.joined())), off = Double(Polish.distance(m, h)) / Double(max(1, max(m.count, h.count)))
            if off < low { low = off; out = part }
        } }
        return out
    }
    private static func isKnown(_ w: String) -> Bool {
        isOrdinary(w) || Spelling.knows(w)
    }
    /// Did it hear this wrong, or did he only change his mind, his grammar, or slip on a key?
    static func misheard(_ c: Change) -> Bool {
        guard (1...4).contains(c.heard.count), (1...4).contains(c.meant.count) else { return false }
        let h = c.heard.joined(separator: " "), m = c.meant.joined(separator: " "), kh = Polish.key(h), km = Polish.key(m)
        guard !kh.isEmpty, !km.isEmpty, m.count <= 60 else { return false }
        let special = m.contains { $0.isNumber || ".@".contains($0) }, name = m.contains(where: \.isUppercase)
        if kh == km { return h != m && (name || special) && ContextPolish.looksLikeLearnWorthyTerm(m) }        // "pamance" → "Pamance"
        // Another day, another number: that is a new plan.
        if c.heard.contains(where: { Polish.isPlan($0) }), c.meant.contains(where: { Polish.isPlan($0) }) { return false }
        let plainH = c.heard.allSatisfy(isOrdinary), plainM = c.meant.allSatisfy(isOrdinary)
        if kh.hasPrefix(km), plainH || km.count < kh.count - 1 { return false }                                 // half of it deleted
        if plainH, !plainM, !special, !name, c.meant.contains(where: isSlip) || Polish.distance(Array(kh), Array(km)) < 2 { return false }    // a slip on a key
        if plainH, plainM, !name {
            if (c.heard + c.meant).contains(where: Polish.isFunctionWord) || sameStem(kh, km) { return false }   // grammar
            let far = Double(Polish.distance(Array(kh), Array(km))) / Double(max(kh.count, km.count))
            return far <= 0.5 || Polish.soundex(kh) == Polish.soundex(km)
        }
        return soundsLike(h, m)
    }
    /// "Octuagirl" for "hawk tuah": no word at all, and a part of it is right. Two names that only share a letter or two are two people.
    static func soundsLike(_ heard: String, _ meant: String) -> Bool {
        if ContextPolish.isPlausibleMishearing(heard: heard, fixed: meant) { return true }
        guard !heard.contains(" "), !isOrdinary(heard) else { return false }
        let a = Array(Polish.key(heard)), b = Array(Polish.key(meant))
        var row = [Int](repeating: 0, count: b.count + 1), long = 0
        for x in a { var next = row; for j in b.indices { next[j + 1] = x == b[j] ? row[j] + 1 : 0; long = max(long, next[j + 1]) }; row = next }
        return long >= 3 && a.count >= 6 && long * 3 >= min(a.count, b.count)
    }
    /// "lnie", "budgt": the spelling checker knows a word that is one key away.
    private static func isSlip(_ w: String) -> Bool {
        guard !isKnown(w) else { return false }
        let k = Array(w.lowercased()), near = Spelling.near(w).map { Array($0.lowercased()) }
        return k.count < 4 || near.contains { g in Polish.distance(g, k) <= 1 || (g.count == k.count && g.sorted() == k.sorted()) }
    }
    private static func sameStem(_ a: String, _ b: String) -> Bool {
        let (s, l) = a.count < b.count ? (a, b) : (b, a), stem = s.hasSuffix("e") || s.hasSuffix("y") ? String(s.dropLast()) : s
        return stem.count >= 2 && l.hasPrefix(stem) && ["s", "es", "ed", "d", "ing", "ies", "ied", "er", "ers", "ly", "e", "en", "n", "ning", "ting", "ping", "ped", "ted", "ned"].contains(String(l.dropFirst(stem.count)))
    }
    private static func isNewName(_ w: String, startsSentence: Bool) -> Bool {
        guard (3...40).contains(w.count), !w.contains("/"), w.contains(where: \.isLetter), !isOrdinary(w), ContextPolish.looksLikeLearnWorthyTerm(w) else { return false }
        return w.dropFirst().contains(where: \.isUppercase) || w.contains("@") || (w.first!.isUppercase && !startsSentence)
    }
}
/// The spelling checker of the Mac or the iPhone.
private enum Spelling {
    #if os(macOS)
    static func knows(_ w: String) -> Bool {
        NSSpellChecker.shared.checkSpelling(of: w, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
    }
    static func near(_ w: String) -> [String] {
        let r = NSRange(location: 0, length: w.utf16.count), c = NSSpellChecker.shared
        return [c.correction(forWordRange: r, in: w, language: "en", inSpellDocumentWithTag: 0)].compactMap { $0 } + (c.guesses(forWordRange: r, in: w, language: "en", inSpellDocumentWithTag: 0) ?? []).prefix(3)
    }
    #else
    static func knows(_ w: String) -> Bool {
        UITextChecker().rangeOfMisspelledWord(in: w, range: NSRange(location: 0, length: w.utf16.count), startingAt: 0, wrap: false, language: "en").location == NSNotFound
    }
    static func near(_ w: String) -> [String] {
        Array((UITextChecker().guesses(forWordRange: NSRange(location: 0, length: w.utf16.count), in: w, language: "en") ?? []).prefix(3))
    }
    #endif
}
