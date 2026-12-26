import Foundation
import NaturalLanguage

/// Everything done to the words after they were heard: spoken self-corrections, "um" removed, stutters collapsed,
/// names spelled your way, numbers formatted, and voice snippets expanded.
/// Plain rules, well under a millisecond, and the live preview runs through the same rules as the final text.
public final class Polish {
    public typealias Word = LiveTranscript.Word
    private struct Key { let term: String; let key: [Character]; let words: [String]; let sounds: [String]; var tokens: Int { words.count } }
    private struct ExactEntry { let term: String; let tokens: Int; let allCaps: Bool }
    private struct SnippetRule { let triggerWords: [String]; let expansion: String }

    private let keys: [Key]
    private let han: Chinese.Names?
    private let exact: [String: ExactEntry]
    private let longest: Int
    private let fillers: Set<String>
    private let cue: [String]
    private let smartEdits: Bool
    private let digits: Bool
    private let lists: Bool
    private let snippets: [SnippetRule]
    private let insideSnippets: [(trigger: [Character], expansion: String)]
    private let english: Bool
    private let otherLanguage: Polish?               // with "Automatic": what is used when the text is not English
    private let maxSnippetWords: Int
    private let lock = NSLock()
    private var seen: [String: (score: Double, term: String)?] = [:]    // the preview asks about the same words again and again

    /// Function words (pronouns, auxiliaries, prepositions, particles, determiners, conjunctions) that must never be
    /// glued together with an adjacent spoken word into a single-word identifier or acronym ("I am" != IAM, "is empty" != isEmpty, "sign up" != SignUp).
    private static let noJoinFunctionWords: Set<String> = [
        "i", "me", "my", "mine", "we", "us", "our", "you", "your", "he", "him", "his", "she", "her", "it", "its",
        "they", "them", "their", "this", "that", "these", "those", "who", "whom", "whose", "what", "which",
        "am", "is", "are", "was", "were", "be", "been", "being", "have", "has", "had", "do", "does", "did",
        "will", "would", "shall", "should", "can", "could", "may", "might", "must",
        "in", "on", "at", "to", "for", "of", "by", "with", "from", "up", "down", "out", "off", "over", "under",
        "into", "onto", "about", "after", "before", "between", "through", "during", "without", "within",
        "along", "across", "behind", "beyond", "near", "per", "as",
        "a", "an", "the", "and", "or", "but", "nor", "so", "yet", "if", "not", "no",
        "all", "any", "each", "every", "some", "more", "most", "other", "such", "than", "then", "when", "where", "while"
    ]

    /// Words that should stay in place before a swapped tail ("ship it on Friday, or rather Monday morning" -> keeps "on").
    private static let keepBeforeReplacement: Set<String> = [
        "on", "at", "in", "to", "for", "from", "by", "with", "about", "until", "till", "before", "after",
        "around", "near", "into", "onto", "of", "the", "a", "an", "my", "our", "your", "his", "her", "their"
    ]
    /// Subject pronouns that start an independent sentence ("Thanks for asking about it. Sorry, no, I can't.") rather than a tail swap.
    private static let subjectPronouns: Set<String> = [
        "i", "i'm", "i've", "i'll", "i'd", "we", "we're", "we've", "we'll", "we'd",
        "you", "you're", "you've", "you'll", "you'd", "they", "they're", "they've", "they'll", "they'd",
        "he", "he's", "he'll", "he'd", "she", "she's", "she'll", "she'd", "it", "it's", "it'll", "that", "there"
    ]
    /// Capitalized function words genuinely stuttered at the start of a sentence ("I I", "The The"), unlike "Bora Bora" or "Duran Duran".
    private static let stutterableCapWords: Set<String> = [
        "i", "the", "a", "an", "and", "or", "but", "so", "if", "we", "you", "he", "she", "it", "they",
        "this", "that", "these", "those", "my", "our", "your", "his", "her", "their", "to", "for", "in", "on", "at", "of", "with", "is", "are", "was", "were"
    ]
    private static let numberWords: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
        "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "million", "billion",
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"
    ]
    private static let weekdayWords: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "today", "tomorrow", "yesterday"
    ]
    private static let monthWords: Set<String> = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"
    ]
    // MARK: Does the new wording really replace the old one?

    private enum Kind { case number, day, dayPart, month, clock }
    private static func kind(_ word: String) -> Kind? {
        let w = bare(word).trimmingCharacters(in: CharacterSet(charactersIn: "$€£%"))
        if numberWords.contains(w) { return .number }
        if let f = w.first, f.isNumber, w.allSatisfy({ $0.isNumber || ":.,".contains($0) }) || ["st", "nd", "rd", "th"].contains(String(w.drop { $0.isNumber })) { return .number }
        if weekdayWords.contains(w) || ["tonight", "now", "later"].contains(w) { return .day }
        if monthWords.contains(w) { return .month }
        if ["morning", "afternoon", "evening", "night", "noon", "midnight"].contains(w) { return .dayPart }
        if ["am", "pm", "a.m", "p.m", "o'clock", "o’clock"].contains(w) { return .clock }
        return nil
    }
    static func isNumber(_ word: String) -> Bool { kind(word) == .number }
    /// A day, a month, a time or a number.
    static func isPlan(_ word: String) -> Bool { kind(word) != nil }
    private static func isName(_ word: String) -> Bool {
        let w = bare(word)
        guard word.first(where: \.isLetter)?.isUppercase == true, w != "i", !w.hasPrefix("i'"), !w.hasPrefix("i’") else { return false }
        return !EnglishWords.containsExactLowercase(w) || ContextPolish.commonWordNames.contains(w)
    }
    /// "my sister", "the new branch": a thing. "my bad", "the server crashed", "in case it rains": a remark.
    private static func isThing(_ words: [String], article: Bool) -> Bool {
        // "into staging", "to Alice": one word after "into" is a thing, whatever else it could mean.
        if !article, words.count == 2, isName(words[1]) || kind(words[1]) != nil || bare(words[0]) != "to" { return true }
        let t = NLTagger(tagSchemes: [.lexicalClass]), text = words.map { $0.trimmingCharacters(in: .punctuationCharacters) }.joined(separator: " ")
        t.string = text; t.setLanguage(.english, range: text.startIndex..<text.endIndex)
        var tags: [NLTag] = []
        t.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, _ in tags.append(tag ?? .otherWord); return true }
        if tags.contains(.verb) { return false }
        return !article || tags.last == .noun || isName(words.last ?? "") || kind(words.last ?? "") != nil
    }
    /// How many words at the end of `old` the reply `new` replaces; nil when nothing shows that it is a replacement at all.
    /// "Send it to Bob. Actually, no, don't." must stay: only a like for a like is swapped (a time for a time, a name for a
    /// name), or wording that begins with the same little word ("to Bob" → "to Alice").
    private static func replaces(_ old: [String], _ new: [String]) -> Int? {
        guard let first = new.first, let last = old.last, new.count <= 3 else { return nil }
        let a = old.map(bare), b = new.map(bare), kinds = new.map(kind)
        if let k = kinds[0] {
            // "two tickets" → "three tickets"
            if new.count >= 2, old.count > new.count {
                let tail = Array(old.suffix(new.count))
                if a.suffix(new.count).elementsEqual(b) { return nil }
                if zip(tail, new).allSatisfy({ bare($0) == bare($1) || (kind($0) != nil && kind($0) == kind($1)) }) { return new.count }
            }
            // "Friday" → "Monday morning", "3 pm" → "4": back to the nearest word of the same kind, over other times and numbers.
            guard kinds.allSatisfy({ $0 != nil }) else { return nil }
            var i = old.count - 1
            while i > 0, let o = kind(old[i]), o != k { i -= 1 }
            guard i >= 0, kind(old[i]) == k else { return nil }
            while k == .number, i > 1, kind(old[i - 1]) == .number { i -= 1 }              // "six thirty" → "seven"
            return a[i...].elementsEqual(b) || i == 0 ? nil : old.count - i
        }
        if keepBeforeReplacement.contains(b[0]), new.count >= 2, let i = a.indices.suffix(4).last(where: { a[$0] == b[0] }), i > 0, i < a.count - 1 {
            let article = ["the", "a", "an", "my", "our", "your", "his", "her", "their"].contains(b[0])
            return isThing(new, article: article) ? old.count - i : nil
        }
        // In the middle of a sentence a capital is enough to make it a name ("Bob Smith").
        func capital(_ w: String) -> Bool { w.first?.isUppercase == true && !subjectPronouns.contains(bare(w)) && kind(w) == nil }
        if new.allSatisfy(isName), capital(last), old.count > 1, bare(first) != bare(last) {
            var i = old.count - 1
            while i > 1, capital(old[i - 1]) { i -= 1 }                                     // "Bob Smith" → "Alice"
            return old.count - i
        }
        return nil
    }
    /// "Send it to Bob, no wait, send it to Alice": the sentence starts again. "I sent it. Wait, no, I didn't." does not.
    private static func startsAgain(_ old: [String], _ new: [String]) -> Bool {
        guard let a = old.first.map(bare), let b = new.first.map(bare), !a.isEmpty, a == b, new.count > 1 else { return false }
        guard subjectPronouns.contains(a) || keepBeforeReplacement.contains(a) || stutterableCapWords.contains(a) else { return true }
        if old.count > 1, bare(old[1]) == bare(new[1]) { return true }
        return old.count == new.count && kind(old.last!) != nil && kind(old.last!) == kind(new.last!)
    }

    /// Natural inline self-correction phrases handled when `smartEdits` is enabled.
    private static let inlineCorrections: [[String]] = [
        ["wait", "no"], ["no", "wait"], ["actually", "no"], ["sorry", "no"], ["oops", "no"], ["or", "rather"]
    ]
    /// These also mean other things ("I mean, it's great", "two dogs, no cats"), so they only swap a time, day or number for another one,
    /// or a name for another name, and only when nothing else follows: "at five, I mean six", "to Bob, no, Alice".
    private static let softCorrections: [[String]] = [
        ["no", "make", "that"], ["no", "make", "it"], ["no", "i", "mean"], ["no", "i", "meant"], ["sorry", "i", "mean"], ["sorry", "i", "meant"], ["or", "actually"], ["i", "mean"], ["i", "meant"],
        ["actually", "make", "that"], ["actually", "make", "it"], ["make", "that"], ["actually"], ["sorry"], ["no"]
    ]
    /// Natural sentence-level self-correction phrases handled when `smartEdits` is enabled.
    private static let sentenceCorrections: [[String]] = [
        ["scratch", "that"], ["never", "mind"]
    ]

    public convenience init(settings: Settings, extraTerms: [String] = []) {
        let lang = Settings.normalizeLanguage(settings.language)
        self.init(settings: settings, extraTerms: extraTerms, english: ["en", "auto"].contains(lang),
                  other: lang == "auto" ? Polish(settings: settings, extraTerms: [], english: false, other: nil) : nil)
    }
    /// The rules for numbers, self-corrections, stutters, words on the screen and near misses know English only. In any other
    /// language they would damage good text (the Dutch "ten" is not 10), so there only listed names and fillers are changed.
    private init(settings: Settings, extraTerms: [String], english: Bool, other: Polish?) {
        self.english = english; otherLanguage = other
        var exact: [String: ExactEntry] = [:], keys: [Key] = [], longest = 1
        let entries = Array(settings.dictionary.prefix(100)) + (english ? extraTerms : []).prefix(40).map { DictionaryEntry(term: $0) }
        for e in entries {
            let written = Set([e.term] + e.aliases)
            let isAllCaps = e.term.count >= 2 && e.term.allSatisfy { $0.isUppercase || $0.isNumber } && e.term.contains(where: \.isUppercase)
            for form in Self.spokenForms([e.term] + e.aliases) {
                let k = Self.key(form)
                guard k.count > 1, exact[k] == nil else { continue }
                let n = form.split(separator: " ").count
                exact[k] = ExactEntry(term: e.term, tokens: n, allCaps: isAllCaps)
                longest = max(longest, n)
                // "webvue dot com" and "T3" have to be heard exactly: a near miss of those is usually something else.
                guard written.contains(form), !form.contains(where: \.isNumber) else { continue }
                // Learned phrases of ordinary words ("voice others" → "voice words") count only when heard exactly so.
                if n > 1, e.term == e.term.lowercased(), e.term.split(separator: " ").allSatisfy({ EnglishWords.contains(Self.bare(String($0))) }) { continue }
                keys.append(Key(term: e.term, key: Array(k), words: form.split(separator: " ").map { Self.key(String($0)) }, sounds: Self.sounds(k)))
            }
        }
        han = Chinese.Names(settings.dictionary)
        self.exact = exact; self.keys = keys; self.longest = min(8, longest + 1)
        var f: Set<String> = []
        if settings.removeFillers {
            f = ["uh", "uhm", "umm", "uhh", "uhhh", "ehh", "ehm", "ahm", "hmm", "hm", "mmm"]
            switch settings.language.prefix(2) {
            case "en" where english, "au" where english: f.formUnion(["um", "ah", "eh"])
            case "de": f.formUnion(["äh", "ähm"])
            case "fr": f.insert("euh")
            case "pl": f.formUnion(["yyy", "yyyy", "eee", "eeee"])
            default: break
            }
        }
        cue = settings.correctionCue.split(separator: " ").map { Self.bare(String($0)) }.filter { !$0.isEmpty }
        f.subtract(cue)
        smartEdits = settings.smartEdits && english
        digits = settings.digits && english
        lists = settings.lists && english
        fillers = f

        let parsedSnippets: [SnippetRule] = settings.snippets.compactMap { s in
            let w = s.trigger.split(whereSeparator: \.isWhitespace).map { Self.bare(String($0)) }.filter { !$0.isEmpty }
            guard !w.isEmpty, !s.expansion.isEmpty, !s.trigger.contains(where: LiveTranscript.isSpaceless) else { return nil }
            return SnippetRule(triggerWords: w, expansion: s.expansion)
        }.sorted { $0.triggerWords.count > $1.triggerWords.count }
        snippets = parsedSnippets
        insideSnippets = settings.snippets.filter { $0.trigger.contains(where: LiveTranscript.isSpaceless) && !$0.expansion.isEmpty }
            .map { (trigger: $0.trigger.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }.map { $0 }, expansion: $0.expansion) }
            .filter { !$0.trigger.isEmpty }.sorted { $0.trigger.count > $1.trigger.count }
        maxSnippetWords = min(10, parsedSnippets.map(\.triggerWords.count).max() ?? 0)
    }

    /// Is this English? A chosen language says so; with "Automatic" most of the words have to be English words.
    public static func isEnglish(_ words: [String], language: String) -> Bool {
        switch Settings.normalizeLanguage(language) {
        case "en": return true
        case "auto":
            let w = words.map(bare).filter { $0.contains(where: \.isLetter) }
            return w.isEmpty || w.filter { EnglishWords.contains($0) }.count * 10 >= w.count * 6
        default: return false
        }
    }

    public func run(_ words: [Word]) -> [Word] {
        if let otherLanguage, !Self.isEnglish(words.map(\.text), language: "auto") { return otherLanguage.run(words) }
        var w = obeyCue(han.map { h in words.map { var x = $0; x.text = h.spell(x.text); return x } } ?? words)
        w = dropFillers(w)
        if !fillers.isEmpty, w.contains(where: { $0.text.contains("呃") || $0.text.contains("額") || $0.text.contains("额") }) {
            w = w.compactMap { var x = $0; x.text = Chinese.withoutHesitation(x.text); return x.text.contains { !$0.isPunctuation && !$0.isWhitespace } || $0.text == x.text ? x : nil }
        }
        if smartEdits { w = Repeats.run(w) }
        w = spell(w)
        if digits { w = Numbers.run(w) }
        if !snippets.isEmpty || !insideSnippets.isEmpty { w = expandSnippets(w) }
        return w
    }

    /// Everything that was said, when a spoken self-correction or the clean-up of doubled words took part of it back. The history keeps it.
    public func takenBack(_ words: [Word]) -> String? {
        if let otherLanguage, !Self.isEnglish(words.map(\.text), language: "auto") { return otherLanguage.takenBack(words) }
        let after = obeyCue(words)
        if after.count < words.count { return Self.text(words) }
        // Doubled words that may have been meant ("much much better") are kept too; "I I" and "the the" are not worth a line.
        guard smartEdits else { return nil }
        let b = after.map { Self.bare($0.text) }
        let gone = Repeats.run(after).map { Self.bare($0.text) }.difference(from: b).removals
        let meant = gone.contains { if case .remove(_, let w, _) = $0 { w.count >= 4 && !Self.smallWords.contains(w) } else { false } }
        return meant ? Self.text(words) : nil
    }
    private static let smallWords: Set<String> = ["that", "this", "they", "them", "then", "than", "there", "their", "with", "from", "have", "were", "when", "what", "will", "would", "could", "should", "just", "your", "been", "into", "like", "because", "where", "which"]

    /// The words with their spoken lists written as lists, or nil when there is none in them. Only for the final text: a preview that jumps between lines cannot be read.
    public func list(_ words: [Word]) -> String? {
        if let otherLanguage, !Self.isEnglish(words.map(\.text), language: "auto") { return otherLanguage.list(words) }
        return lists ? Lists.text(words) : nil
    }

    public static func text(_ words: [Word]) -> String { words.map(\.text).joined(separator: " ") }

    // MARK: Spoken self-corrections ("scratch that", "wait no", "actually no", "sorry no", "or rather", "never mind")

    /// Obeys the custom correction cue and (when `smartEdits` is on) natural spoken self-corrections.
    /// Strict boundary checks ensure ordinary speech ("don't scratch that bite", "wait no one left", "never mind the weather") is untouched.
    private func obeyCue(_ words: [Word]) -> [Word] {
        guard !cue.isEmpty || smartEdits else { return words }
        func apart(_ i: Int, gap: Double = 0.4) -> Bool {      // between word i - 1 and word i
            i <= 0 || i >= words.count || ",.?!;:…—–-".contains(words[i - 1].text.last ?? " ") || words[i].start - words[i - 1].end >= gap
        }
        func matchesPhrase(_ phrase: [String], at i: Int) -> Bool {
            i + phrase.count <= words.count && (0..<phrase.count).allSatisfy { Self.bare(words[i + $0].text) == phrase[$0] }
        }
        func nextChunkCount(from idx: Int, stopAtComma: Bool = false) -> Int {
            var k = 0
            while idx + k < words.count {
                let b = Self.bare(words[idx + k].text)
                if smartEdits, Self.inlineCorrections.contains(where: { matchesPhrase($0, at: idx + k) }) { break }
                if !cue.isEmpty, matchesPhrase(cue, at: idx + k) { break }
                k += 1
                if let last = words[idx + k - 1].text.last, (".?!".contains(last) || (stopAtComma && last == ",")) { break }
                if b.isEmpty { break }
            }
            return k
        }

        var sentencePhrases: [[String]] = []
        if !cue.isEmpty { sentencePhrases.append(cue) }
        if smartEdits {
            for p in Self.sentenceCorrections where p != cue { sentencePhrases.append(p) }
        }

        var out: [Word] = [], i = 0, raise = false
        scan: while i < words.count {
            // 1. Sentence-level cues ("scratch that", "never mind", or custom cue)
            var matchedSentence: [String]?
            for phrase in sentencePhrases {
                if matchesPhrase(phrase, at: i), apart(i), apart(i + phrase.count) {
                    // Built-in "never mind" must start a new sentence AND have replacement words following it,
                    // and never delete a question — so "It's fine, never mind." or "Oh, never mind." stays intact.
                    if phrase == ["never", "mind"] {
                        let afterSentence = out.last?.text.last.map { ".!".contains($0) } ?? false
                        let hasFollowUp = i + phrase.count < words.count
                        guard !out.isEmpty, afterSentence, hasFollowUp else { continue }
                        // "I lost my keys. Never mind. I found them." is a story, not a correction.
                        let from = out.dropLast().lastIndex { ".?!".contains($0.text.last ?? " ") }.map { $0 + 1 } ?? 0, next = i + phrase.count
                        guard Self.startsAgain(out[from...].map(\.text), words[next..<(next + nextChunkCount(from: next))].map(\.text)) else { continue }
                    }
                    matchedSentence = phrase
                    break
                }
            }
            if let phrase = matchedSentence {
                if !out.isEmpty { out.removeLast() }
                while let l = out.last?.text.last, !".?!".contains(l) { out.removeLast() }
                i += phrase.count; raise = true
                continue
            }

            // 2. Natural inline corrections ("wait no", "no wait", "actually no", "sorry no", "oops no", "or rather")
            if smartEdits, !out.isEmpty {
                // Never delete a question ("Did they ship it? Sorry, no, they did not.")
                let prevIsQuestion = out.last?.text.last == "?"
                let prevEndedSentence = out.last?.text.last.map { ".?!".contains($0) } ?? false
                // Find start of current sentence/clause in `out`
                var clauseStart = out.count
                while clauseStart > 0 {
                    let prev = out[clauseStart - 1].text.last ?? " "
                    if clauseStart < out.count, ".?!".contains(prev) { break }
                    clauseStart -= 1
                }
                let clauseLen = out.count - clauseStart

                let clause = out[clauseStart...].map(\.text)
                for phrase in prevIsQuestion ? [] : Self.inlineCorrections where matchesPhrase(phrase, at: i) {
                    let afterIdx = i + phrase.count
                    // Must have replacement words after the cue, and never match "wait no one..."
                    guard afterIdx < words.count else { continue }
                    let replFirstBare = Self.bare(words[afterIdx].text)
                    if phrase.last == "no", replFirstBare == "one" { continue }
                    let replCount = nextChunkCount(from: afterIdx, stopAtComma: !prevEndedSentence)
                    guard replCount > 0 else { continue }
                    let repl = words[afterIdx..<(afterIdx + replCount)].map(\.text)
                    let boundaryBefore = apart(i, gap: 0.25), orRather = phrase == ["or", "rather"]
                    // Explicit punctuation directly after the cue itself ("wait no, 4", "Wait no. Tuesday.") —
                    // NOT "sorry, no rush." or "actually, no complaints." where "no" modifies the following noun.
                    let punctAfterCue = ",.?!;:…—–-".contains(words[afterIdx - 1].text.last ?? " ")

                    if boundaryBefore, Self.startsAgain(clause, repl) {
                        // Full clause restart: "Meet at 3, wait no, meet at 4." / "Send it to Bob, actually no, send it to Alice."
                        out.removeSubrange(clauseStart..<out.count)
                        raise = true
                        i = afterIdx
                        continue scan
                    }
                    // Short tail replacement: "Call me on Monday. Wait no. Tuesday." / "Book two tickets, oops no, three tickets."
                    guard replCount < clauseLen || (replCount == 1 && clauseLen > 1), let dropN = Self.replaces(clause, repl),
                          (boundaryBefore && punctAfterCue) || orRather || Self.kind(repl[0]) != nil else { continue }
                    out.removeLast(dropN)
                    // A pause before the replacement gave it a capital that doesn't belong in the middle of a sentence.
                    let midSentence = !out.isEmpty && !(out.last?.text.last.map { ".?!".contains($0) } ?? false)
                    var w = words[afterIdx]
                    if midSentence, let f = w.text.first, f.isUppercase, EnglishWords.containsExactLowercase(replFirstBare), replFirstBare != "i", !Self.isName(w.text) {
                        w.text = f.lowercased() + w.text.dropFirst()
                    } else if !midSentence { w.text = Self.capitalised(w.text) }
                    out.append(w)
                    i = afterIdx + 1; raise = false
                    continue scan
                }
                for phrase in prevIsQuestion ? [] : Self.softCorrections where matchesPhrase(phrase, at: i) && apart(i, gap: 0.25) {
                    let next = i + phrase.count
                    guard next < words.count, !clause.contains(where: { ["not", "never"].contains(Self.bare($0)) || Self.bare($0).hasSuffix("n't") || Self.bare($0).hasSuffix("n’t") }) else { break }
                    let repl = words[next..<(next + nextChunkCount(from: next, stopAtComma: true))].map(\.text)
                    let plans = repl.allSatisfy { Self.kind($0) != nil }, names = repl.allSatisfy(Self.isName)
                    guard (1...3).contains(repl.count), plans || names && phrase != ["actually"] && phrase != ["sorry"], clause.count > 1, let dropN = Self.replaces(clause, repl) else { break }
                    out.removeLast(dropN)
                    out.append(contentsOf: words[next..<(next + repl.count)])
                    i = next + repl.count
                    continue scan
                }
                // Anything else ("Sorry, no, I can't make it.") stays as it was said.
            }

            var w = words[i]
            if raise { w.text = Self.capitalised(w.text); raise = false }
            out.append(w); i += 1
        }
        return out
    }

    // MARK: Fillers

    private func dropFillers(_ words: [Word]) -> [Word] {
        guard !fillers.isEmpty else { return words }
        var out: [Word] = [], raise = false
        for w in words {
            guard fillers.contains(Self.bare(w.text)) else {
                var w = w
                if raise { w.text = Self.capitalised(w.text); raise = false }
                out.append(w); continue
            }
            let startsSentence = out.last.map { ".?!".contains($0.text.last ?? " ") } ?? true
            if startsSentence { raise = raise || w.text.first?.isUppercase == true; continue }
            if let mark = w.text.last, ".?!".contains(mark) {       // "I think so um." keeps its full stop
                if let l = out.last?.text.last, ",;:".contains(l) { out[out.count - 1].text.removeLast() }
                out[out.count - 1].text.append(mark)
            } else if w.text.last == ",", out.last?.text.last == "," {   // "I, um, think"
                out[out.count - 1].text.removeLast()
            }
        }
        return out
    }

    // MARK: Voice snippets

    /// Chinese and Japanese are written without spaces, so there a trigger is looked for inside the text: "請寄到插入我的信箱。"
    private func expandInside(_ all: [Word]) -> [Word] {
        guard !insideSnippets.isEmpty, all.contains(where: { $0.text.contains(where: LiveTranscript.isSpaceless) }) else { return all }
        let flat = all.enumerated().flatMap { w, x in x.text.enumerated().map { (w: w, at: $0, c: $1) } }
        /// The place behind the trigger when it starts here. A short pause inside it may have become a comma.
        func end(of trigger: [Character], from i: Int) -> Int? {
            var k = i
            for (n, t) in trigger.enumerated() {
                if n > 0 { while k < flat.count, "，、,".contains(flat[k].c) { k += 1 } }
                guard k < flat.count, flat[k].c.lowercased() == String(t) else { return nil }
                k += 1
            }
            // Never a part of an English word.
            func sameWord(_ i: Int) -> Bool { i > 0 && i < flat.count && flat[i - 1].w == flat[i].w && [flat[i - 1].c, flat[i].c].allSatisfy { ($0.isLetter || $0.isNumber) && !LiveTranscript.isSpaceless($0) } }
            return sameWord(i) || sameWord(k) ? nil : k
        }
        var found: [(from: Int, to: Int, text: String)] = [], i = 0
        while i < flat.count {
            if let hit = insideSnippets.lazy.compactMap({ r in end(of: r.trigger, from: i).map { (i, $0, r.expansion) } }).first { found.append(hit); i = hit.1 } else { i += 1 }
        }
        var words = all
        for f in found.reversed() {
            let (a, b) = (flat[f.from], flat[f.to - 1])
            var tail = String(words[b.w].text.dropFirst(b.at + 1))
            // The text to insert brings its own mark.
            let marks = ".?!,:;。？！，：；"
            if let l = f.text.last, let t = tail.first, marks.contains(l), marks.contains(t) { tail.removeFirst() }
            var new: [String] = []
            for (n, piece) in ([String(words[a.w].text.prefix(a.at))] + [f.text] + [tail]).enumerated() where !piece.isEmpty {
                let parts = n == 1 ? piece.split(separator: " ", omittingEmptySubsequences: false).map(String.init) : [piece]
                if let l = new.last?.last, let c = parts[0].first, LiveTranscript.isSpaceless(l) && (LiveTranscript.isSpaceless(c) || !l.isLetter) || (n == 2 && !c.isLetter && !c.isNumber) {
                    new[new.count - 1] += parts[0]; new += parts.dropFirst()
                } else { new += parts }
            }
            let start = words[a.w].start, end = words[b.w].end
            words.replaceSubrange(a.w...b.w, with: new.map { Word(text: $0, start: start, end: end, confidence: 1) })
        }
        return words
    }

    private func expandSnippets(_ all: [Word]) -> [Word] {
        let words = expandInside(all)
        guard !snippets.isEmpty, maxSnippetWords > 0 else { return words }
        var out: [Word] = []
        var i = 0
        while i < words.count {
            var matched: (len: Int, expansion: String, head: String, tail: String)?
            for rule in snippets {
                let n = rule.triggerWords.count
                guard i + n <= words.count else { continue }
                let group = words[i..<(i + n)]
                // Do not bridge across sentence-ending punctuation inside the trigger.
                if group.dropLast().contains(where: { ".?!;:".contains($0.text.last ?? " ") }) { continue }
                var ok = true
                for k in 0..<n {
                    if Self.bare(words[i + k].text) != rule.triggerWords[k] { ok = false; break }
                }
                if ok {
                    let (head, _, _) = Self.split(words[i].text)
                    let (_, _, tail) = Self.split(words[i + n - 1].text)
                    matched = (n, rule.expansion, head, tail)
                    break
                }
            }
            if let m = matched {
                let g = words[i..<(i + m.len)]
                let start = g.first!.start, end = g.last!.end
                let expParts = m.expansion.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
                let keepTail: String = {
                    guard !m.tail.isEmpty else { return "" }
                    if let lastExp = m.expansion.last, ".?!,:;".contains(lastExp) { return "" }
                    return m.tail
                }()
                if expParts.count <= 1 {
                    out.append(Word(text: m.head + m.expansion + keepTail, start: start, end: end, confidence: 1.0))
                } else {
                    for (idx, part) in expParts.enumerated() {
                        let txt = (idx == 0 ? m.head : "") + part + (idx == expParts.count - 1 ? keepTail : "")
                        out.append(Word(text: txt, start: start, end: end, confidence: 1.0))
                    }
                }
                i += m.len
            } else {
                out.append(words[i]); i += 1
            }
        }
        return out
    }

    // MARK: Names and terms

    private func spell(_ words: [Word]) -> [Word] {
        guard !exact.isEmpty else { return words }
        var out: [Word] = [], i = 0
        while i < words.count {
            var best: (score: Double, n: Int, term: String, tail: String)?
            for n in 1...min(longest, words.count - i) {
                let group = words[i..<(i + n)]
                // A mark between two words means they are not one name.
                if group.dropLast().contains(where: { ",.?!;:".contains($0.text.last ?? " ") }) { break }
                let (head, core, tail) = Self.split(group.map(\.text).joined(separator: " "))
                guard head.isEmpty || n == 1 else { continue }
                // Once a name is found, a near miss may not swallow the ordinary word after it ("Pamans he said").
                func greedy() -> Bool { best.map { b in group.dropFirst(b.n).contains { EnglishWords.contains(Self.bare($0.text)) } } ?? false }
                var stem = core, suffix = ""
                if core.hasSuffix("'s") || core.hasSuffix("’s") { stem = String(core.dropLast(2)); suffix = String(core.suffix(2)) }
                let k = Self.key(stem)
                if let entry = exact[k] {
                    // Never glue multiple spoken words into a single-word identifier/acronym when any spoken word is a
                    // pronoun, auxiliary, preposition, or determiner ("I am" != IAM, "is empty" != isEmpty, "sign up" != SignUp),
                    // and never glue multiple words into an ALL-CAPS acronym.
                    let forbiddenJoin = n > entry.tokens && (entry.allCaps || group.contains { Self.noJoinFunctionWords.contains(Self.bare($0.text)) })
                    if !forbiddenJoin, best == nil || best!.score > 0 || n > best!.n {
                        best = (0, n, head + Self.matchCase(core, entry.term) + suffix, tail)
                    }
                } else if let m = fuzzy(k, stem, n), best == nil || m.score < best!.score, !greedy() {
                    best = (m.score, n, head + Self.matchCase(core, m.term) + suffix, tail)
                } else if !suffix.isEmpty, let m = fuzzy(Self.key(core), core, n), best == nil || m.score < best!.score, !greedy() {
                    best = (m.score, n, head + Self.matchCase(core, m.term), tail)      // "paman's" is Pamance, misheard
                }
            }
            if let b = best {
                let g = words[i..<(i + b.n)]
                out.append(Word(text: b.term + b.tail, start: g.first!.start, end: g.last!.end,
                                confidence: max(0.9, g.map(\.confidence).min()!)))
                i += b.n
            } else { out.append(words[i]); i += 1 }
        }
        return out
    }

    /// A near miss counts only when it can't be ordinary English: "cloud" stays "cloud" with "Claude" on the list, and "a gem in
    /// town" keeps its words with "gemini" on it. Only a name of several words may be mended when the rest of it was heard
    /// exactly: "whisper flow" → "wispr flow". Anything else ("web view" → "Webvue") has to be listed under "also heard as".
    private func fuzzy(_ k: String, _ phrase: String, _ n: Int) -> (score: Double, term: String)? {
        let id = "\(n) \(phrase)"
        if let known = lock.withLock({ seen[id] }) { return known }
        let found = nearest(k, phrase, n)
        lock.withLock { if seen.count > 4000 { seen.removeAll() }; seen[id] = .some(found) }
        return found
    }
    private func nearest(_ k: String, _ phrase: String, _ n: Int) -> (score: Double, term: String)? {
        let c = Array(k)
        guard english, c.count >= 4, c.count <= 50 else { return nil }      // "ordinary" can only be told for English
        let heard = phrase.lowercased().split(separator: " ").map(String.init)
        let ordinary = heard.allSatisfy { EnglishWords.contains(Self.bare($0)) }
        if ordinary && n == 1 { return nil }
        var sounds: [String]?, best: (Double, String)?
        for e in keys where e.key.count >= 4 && n <= e.tokens + 1 && n >= max(1, e.tokens - 1) {
            if ordinary {
                guard e.tokens == n else { continue }
                let pairs = zip(heard.map(Self.key), e.words), same = pairs.filter { $0 == $1 }.count
                guard same > 0, pairs.allSatisfy({ $0 == $1 || Self.soundex($0) == Self.soundex($1) }) else { continue }
            }
            let long = Double(max(c.count, e.key.count))
            guard Double(abs(c.count - e.key.count)) <= max(2, long * 0.25) else { continue }
            let d = Double(Self.distance(c, e.key)) / long
            guard d <= 0.3, Self.firstSound(c[0]) == Self.firstSound(e.key[0]) else { continue }   // "to Webvue" is not "Webvue"
            if sounds == nil { sounds = Self.sounds(k) }
            let score = zip(sounds!, e.sounds).contains(where: ==) ? d * 0.3 : d
            if score < 0.18, best == nil || score < best!.0 { best = (score, e.term) }
        }
        return best
    }

    // MARK: Helpers

    static func isFunctionWord(_ s: String) -> Bool { noJoinFunctionWords.contains(bare(s)) }
    static func bare(_ s: String) -> String { s.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.symbols)) }
    static func key(_ s: String) -> String { String(String.UnicodeScalarView(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })) }
    static func capitalised(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    /// How a term sounds when it is read out: "webvue.com" → "webvue dot com", "T3 Code" → "T three Code".
    static func spokenForms(_ all: [String]) -> [String] {
        let digits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        var out: [String] = []
        for s in all {
            let t = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !t.isEmpty, t.count <= 50 else { continue }
            out.append(t)
            if t.contains(where: { ".@&".contains($0) }) {
                out.append(t.replacingOccurrences(of: ".", with: " dot ").replacingOccurrences(of: "@", with: " at ")
                    .replacingOccurrences(of: "&", with: " and ").split(separator: " ").joined(separator: " "))
            }
            if t.filter(\.isNumber).count == 1, let i = t.firstIndex(where: \.isNumber), let d = t[i].wholeNumberValue, d < 10 {
                out.append((t[..<i] + " \(digits[d]) " + t[t.index(after: i)...]).split(separator: " ").joined(separator: " "))
            }
        }
        return out
    }
    private static func split(_ s: String) -> (String, String, String) {
        let marks = Set(",.?!;:\"()“”…")
        let head = s.prefix { marks.contains($0) }
        let rest = s.dropFirst(head.count)
        let tail = String(rest.reversed().prefix { marks.contains($0) }.reversed())
        return (String(head), String(rest.dropLast(tail.count)), tail)
    }
    /// Your spelling wins; a term written in small letters still gets a capital at the start of a sentence.
    private static func matchCase(_ heard: String, _ term: String) -> String {
        guard term == term.lowercased(), heard.first?.isUppercase == true, !term.contains(where: { ".@".contains($0) }) else { return term }
        return capitalised(term)
    }
    private static func firstSound(_ c: Character) -> Character {
        switch c { case "k", "q": "c"; case "p": "f"; case "z": "s"; case "j": "g"; default: c }
    }
    /// Many accents don't speak the r in "super", so "Superbase" sounds exactly like "Supabase".
    private static func sounds(_ s: String) -> [String] { [soundex(s), soundex(String(s.prefix(1) + s.dropFirst().filter { $0 != "r" }))] }
    static func soundex(_ s: String) -> String {
        let map: [Character: Character] = ["b": "1", "f": "1", "p": "1", "v": "1", "c": "2", "g": "2", "j": "2", "k": "2", "q": "2", "s": "2",
                                           "x": "2", "z": "2", "d": "3", "t": "3", "l": "4", "m": "5", "n": "5", "r": "6"]
        guard let f = s.first else { return "" }
        var out = String(f), last = map[f]
        for ch in s.dropFirst() where out.count < 4 {
            let m = map[ch]
            if let m, m != last { out.append(m) }
            last = m
        }
        return out
    }
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in 1...a.count {
            var prev = row[0]; row[0] = i
            for j in 1...b.count { let up = row[j]; row[j] = min(up + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1)); prev = up }
        }
        return row[b.count]
    }
}

/// Is this an ordinary English word? Looks it up in the Mac's own word list, which stays on disk.
public enum EnglishWords {
    private static let file = try? Data(contentsOf: URL(fileURLWithPath: "/usr/share/dict/words"), options: .alwaysMapped)
    private static let extra: Set<String> = [
        "app", "apps", "online", "internet", "website", "email", "emails", "video", "videos", "okay", "ok", "laptop", "blog", "podcast",
        "standup", "standups", "roadmap", "changelog", "onboarding", "workflow", "workflows", "dashboard", "dashboards",
        "webhook", "webhooks", "backend", "frontend", "fullstack", "codebase", "workspace", "workspaces",
        "username", "password", "login", "logout", "signup", "checkout", "screenshot", "screenshots", "dropdown", "sidebar",
        "navbar", "toolbar", "tooltip", "popup", "plugin", "plugins", "readme", "config", "configs", "repo", "repos",
        "todo", "todos", "sync", "async", "inbox", "timeline", "checklist", "milestone", "milestones", "sprint", "sprints",
        "backlog", "deploy", "deploys", "deployed", "deploying", "debug", "refactor", "refactoring", "bookmark", "bookmarks",
        "don't", "can't", "won't", "isn't", "aren't", "wasn't", "weren't", "hasn't", "haven't", "hadn't",
        "doesn't", "didn't", "couldn't", "wouldn't", "shouldn't", "mustn't", "mightn't", "shan't", "ain't",
        "it's", "that's", "there's", "here's", "what's", "who's", "where's", "when's", "why's", "how's", "let's", "he's", "she's",
        "i'm", "i've", "i'll", "i'd", "we're", "we've", "we'll", "we'd", "you're", "you've", "you'll", "you'd",
        "they're", "they've", "they'll", "they'd", "he'd", "he'll", "she'd", "she'll", "it'll", "it'd", "that'll", "there'll",
        "who've", "who'll", "who'd", "y'all"
    ]
    private static let suffixes: [(String, [String])] = [
        ("'s", [""]), ("'ve", [""]), ("'re", [""]), ("'ll", [""]), ("'d", [""]), ("n't", [""]),
        ("ies", ["y"]), ("es", ["", "e"]), ("s", [""]), ("ed", ["", "e"]), ("ing", ["", "e"]), ("er", ["", "e"]), ("est", ["", "e"]), ("ly", [""])
    ]

    public static func contains(_ raw: String) -> Bool {
        let w = raw.lowercased().replacingOccurrences(of: "’", with: "'")
        guard w.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "'") }) else { return false }
        if extra.contains(w) || find(w, caseSensitive: false) { return true }
        var stems: [String] = []
        for (end, puts) in suffixes where w.hasSuffix(end) && w.count > end.count + 2 {
            let s = String(w.dropLast(end.count))
            stems += puts.map { s + $0 }
            if let l = s.last, s.dropLast().last == l { stems.append(String(s.dropLast())) }   // running → run
        }
        return stems.contains { find($0, caseSensitive: false) }
    }

    /// True only when the exact lowercase form exists in `/usr/share/dict/words` (so proper nouns like "Tuesday", "Paris", "English" return false).
    public static func containsExactLowercase(_ raw: String) -> Bool {
        let w = raw.lowercased().replacingOccurrences(of: "’", with: "'")
        guard w.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "'") }) else { return false }
        if extra.contains(w) || find(w, caseSensitive: true) { return true }
        var stems: [String] = []
        for (end, puts) in suffixes where w.hasSuffix(end) && w.count > end.count + 2 {
            let s = String(w.dropLast(end.count))
            stems += puts.map { s + $0 }
            if let l = s.last, s.dropLast().last == l { stems.append(String(s.dropLast())) }
        }
        return stems.contains { find($0, caseSensitive: true) }
    }

    private static func find(_ w: String, caseSensitive: Bool) -> Bool {
        guard let file else { return false }
        let want = Array(w.utf8)
        return file.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> Bool in
            var lo = 0, hi = p.count
            while lo < hi {
                var a = (lo + hi) / 2
                while a > lo && p[a - 1] != 10 { a -= 1 }
                var b = a; while b < p.count && p[b] != 10 { b += 1 }
                var c = 0, i = 0
                while c == 0 {
                    let rawX: UInt8 = a + i < b ? p[a + i] : 0
                    let x: UInt8 = rawX >= 65 && rawX <= 90 ? rawX + 32 : rawX
                    let y: UInt8 = i < want.count ? want[i] : 0
                    if x == 0 && y == 0 {
                        if !caseSensitive { return true }
                        // Verify exact byte match (all lowercase) on this or adjacent duplicate lines
                        if matchExact(p, a, b, want) { return true }
                        // Check previous/next line in case both capitalized and lowercase entries exist
                        var prevEnd = a - 1
                        while prevEnd > 0 {
                            var prevStart = prevEnd
                            while prevStart > 0 && p[prevStart - 1] != 10 { prevStart -= 1 }
                            if !matchCaseInsensitive(p, prevStart, prevEnd, want) { break }
                            if matchExact(p, prevStart, prevEnd, want) { return true }
                            prevEnd = prevStart - 1
                        }
                        var nextStart = b + 1
                        while nextStart < p.count {
                            var nextEnd = nextStart
                            while nextEnd < p.count && p[nextEnd] != 10 { nextEnd += 1 }
                            if !matchCaseInsensitive(p, nextStart, nextEnd, want) { break }
                            if matchExact(p, nextStart, nextEnd, want) { return true }
                            nextStart = nextEnd + 1
                        }
                        return false
                    }
                    c = Int(x) - Int(y); i += 1
                }
                if c < 0 { lo = b + 1 } else { hi = a }
            }
            return false
        }
    }

    private static func matchExact(_ p: UnsafeRawBufferPointer, _ a: Int, _ b: Int, _ want: [UInt8]) -> Bool {
        guard b - a == want.count else { return false }
        for i in 0..<want.count { if p[a + i] != want[i] { return false } }
        return true
    }

    private static func matchCaseInsensitive(_ p: UnsafeRawBufferPointer, _ a: Int, _ b: Int, _ want: [UInt8]) -> Bool {
        guard b - a == want.count else { return false }
        for i in 0..<want.count {
            let ch = p[a + i]
            let low: UInt8 = ch >= 65 && ch <= 90 ? ch + 32 : ch
            if low != want[i] { return false }
        }
        return true
    }
}
