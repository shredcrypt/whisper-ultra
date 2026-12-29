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
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
        "eleventh", "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth", "thirtieth"
    ]
    private static let weekdayWords: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "today", "tomorrow", "yesterday"
    ]
    private static let monthWords: Set<String> = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"
    ]
    // MARK: Does the new wording really replace the old one?

    enum Kind { case number, day, dayPart, month, clock }
    static func kind(_ word: String) -> Kind? {
        let w = bare(word).trimmingCharacters(in: CharacterSet(charactersIn: "$€£%"))
        if numberWords.contains(w) || w.utf8.contains(45) && isTens(w) { return .number }
        if let f = w.first, f.isNumber, w.allSatisfy({ $0.isNumber || ":.,".contains($0) }) || ["st", "nd", "rd", "th"].contains(String(w.drop { $0.isNumber })) { return .number }
        if weekdayWords.contains(w) || ["tonight", "now", "later"].contains(w) { return .day }
        if monthWords.contains(w) { return .month }
        if ["morning", "afternoon", "evening", "night", "noon", "midnight"].contains(w) { return .dayPart }
        if ["am", "pm", "a.m", "p.m", "o'clock", "o’clock"].contains(w) { return .clock }
        return nil
    }
    /// "thirty-five"
    private static func isTens(_ w: String) -> Bool { let p = w.split(separator: "-").map(String.init); return p.count == 2 && Swaps.Text.tens.contains(p[0]) && Swaps.Text.units.contains(p[1]) }
    static func isNumber(_ word: String) -> Bool { kind(word) == .number }
    /// A day, a month, a time or a number.
    static func isPlan(_ word: String) -> Bool { kind(word) != nil }
    static func isMonthOrDay(_ word: String) -> Bool { weekdayWords.contains(bare(word)) && !["today", "tomorrow", "yesterday"].contains(bare(word)) || monthWords.contains(bare(word)) }
    static func isPlural(_ w: String) -> Bool { w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") }
    /// In the middle of a sentence a capital is enough to make it a name ("Bob Smith").
    static func isNameLike(_ w: String) -> Bool { w.first(where: \.isLetter)?.isUppercase == true && !isFunctionWord(w) && kind(w) == nil && !bare(w).hasPrefix("i'") && !bare(w).hasPrefix("i’") }
    static func isName(_ word: String) -> Bool {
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
    /// Natural sentence-level self-correction phrases handled when `smartEdits` is enabled.
    private static let sentenceCorrections: [[String]] = [
        ["scratch", "that"], ["scrap", "that"], ["never", "mind"]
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

    /// `last`: this is the final text, not a preview. Then the whole of it is also read by `Tidy`: a preview still ends in half a thought.
    public func run(_ words: [Word], last: Bool = false) -> [Word] {
        if let otherLanguage, !Self.isEnglish(words.map(\.text), language: "auto") { return otherLanguage.run(words, last: last) }
        var w = spell(tidied(words, last: last))
        if digits { w = Codes.joined(Numbers.run(Codes.run(w))) }
        if !snippets.isEmpty || !insideSnippets.isEmpty { w = expandSnippets(w) }
        return w
    }

    /// Without what was a slip. Where the clean-up would take out something that was meant, those words stay and it is done once more.
    private func tidied(_ said: [Word], last: Bool) -> [Word] { let w = settled(said, last: last).clean; return smartEdits ? Unsure.bareDay(said, w) : w }
    private func settled(_ said: [Word], last: Bool) -> (said: [Word], clean: [Word]) {
        var said = said
        if smartEdits, english { for k in Unsure.bothStand(said) { said[k].kept = true } }
        var w = cleaned(said, last: last)
        if smartEdits { w = Unsure.bareName(said, w) }
        guard smartEdits else { return (said, w) }
        for _ in 0..<4 {
            let stay = Unsure.held(said, w).filter { !said[$0].kept }
            guard !stay.isEmpty else { break }
            for k in stay { said[k].kept = true }
            w = Unsure.bareName(said, cleaned(said, last: last))
        }
        return (said, w)
    }
    private func cleaned(_ words: [Word], last: Bool) -> [Word] {
        let said = words
        let words = corrected(smartEdits ? Unsure.toldTwice(Stays.guarded(Stays.guarded(words, Unsure.otherTime), Unsure.newThing)) : words)
        var w = Stays.guarded(han.map { h in words.map { var x = $0; x.text = h.spell(x.text); return x } } ?? words, obeyCue)
        w = Self.brokenOff(w, Stays.guarded(w, dropFillers))
        if !fillers.isEmpty, w.contains(where: { $0.text.contains("呃") || $0.text.contains("額") || $0.text.contains("额") }) {
            w = w.compactMap { var x = $0; x.text = Chinese.withoutHesitation(x.text); return x.text.contains { !$0.isPunctuation && !$0.isWhitespace } || $0.text == x.text ? x : nil }
        }
        if smartEdits { w = Stays.guarded(w, Repeats.run) }
        if smartEdits, last { w = Stays.guarded(w, Tidy.shared.clean) }
        // "I'd like a coffee, no, a tea, no milk."
        if english, said.count > w.count {
            for k in w.indices.dropLast() where w[k].text.last?.isLetter == true && Self.bare(w[k + 1].text) == "no" {
                if let j = said.firstIndex(where: { $0.start == w[k + 1].start && Self.bare($0.text) == "no" }), j > 0, let p = said[..<j].last(where: { !["um", "uh", "er", "erm", "uhm", "hmm"].contains(Self.bare($0.text)) }), p.start == w[k].start, p.text.last == ",", said[j - 1].start == p.start || said[j].text.last == "," { w[k].text += "," }
            }
        }
        // "Can we move it to, hmm, let's say next week?"
        if english, words.count > w.count { for k in w.indices.dropLast(2) where ["let's", "let’s"].contains(Self.bare(w[k + 1].text)) && Self.bare(w[k + 2].text) == "say" && ["to", "at", "for", "on", "in", "by", "around", "from", "with"].contains(Self.bare(w[k].text)) && w[k].text.last?.isLetter == true { w[k].text += "," } }
        return w
    }

    /// Without what was taken back out loud, and without looking for the word aloud.
    private func corrected(_ words: [Word]) -> [Word] {
        guard smartEdits else { return words }
        guard words.count > 200 else { return correctedPart(words) }
        // A long dictation goes piece by piece, so the last slip in it is put right like the first. No piece begins with what takes the one before it back.
        var out: [Word] = [], a = 0
        while a < words.count {
            let far = min(words.count, a + 150)
            var z = words.count - a <= 200 ? words.count : (a + 80..<far).last { Self.cuts(words, $0) }.map { $0 + 1 } ?? far
            if z < words.count, z == far, !Self.cuts(words, z - 1) { z = (far..<words.count).first { Self.cuts(words, $0) }.map { $0 + 1 } ?? words.count }
            out += correctedPart(Array(words[a..<z])); a = z
        }
        return out
    }
    private static let takesBack: Set<String> = ["no", "nope", "sorry", "actually", "wait", "scratch", "strike", "oh", "oops", "or", "i", "um", "uh", "er", "erm", "hmm", "well", "correction", "delete", "undo", "forget", "make", "rather", "not", "hang", "hold", "never", "that's", "that’s", "ignore", "cancel", "remove", "start", "and", "but"]
    /// A sentence ends here, and the next one stands on its own.
    private static func cuts(_ words: [Word], _ k: Int) -> Bool {
        guard k + 1 < words.count, ".?!".contains(words[k].text.last ?? " "), !words[k].text.hasSuffix("..") else { return false }
        return !takesBack.contains(bare(words[k + 1].text)) && bare(words[k + 1].text).count > 1
    }
    private func correctedPart(_ words: [Word]) -> [Word] {
        let run = { (w: [Word]) in Self.closed(w, Stays.guarded(Stays.marked(self.english ? Stays.guarded(Stays.own(w)) { Swaps.run(Aloud.run(Swaps.withReason(Slips.putRight($0)))) } : w)) { Repair.run(Tidy.carried($0)) }) }
        let out = run(words), quotes = Stays.quotes(words)
        guard english, quotes > 1, quotes % 2 == 0, Stays.quotes(out) % 2 == 1 else { return out }
        // "\"You first,\" said Tom. \"No, you first,\" said Lina.": two people, and neither takes the other's words back.
        var all: [Word] = [], s = 0
        for k in words.indices where k == words.count - 1 || Repair.ends(words[k]) {
            let part = Array(words[s...k]), new = run(part)
            all += Stays.quotes(new) % 2 == Stays.quotes(part) % 2 ? new : part
            s = k + 1
        }
        return all
    }

    /// "a red car, no, not red, blue." is "a blue car.": the end of a sentence stays its end. "On Saturday, actually Sunday, the weather's better." keeps its last comma.
    private static func closed(_ before: [Word], _ after: [Word]) -> [Word] {
        guard after.count < before.count else { return after }
        var out = after, j = 0
        for k in after.indices where after[k].text.count > 1 && after[k].text.last == "," {
            // The word that comes next was the first of a sentence, or nothing comes next.
            if k + 1 < after.count { while j < before.count, before[j].start < after[k + 1].start { j += 1 } } else { j = before.count }
            guard j > 0, j == before.count || before[j].start == after[k + 1].start && after[k + 1].text.first?.isUppercase == true, let m = before[j - 1].text.last, ".?!".contains(m) else { continue }
            out[k].text = after[k].text.dropLast() + String(m)
        }
        // "It's in Berlin, no, Munich, a big hall near the station.", but "Give Tom, no, Lee, the keys."
        func aside(_ k: Int) -> Bool {
            let from = (0..<k).last { Repair.ends(after[$0]) }.map { $0 + 1 } ?? 0, b = after[from...(k + 1)].map { Self.bare($0.text) }
            return ["a", "an", "the"].contains(b[b.count - 1]) && !Self.isFunctionWord(b[b.count - 2]) && Self.bare(before[j - 1].text) == b[b.count - 2] && b.count > 3 && !(k + 2 < after.count && ["day", "week", "month", "year", "night", "piece", "person", "head"].contains(Self.bare(after[k + 2].text))) && !b.contains { ["give", "gave", "send", "sent", "show", "tell", "bring", "buy", "get", "make", "hand", "pass", "lend", "offer", "teach", "pay", "ask", "read", "write", "leave", "call", "is", "are", "was", "were", "wish", "owe", "times"].contains($0) }
        }
        // "90 euros for the hotel, breakfast included", "four years, mostly on night shifts"
        func adds(_ k: Int) -> Bool {
            let b = after[k..<min(after.count, k + 2)].map { Self.bare($0.text) }
            return ["mostly", "mainly", "usually", "including", "ideally", "preferably", "especially"].contains(b[0]) || b.count > 1 && ["included", "excluded"].contains(b[1])
        }
        j = 0
        for k in after.indices.dropLast() where after[k].text.last.map({ $0.isLetter || $0.isNumber }) == true {
            while j < before.count, before[j].start < after[k + 1].start { j += 1 }
            guard j > 0, j < before.count, before[j].start == after[k + 1].start, before[j - 1].text.last == ",", Self.bare(before[j - 1].text) == Self.bare(after[k].text) || Self.isNumber(Self.bare(before[j - 1].text)), Stays.speaks(after, k + 1) || aside(k) || adds(k + 1) else { continue }
            out[k].text += ","
        }
        // "candles, napkins, two, make that three, bottles of lemonade": three bottles.
        for k in after.indices.dropFirst().dropLast(2) where out[k].text.last == "," && Self.isNumber(Self.bare(after[k].text)) && Self.bare(after[k + 2].text) == "of" && Self.isPlural(Self.bare(after[k + 1].text)) {
            if let j = before.firstIndex(where: { $0.start == after[k].start }), j > 0, before[j - 1].start > after[k - 1].start { out[k].text.removeLast() }
        }
        return out
    }

    /// "I wanted to, um, can you call me back?": the pause stays where the one thing ends and the other begins.
    private static func brokenOff(_ before: [Word], _ after: [Word]) -> [Word] {
        guard after.count < before.count, after.count > 3 else { return after }
        var out = after
        for k in 1..<(after.count - 2) where ["to", "should", "could", "would", "might"].contains(bare(after[k].text)) && after[k].text.last?.isLetter == true {
            guard ["can", "could", "would", "will", "are", "did", "do", "have"].contains(bare(after[k + 1].text)), ["you", "we"].contains(bare(after[k + 2].text)),
                  let j = before.firstIndex(where: { $0.start == after[k + 1].start }), j > 0, before[j - 1].start > after[k].start else { continue }
            out[k].text += ","
        }
        return out
    }

    /// Everything that was said, when a spoken self-correction or the clean-up of doubled words took part of it back. The history keeps it.
    public func takenBack(_ words: [Word]) -> String? {
        if let otherLanguage, !Self.isEnglish(words.map(\.text), language: "auto") { return otherLanguage.takenBack(words) }
        let words = settled(words, last: true).said, after = Stays.guarded(corrected(smartEdits ? Unsure.toldTwice(Stays.guarded(Stays.guarded(words, Unsure.otherTime), Unsure.newThing)) : words), obeyCue)
        if after.count < words.count { return Self.text(words) }
        // Doubled words that may have been meant ("much much better") are kept too; "I I" and "the the" are not worth a line.
        guard smartEdits else { return nil }
        let kept = Stays.guarded(dropFillers(after), Repeats.run)
        if Stays.guarded(kept, Tidy.shared.clean).count < kept.count { return Self.text(words) }
        let b = after.map { Self.bare($0.text) }
        let gone = Stays.guarded(after, Repeats.run).map { Self.bare($0.text) }.difference(from: b).removals
        let meant = gone.contains { if case .remove(_, let w, _) = $0 { w.count >= 4 && !Self.smallWords.contains(w) } else { false } }
        return meant ? Self.text(words) : nil
    }
    private static let smallWords: Set<String> = ["that", "this", "they", "them", "then", "than", "there", "their", "with", "from", "have", "were", "when", "what", "will", "would", "could", "should", "just", "your", "been", "into", "like", "because", "where", "which"]

    /// The words with their spoken lists written as lists, or nil when there is none in them. Only for the final text: a preview that jumps between lines cannot be read.
    public func list(_ words: [Word]) -> String? {
        if let otherLanguage, !Self.isEnglish(words.map(\.text), language: "auto") { return otherLanguage.list(words) }
        if lists, english, let w = Swaps.Text(words).headings(), let t = written(w), t.contains("\n") { return Lists.withLetters(Lists.after(t), w) }
        if lists, english, let w = Aloud.listed(words), let t = written(w), Self.isList(t) { return Lists.withLetters(Lists.after(t), w) }
        return written(words).map { english ? Lists.withLetters(Lists.after($0), words) : $0 }
    }
    /// "Can you get these from: the chemist, plasters, …": the first of them says where from.
    private static func fromWhere(_ t: String) -> String {
        guard let r = t.range(of: " from:\n- ") else { return t }
        let rest = t[r.upperBound...].split(separator: "\n", omittingEmptySubsequences: false)
        guard rest.count > 3, rest[1].hasPrefix("- "), rest[2].hasPrefix("- "), rest[3].hasPrefix("- ") , let f = rest[0].split(separator: " ").first, ["the", "my", "our", "your"].contains(f.lowercased()), rest[0].split(separator: " ").count < 4, ["these", "following", "this", "stuff", "things", "need"].contains(where: { t[..<r.lowerBound].lowercased().contains($0) }) else { return t }
        return t[..<r.lowerBound] + " from " + f.lowercased() + rest[0].dropFirst(f.count) + ":\n" + rest.dropFirst().joined(separator: "\n")
    }
    /// "Roll: six, six, six" is no list, and nothing on a list ends in the middle: "maybe something for | tea".
    private static func isList(_ t: String) -> Bool {
        let items = t.split(separator: "\n").filter { $0.hasPrefix("- ") }.map { $0.dropFirst(2).lowercased() }
        guard items.count > 1 else { return true }
        // "Things I need: plasters:" with the rest below
        if let h = t.components(separatedBy: "\n- ").first?.split(separator: "\n").last, h.hasSuffix(":"), h.dropLast().contains(": ") { return false }
        // "My goals are modest, sleep, eat and read.", "The tasks are done, the floors, the windows and the sinks."
        if ["modest", "short", "done", "simple", "long", "clear", "easy", "ready", "over", "finished", "small", "big", "huge", "different", "endless", "empty", "full", "tiny", "complete", "ambitious", "strict", "obvious", "few", "many"].contains(items[0]), let h = t.components(separatedBy: "\n- ").first, h.hasSuffix(" are:") || h.hasSuffix(" is:") || h.hasSuffix(" were:") { return false }
        // "The plan is simple: eat, sleep, and repeat.", "Split it three ways: rent, food, and everything else."
        if let h = t.components(separatedBy: "\n- ").first?.lowercased(), !h.contains("\n"), ["simple", "light", "clear", "obvious", "easy", "short", "ways"].contains(where: { h.hasSuffix(" " + $0 + ":") }), items.allSatisfy({ $0.split(separator: " ").count < 5 }) { return false }
        // "There are three things I love about this city, the trams, the markets and the noise."
        if let h = t.components(separatedBy: "\n- ").first?.lowercased(), !h.contains("\n"), h.split(separator: " ").count > 2, ["about", "from", "of", "with", "in"].contains(where: { h.hasSuffix(" " + $0 + ":") }), let f = items[0].split(separator: " ").first, ["the", "this", "that", "my", "your", "our", "his", "her", "their", "these", "those"].contains(String(f)) { return false }
        // "Our code is 4, 8, 16."
        if items.allSatisfy({ $0.allSatisfy { $0.isNumber || " .,".contains($0) } }) { return false }
        // "Three reasons, cost, time and nerves, kept me away.": with the last one it is more than was counted, so the sentence goes on.
        if let h = t.components(separatedBy: "\n- ").first?.split(separator: "\n").last?.lowercased().split(separator: " ").map({ bare(String($0)) }), let n = h.compactMap({ ["two", "three", "four", "five", "six", "seven", "eight", "nine"].firstIndex(of: $0).map { $0 + 2 } ?? Int($0) }).last {
            let all = items.flatMap { $0.components(separatedBy: " and ") }, last = items[items.count - 1].split(separator: " ").first.map(String.init) ?? ""
            if all.count == n + 1, items.dropLast().contains(where: { $0.contains(" and ") }) || items.count == n + 1 && (["nothing", "we", "i", "they", "it", "all", "are", "is", "need", "needs", "make", "makes", "matter", "have", "has"].contains(last) || Tidy.pasts.contains(last) && !isDoingNow(last)) { return false }
        }
        return !(items.count > 2 && Set(items).count == 1) && !(items[0] == "a" && items.contains("b")) && !items[0].hasPrefix("item ") && !items.contains { i in [" for", " of", " the", " a", " an", " and", " or", " my", " your", " our"].contains { i.hasSuffix($0) } }
    }
    private static func isDoingNow(_ w: String) -> Bool { Kinds.isDoing(w) && !w.hasSuffix("ed") }
    private func written(_ words: [Word]) -> String? {
        // "new line" and "new paragraph", said out loud
        if lists, let x = Self.joinedUp(words), var t = found(x.0) {
            if let old = x.2 { for (a, z) in [("The ", "That "), ("the ", "that ")] { t = t.replacingOccurrences(of: a + old, with: z + old) } }
            return x.1.isEmpty ? t : t + "\n\n" + (list(x.1) ?? Self.text(x.1))
        }
        if lists, let t = Lists.shaped(words) { return t }
        if lists, let parts = Lists.broken(words) ?? Lists.nextLines(words) { return parts.map { $0.isEmpty ? "" : list($0) ?? Self.text($0) }.joined(separator: "\n") }
        guard lists else { return nil }
        return found(words)
    }
    /// "…, and a small brush. Oh, and masking tape.", "…, leeks, that's it. Can you check …": the last one was said after a full stop, and what closes the list is not in it.
    private static func joinedUp(_ words: [Word]) -> ([Word], [Word], String?)? {
        let b = words.map { bare($0.text).replacingOccurrences(of: "’", with: "'") }
        func plain(_ k: Int, _ m: String) -> Word { var x = words[k]; while let l = x.text.last, ",.?!;:…".contains(l), x.text.count > 1 { x.text.removeLast() }; x.text += m; return x }
        for i in b.indices where i > 4 {
            let s = (0..<(i - 1)).last { Repair.ends(words[$0]) }.map { $0 + 1 } ?? 0
            guard words[s..<i].filter({ $0.text.last == "," }).count > 1 else { continue }
            if b[i] == "oh", Repair.ends(words[i - 1]), i + 2 < b.count, b[i + 1] == "and", let r = (i + 2..<b.count).first(where: { Repair.mark(words[$0]) != nil }), Repair.ends(words[r]), words[r].text.last != "?", r - i < 7,
               !b[(i + 2)...r].contains(where: { Self.subjectPronouns.contains($0) || Tidy.helpers.contains($0) || $0.contains("'") }), !Lists.isChore(b[i + 2]) || b[i + 2].hasSuffix("ing") {
                // The list was read already: one more line for it.
                if let d = (0..<i).last(where: { b[$0] == "dash" }), d > 1, i - d < 9, b[d - 1] == "line", b[d - 2] == "new" {
                    var line = Array(words[..<i]); line += words[(d - 2)...d]; line += words[(i + 2)...r]
                    return (line, r + 1 < b.count ? Array(words[(r + 1)...]) : [], nil)
                }
                var all = Array(words[..<i]); all[i - 1] = plain(i - 1, ",")
                if let a = (s..<i).last(where: { b[$0] == "and" }), Repair.mark(words[a - 1]) == ",", i - a < 6 { all.remove(at: a) }
                return (all + words[(i + 1)...r], r + 1 < b.count ? Array(words[(r + 1)...]) : [], nil)
            }
            if ["that's", "that"].contains(b[i]), words[i - 1].text.last == ",", let z = b[i] == "that" ? (i + 3 < b.count && b[i + 1] == "is" ? i + 2 : nil) : (i + 1 < b.count ? i + 1 : nil), ["it", "all", "everything"].contains(b[z]), Repair.ends(words[z]) {
                var all = Array(words[..<i]); all[i - 1] = plain(i - 1, ".")
                return (all, Array(words[(z + 1)...]), nil)
            }
        }
        // "two lemons and that cheese you like"
        if let i = b.indices.dropLast(3).last(where: { b[$0] == "and" && b[$0 + 1] == "that" }), i > 4, words[i - 1].text.last != ".", let r = (i..<b.count).first(where: { Repair.mark(words[$0]) != nil }), Repair.ends(words[r]), r - i < 8, r - i > 3, b[(i + 3)...r].contains(where: { Self.subjectPronouns.contains($0) }), !isFunctionWord(b[i + 2]) {
            var all = Array(words[...r]); all[i + 1].text = "the"
            return (all, Array(words[(r + 1)...]), words[i + 2].text)
        }
        return nil
    }
    private func found(_ words: [Word]) -> String? {
        for f in [Lists.shaped, Lists.text, Lists.steps, Tidy.shared.list, Lists.talked] { if let t = f(words).map(Self.fromWhere), Self.isList(t) { return t } }
        return nil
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
            // "The kid said, scratch that, and we all laughed": those words were said by someone.
            if smartEdits, let phrase = matchedSentence, i > 0, ["said", "says", "say", "goes", "like", "called"].contains(Self.bare(words[i - 1].text)), i + phrase.count < words.count, ["and", "so", "but"].contains(Self.bare(words[i + phrase.count].text)) { out += words[i..<(i + phrase.count)]; i += phrase.count; continue }
            if let phrase = matchedSentence {
                // "We leave on the third, scratch that, on the fourth" only takes the end back, not the whole sentence.
                let next = i + phrase.count
                if smartEdits, phrase != ["never", "mind"], next < words.count, let l = out.last?.text.last, !".?!".contains(l), nextChunkCount(from: next, stopAtComma: true) > 0 {
                    let from = out.lastIndex { ".?!".contains($0.text.last ?? " ") }.map { $0 + 1 } ?? 0, b = out[from...].map { Self.bare($0.text) }
                    let repl = words[next..<(next + nextChunkCount(from: next, stopAtComma: true))].map(\.text)
                    let again = repl.count > 1 && repl[0] == repl[0].lowercased() && !Self.isFunctionWord(repl[0])      // "Remind me to buy milk, scratch that, buy bread"
                    let drop = again && b.contains(Self.bare(repl[0])) ? b.count - b.lastIndex(of: Self.bare(repl[0]))! : ["on", "at", "in", "to", "for", "from", "with", "by", "after", "before", "until"].contains(Self.bare(repl[0])) ? b.lastIndex(of: Self.bare(repl[0])).map { b.count - $0 }
                        : repl.count <= 3 && b.count > repl.count && repl.contains(where: { Self.kind($0) != nil }) ? Self.replaces(out[from...].map(\.text), repl) : nil
                    // "The wifi password is sunflower, scratch that, it's marigold now" → "The wifi password is marigold now"
                    if ["it's", "it’s", "they're", "they’re"].contains(Self.bare(repl[0])), repl.count > 1, let v = b.lastIndex(where: { ["is", "are"].contains($0) }), v > 0, v < b.count - 1 {
                        out.removeLast(b.count - v - 1); i = next + 1
                        continue
                    }
                    if let drop, drop < b.count {
                        out.removeLast(drop); i = next
                        continue
                    }
                }
                // "I'm thinking pasta for dinner, scratch that, sushi": nobody can tell what gives way, so all of it stays to be seen.
                if smartEdits, next < words.count, !out.isEmpty {
                    let new = words[next..<(next + nextChunkCount(from: next))].map { Self.bare($0.text) }
                    if !new.isEmpty, new.count <= 5, !new.contains(where: { Self.subjectPronouns.contains($0) || $0.contains("'") || $0.contains("’") || Tidy.helpers.contains($0) }), !Kinds.isDoing(new[0]) || new.count == 1 { out += words[i..<next]; i = next; continue }
                }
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

                    // "Order the blue lamp, actually no, order it in black": without the first half nobody would know what "it" is.
                    let points = repl.count > 1 && ["it", "them", "him", "her"].contains(Self.bare(repl[1])) && !clause.dropFirst().prefix(1).contains { Self.bare($0) == Self.bare(repl[1]) }
                    if boundaryBefore, !points, Self.startsAgain(clause, repl) {
                        // Full clause restart: "Meet at 3, wait no, meet at 4." / "Send it to Bob, actually no, send it to Alice."
                        out.removeSubrange(clauseStart..<out.count)
                        raise = true
                        i = afterIdx
                        continue scan
                    }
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

    /// "ummm", "uhhhh", "errr", "hmmm": the same sounds, only longer.
    private func isFiller(_ b: String) -> Bool {
        if fillers.contains(b) { return true }
        guard english, !fillers.isEmpty, b.count > 1, b != cue.first, let f = b.first, "uehm".contains(f) else { return false }
        return ["er", "erm", "uhum"].contains(b) || b.count > 3 && (b.dropFirst().allSatisfy { $0 == "m" } && "uehm".contains(f) || b.dropFirst().allSatisfy { $0 == "h" } && f == "u" || b.hasPrefix("er") && b.dropFirst().allSatisfy { $0 == "r" })
    }
    /// "you know," with a pause on both sides, and nothing more to it.
    private func knows(_ words: [Word], _ i: Int) -> Bool {
        guard smartEdits, i + 2 < words.count, Self.bare(words[i].text) == "you", words[i].text.last?.isLetter == true, Self.bare(words[i + 1].text) == "know", words[i + 1].text.last == "," else { return false }
        return i == 0 || ".?!".contains(words[i - 1].text.last ?? " ") ? ["i", "we", "he", "she", "they", "it", "the", "it's", "it’s", "i'm", "i’m", "we're", "we’re", "there's", "there’s"].contains(Self.bare(words[i + 2].text)) : words[i - 1].text.last == ","
    }
    private func dropFillers(_ words: [Word]) -> [Word] {
        guard !fillers.isEmpty, words.contains(where: { isFiller(Self.bare($0.text)) }) || smartEdits && words.indices.contains(where: { knows(words, $0) }) else { return words }
        let held = english ? Held.marks(words) : [Bool](repeating: false, count: words.count)
        var out: [Word] = [], raise = false, skip = 0
        for (i, w) in words.enumerated() {
            if skip > 0 { skip -= 1; continue }
            // "You know, we should just call her", "the thing is, you know, it's expensive"
            if knows(words, i), !held[i], !held[i + 1] {
                let starts = out.last.map { ".?!".contains($0.text.last ?? " ") } ?? true
                if starts { raise = true } else if words[i + 1].text.last != ",", let m = words[i + 1].text.last, ".?!".contains(m) { out[out.count - 1].text.removeLast(); out[out.count - 1].text.append(m) }
                else if !starts, out.last?.text.last == ",", !keepsPause(out, words, i + 2) { out[out.count - 1].text.removeLast() }
                skip = 1; continue
            }
            guard isFiller(Self.bare(w.text)), !held[i] else {
                var w = w
                if raise { w.text = Self.capitalised(w.text); raise = false }
                out.append(w); continue
            }
            // "eleven, uh, eleven euros"
            if smartEdits, english, let l = out.last, i + 1 < words.count, Self.bare(l.text) == Self.bare(words[i + 1].text), !".?!".contains(l.text.last ?? " "), !".?!".contains(w.text.last ?? " ") || w.text.hasSuffix(".."), !held[i + 1], !held[i - 1], l.text.count > 1 || ["i", "a"].contains(Self.bare(l.text)), !["very", "really", "so", "no", "yes"].contains(Self.bare(l.text)) {
                raise = raise || l.text.first?.isUppercase == true && out.dropLast().last.map { ".?!".contains($0.text.last ?? " ") } ?? true
                out.removeLast(); continue
            }
            // "three hundred um four hundred" are two numbers, not one.
            if smartEdits, english, let l = out.last, Repair.large.contains(Self.bare(l.text)), l.text.last?.isLetter == true, let k = words[(i + 1)...].firstIndex(where: { !Self.isNumber(Self.bare($0.text)) }) ?? (i + 1 < words.count ? words.count : nil), words[(i + 1)..<k].contains(where: { Repair.large.contains(Self.bare($0.text)) }), Self.bare(words[k - 1].text) == Self.bare(l.text) || out.count > 1 && Self.bare(out[out.count - 2].text) == Self.bare(words[i + 1].text) { out[out.count - 1].text += ","; continue }
            let startsSentence = out.last.map { ".?!".contains($0.text.last ?? " ") } ?? true
            if startsSentence { raise = raise || w.text.first?.isUppercase == true; continue }
            if w.text.hasSuffix("..") || w.text.hasSuffix("…") {      // "Well, uh... we tried."
                if out.last?.text.last?.isLetter == true, !Self.isFunctionWord(Self.bare(out[out.count - 1].text)), !["what", "who", "how", "why", "when", "where", "which"].contains(Self.bare(out[out.count - 1].text)) { out[out.count - 1].text += "," }
                else if out.last?.text.last == ",", !keepsPause(out, words, i + 1) { out[out.count - 1].text.removeLast() }
            } else if let mark = w.text.last, ".?!".contains(mark) {       // "I think so um." keeps its full stop
                if let l = out.last?.text.last, ",;:".contains(l) { out[out.count - 1].text.removeLast() }
                out[out.count - 1].text.append(mark)
            } else if w.text.last == ",", out.last?.text.last == ",", !keepsPause(out, words, i + 1) { out[out.count - 1].text.removeLast() }
        }
        return out
    }
    /// "Apples, um, bananas" and "If you're around, uh, call me" keep one of the two commas; "I, um, think" and "the report, uh, is ready" keep none.
    private static func mark(_ w: Word) -> Bool { w.text.last.map { ",.?!;".contains($0) } ?? false }
    /// "Click save, uh, close the window, and restart", "opens the file, uh, reads every line, and closes it", "She sings, um, dances, and plays the drums."
    private func goesOn(_ line: [String], _ last: String, _ words: [Word], _ n: Int) -> Bool {
        guard n + 1 < words.count, !Self.isFunctionWord(last), !Tidy.helpers.contains(last) else { return false }
        let next = Self.bare(words[n].text), after = Self.bare(words[n + 1].text)
        let does = { (w: String) in w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") && Kinds.isDoing(String(w.dropLast())) || w.count > 4 && w.hasSuffix("es") && Kinds.isDoing(String(w.dropLast(2))) }
        let did = { (w: String) in w.count > 4 && w.hasSuffix("ed") || Tidy.pasts.contains(w) }
        let and = (n + 1..<max(n + 1, min(words.count - 1, n + 14))).first { Self.bare(words[$0].text) == "and" && Self.mark(words[$0 - 1]) }.map { Self.bare(words[$0 + 1].text) }
        let start = line.first { !["please", "then", "first", "and", "now", "just", "to"].contains($0) } ?? ""
        if Lists.isChore(start), line.count > 1, line.last != start, Lists.isChore(next), ["the", "a", "an", "my", "your", "our", "it", "them", "all", "every", "this", "that"].contains(after) { return true }
        guard let and else { return false }
        if does(next), does(and), line.dropFirst().contains(where: does) { return true }
        return did(next) && did(and) && line.dropFirst().contains(where: did)
    }
    /// After these the next clause still belongs to the one before: "I was hoping, um, we could".
    private static let trailing: Set<String> = ["said", "thought", "knew", "heard", "hoped", "guessed", "felt", "wished", "told", "believed", "meant", "say", "think", "know", "hope", "guess", "feel", "wish", "believe", "mean", "wanted", "asked", "asking", "hoping", "thinking", "saying", "wondering", "guessing", "wishing", "feeling", "telling", "sure", "glad", "afraid", "sorry", "happy", "worried", "certain", "aware", "sad", "surprised", "scared", "way", "time", "reason", "thing", "things", "everything", "day", "place", "person", "one", "ones", "moment", "minute", "see", "saw", "seen", "suggest", "suggested", "reckon", "remember", "forgot", "noticed", "mentioned", "decided", "promised", "agreed"]
    private func keepsPause(_ out: [Word], _ words: [Word], _ n: Int) -> Bool {
        guard let l = out.last, n < words.count else { return false }
        let next = Self.bare(words[n].text), last = Self.bare(l.text)
        // "It looks like, um, rain", "stuff like, um, passwords"
        if last == "like", out.count > 1, out[out.count - 2].text.last?.isLetter == true, ["look", "looks", "looked", "feel", "feels", "felt", "sound", "sounds", "sounded", "taste", "tastes", "smell", "smells", "seem", "seems", "stuff", "things", "something", "someone", "anything", "people", "places"].contains(Self.bare(out[out.count - 2].text)) { return false }
        let after = n + 1 < words.count ? Self.bare(words[n + 1].text) : ""
        if next == "so", last.contains("'") || last.contains("’"), Self.subjectPronouns.contains(String(last.prefix { $0 != "'" && $0 != "’" })) { return false }
        if ["maybe", "perhaps", "but", "because", "so", "although", "which", "not"].contains(next) { return last != "rather" && (!Self.isFunctionWord(last) || next == "but" || last == "no") }
        if english {
            let since = (0..<(out.count - 1)).last { ",.?!;:…".contains(out[$0].text.last ?? " ") }.map { $0 + 1 } ?? 0, line = out[since...].map { Self.bare($0.text).replacingOccurrences(of: "’", with: "'") }
            let someone = Self.subjectPronouns.contains(String(next.prefix { $0 != "'" && $0 != "’" })), quote = "\"“'‘".contains(words[n].text.first ?? " ")
            // "the ladder until, um, I don't know, until May", "a coupon code and then, um, changes the quantity"
            if ["until", "till", "for", "in", "at", "about"].contains(last), next == "i", ["don't", "don’t"].contains(after) { return true }
            let full = line.joined(separator: " "), start = since == 0 || ".?!…".contains(out[since - 1].text.last ?? " ")
            // "First of all, um, thank you", "You know what, um, forget it", "I said not yet, um, there's a difference", "Unless you object, um, I'll book it"
            if start, ["first of all", "you know what", "last but not least", "by the way", "to be honest", "for the record", "in any case", "between you and me", "for now", "one more thing"].contains(full) || line[0] == "unless" && line.count > 2 && !Self.isFunctionWord(last) && someone { return true }
            // "Wait, um, is that today?", "No, no, no, um, you're holding it upside down.", "not A, um, the A buzzer is dead"
            if line == ["wait"], start, someone || ["is", "are", "was", "do", "did", "does", "what", "why", "who", "how", "that's"].contains(next) { return true }
            if line == ["no"], since > 0, someone, Self.bare(out[since - 1].text) == "no" { return true }
            if last.count == 1, last != "i", l.text.first?.isUppercase == true, !start || line.count > 1, Swaps.dets.contains(next) { return true }
            if last == "yet", ["there's", "that's", "it's", "there’s", "that’s", "it’s"].contains(next) { return true }
            // "Rule three, uh, have fun"
            if start, line.count == 2, ["rule", "step", "point", "number", "item", "tip", "reason"].contains(line[0]), Self.isNumber(last), !Held.units.contains(next) { return true }
            // "I never, um, said that", "very, very, uh, important", "we've got, um, no sugar", "I'm, um, so sorry"
            if ["never", "always", "very", "really", "so", "got", "too"].contains(last), !someone, last != "so" || line.count == 1 && since > 0 { return false }
            if line.count == 1, line[0].contains("'"), Self.subjectPronouns.contains(String(line[0].prefix { $0 != "'" })), ["so", "very", "not", "just", "really", "too"].contains(next) { return false }
            // "no speeches, no, um, fuss"
            if line == ["no"], !start, !Self.isFunctionWord(next), let p = (0..<(since - 1)).last(where: { ",.?!;:…".contains(out[$0].text.last ?? " ") }).map({ $0 + 1 }) ?? (since > 1 ? 0 : nil), Self.bare(out[p].text) == "no" || out[p..<since].contains(where: { Self.bare($0.text) == "no" }), since - p < 7 { return false }
            // "a long, long, um, story"
            if line.count == 1, since > 0, Self.bare(out[since - 1].text) == last, !Self.isFunctionWord(last), Kinds.isThing(next), !Kinds.isThing(last) { return false }
            // "a 50 50, um, chance", "13, um, amp fuses"
            if Self.isNumber(last), !Self.isFunctionWord(next), !Self.isNumber(next), next.count > 2, Kinds.isThing(next), !Kinds.isDoing(next), out.count < 2 || Self.isNumber(Self.bare(out[out.count - 2].text)) || Kinds.isThing(after) { return false }
            // "Marie, uh, feeds the cat", "email, uh, Nadia"
            if line.count == 1, !start, l.text.first?.isUppercase == true, !Self.isFunctionWord(last), next.count > 3, next.hasSuffix("s"), !next.hasSuffix("ss"), Kinds.isDoing(String(next.dropLast())), Swaps.dets.contains(after) || Tidy.places.contains(after) { return false }
            if line.count == 1, ["email", "call", "text", "message", "phone", "ring", "ask", "tell", "invite", "remind", "thank", "pay", "visit"].contains(last), words[n].text.first?.isUppercase == true, Self.isNameLike(words[n].text) { return false }
            if last == "then", line.suffix(2).first == "and", Kinds.isDoing(next) || next.hasSuffix("s") { return false }
            if goesOn(line, last, words, n) { return true }
            // "I'll, um, think about it", "by card, or, uh, is it cash?", "The dogs, uh, bark at night."
            if ["or", "and"].contains(last), out.count > 1 { return false }
            if line.count == 1, line[0].contains("'"), Self.subjectPronouns.contains(String(line[0].prefix { $0 != "'" })), !someone, !Self.isFunctionWord(next) || Tidy.helpers.contains(next) { return false }
            if (2...3).contains(line.count), Swaps.dets.contains(line[0]), last.hasSuffix("s"), !last.hasSuffix("ss"), Kinds.isThing(last), Kinds.isDoing(next), !next.hasSuffix("s"), !Self.mark(words[n]), Tidy.places.contains(after) || Swaps.dets.contains(after) || after == "to" { return false }
            // "The shop was shut, um, we went home."
            if someone, line.count > 2, !Self.isFunctionWord(last), !last.hasSuffix("ly"), !Self.trailing.contains(last), !["what", "how", "why", "if", "when", "where"].contains(line[0]), line.dropFirst().contains(where: { Tidy.helpers.contains($0) || Tidy.pasts.contains($0) || ["is", "are", "was", "were", "am", "has", "have"].contains($0) || $0.count > 4 && $0.hasSuffix("ed") }) || line[0].contains("'") && Self.subjectPronouns.contains(String(line[0].prefix { $0 != "'" })) { return true }
            // "Hey Sam, um, are we still on?"
            if start, line.count == 2, ["hey", "hi", "hello", "dear", "okay", "ok", "thanks", "morning"].contains(line[0]), Self.isNameLike(l.text), !["and", "or", "from"].contains(next) { return true }
            // "I was thinking that, uh, we could go", "Let me think, um, okay so we go"
            if last == "that", someone, out.count > 1, Self.trailing.contains(Self.bare(out[out.count - 2].text)) { return false }
            if ["okay", "ok", "alright", "right"].contains(next), ["so", "then", "let's", "we"].contains(after), !Self.isFunctionWord(last), line.count > 1 { return true }
            // "Wait until, uh, the courier comes", "I'd rather, um, not say", "Some 150, um, people", "takes 10, um, working days", "open, um, at night"
            if ["until", "till", "rather", "than", "quite", "fairly", "pretty"].contains(last) { return false }
            if out.count > 1, Self.isNumber(last) || last.allSatisfy(\.isNumber), next == "people" || Held.units.contains(after) && ["working", "business", "more", "full", "whole", "extra"].contains(next) { return false }
            if next == "at", ["night", "noon", "midnight", "home", "work", "least"].contains(after) { return false }
            // "He said, um, \"No.\"", "the king said, um, bring me the cook"
            if ["said", "say", "says", "were", "was", "read", "asked", "replied"].contains(last), quote || last == "said" && Lists.isChore(next) && ["me", "him", "her", "us", "it", "them"].contains(after) { return true }
            // "Yes, um, that works", "No thank you, uh, I've had plenty", "Whatever you do, um, don't sign"
            if line.count == 1, ["yes", "yeah", "no", "okay"].contains(last) { return true }
            if line.suffix(2) == ["thank", "you"] || line.starts(with: ["no", "matter"]) && line.count > 3 || line == ["whatever", "you", "do"] || next == "otherwise" || next == "no" && words[n].text.last == "." { return true }
            if line.count > 2, line[line.count - 3] == "if", line[line.count - 2] == "you", ["want", "like"].contains(last), someone || Lists.isChore(next) { return true }
            if ["yet", "now", "today"].contains(last), next == "don't" || next == "don’t" { return true }
            if line.count > 2, someone, ["it", "him", "them", "her", "you"].contains(last), after == "said" || line[0] == next && line.count == 3 { return true }
            // "profit is down, um, morale is somewhere in between"
            if (3...4).contains(line.count), ["is", "are", "was", "were"].contains(line[line.count - 2]), after == line[line.count - 2] { return true }
            // "hiring, um, rent, and the party", "I love cooking, um, reading and long walks"
            if last.count > 4, last.hasSuffix("ing"), next.count > 2, !Self.isFunctionWord(next), after == "and", words[n].text.last == "," || next.hasSuffix("ing") { return true }
            // "The thing is, um, sorry is not a word they use."
            if last == "is", ["sorry", "actually", "wait"].contains(next), after == "is" { return true }
            // "Flat 9, um, 90 Harbour Row"
            if out.count > 1, Self.isNumber(last) || last.allSatisfy(\.isNumber), Stays.twoNumbers([Self.bare(out[out.count - 2].text), last] + words[n...].prefix(4).map { Self.bare($0.text) }, 1, 2, pause: { k in k < 2 || n + k - 2 >= words.count ? nil : Repair.mark(words[n + k - 2]) }) { return true }
            // "I have a question, uh, is the office open?", "I need a favour, um, could you water my plants?"
            if Tidy.helpers.contains(next), ["you", "we", "i", "he", "she", "they", "it", "the", "my", "anyone", "anybody", "someone", "there", "this", "that", "your"].contains(after), let z = words[n...].first(where: { ".?!".contains($0.text.last ?? " ") }), z.text.last == "?", out.count > 2, !Self.isFunctionWord(last) || out.count > 3 { return true }
            // "He knocked, um, waited, and left.", "I signed it, uh, dated it, and sent it back."
            let done = { (w: String) in w.count > 4 && w.hasSuffix("ed") || Tidy.pasts.contains(w) }
            if done(next), Self.mark(words[n]) || n + 1 < words.count && Self.mark(words[n + 1]) && ["it", "them", "him", "her"].contains(after), let k = (n + 1..<min(words.count - 1, n + 4)).first(where: { Self.bare(words[$0].text) == "and" }), done(Self.bare(words[k + 1].text)), done(last) || out.count > 1 && done(Self.bare(out[out.count - 2].text)) { return true }
            // "Pack, um, sunscreen, a hat, and water.", "Thanks, um, so much."
            if out.count == 1, ["pack", "bring", "buy", "get", "add", "grab", "order", "call", "send"].contains(last), !Tidy.helpers.contains(next), !Self.subjectPronouns.contains(next), !Lists.isChore(next) { return false }
            if last == "thanks", next == "so" || next == "a", ["much", "lot"].contains(after) || after == "lot" { return false }
            let s = (0..<(out.count - 1)).last { ",.?!;:…".contains(out[$0].text.last ?? " ") }.map { $0 + 1 } ?? 0, said = out[s...].map { Self.bare($0.text) }
            if last == "because" || last == "sure" && next == "that" { return false }
            // "page, um, fifty", "a long, um, sandwich"
            if ["page", "level", "number", "room", "gate", "exit", "extension", "chapter", "option", "floor", "platform", "step", "version"].contains(last), Self.isNumber(next) || words[n].text.first?.isNumber == true || next.count == 1 && next != "i" && next != "a" { return false }
            if last == "not", next == "under", after == "any" { return true }
            if said.count > 1, ["a", "an"].contains(said[said.count - 2]), !Kinds.isThing(last), !Kinds.isDoing(last), EnglishWords.contains(last), Kinds.isThing(next), !Self.isFunctionWord(next) { return false }
            // Two short sentences: "I knocked, um, nobody answered", "He left, uh, she stayed", "Come in, um, sit down", "First we eat, um, then we talk"
            let telling: Set<String> = ["said", "thought", "knew", "heard", "hoped", "guessed", "felt", "wished", "told", "believed", "meant", "say", "think", "know", "hope", "guess", "feel", "wish", "believe", "mean", "wanted", "asked"]
            let who = Self.subjectPronouns.contains(said[0]), person = Self.subjectPronouns.contains(String(next.prefix { $0 != "'" && $0 != "’" }))
            if who, said.count == 2, last == "asked", person, done(after) { return true }
            if ["nobody", "everybody", "everyone", "somebody", "someone", "no"].contains(next), who, done(last), !telling.contains(last), last != "had", next != "no" || !Self.isFunctionWord(after) { if said.count == 2 { return true } }
            if ["nobody", "everybody", "everyone", "somebody", "someone"].contains(next), said.count > 1, !Self.isFunctionWord(last) || last == "out", !telling.contains(last), done(after) || after.count > 3 && after.hasSuffix("s") || Tidy.helpers.contains(after) { return true }
            if said.count == 2, Lists.isChore(said[0]) || said[0] == "sit", ["in", "up", "out", "down", "back"].contains(last), person { return true }
            if said == ["i'm", "done"] || said == ["we're", "done"], Lists.isChore(next) || person { return true }
            if ["sorry", "no"].contains(next), Stays.replying.contains(last), !telling.contains(last) || last == "say" { return true }
            if who, said.count == 2, !Self.isFunctionWord(last), !Tidy.helpers.contains(last), !telling.contains(last), person { return true }
            if said == ["don't", "worry"] || said == ["don’t", "worry"] { return true }
            if said.count == 2, Lists.isChore(said[0]) || ["come", "lock"].contains(said[0]), ["in", "up", "out", "down", "over", "back"].contains(last), Lists.isChore(next) || ["sit", "go"].contains(next) { return true }
            if who, said.count == 3, last == "it", Lists.isChore(next), ["it", "that", "them"].contains(after) { return true }
            if next == "then", said.count > 2, said[0] == "first", !Self.isFunctionWord(last) { return true }
            if ["landed", "arrived"].contains(last), who, next.hasSuffix("ing") { return true }
            if Lists.isChore(last), Lists.isChore(next), Self.mark(words[n]), after == "and", n + 2 < words.count, Lists.isChore(Self.bare(words[n + 2].text)) || Kinds.isDoing(Self.bare(words[n + 2].text)) { return true }
            // "It's done, uh, finally done.", "Three for me, um, four for you."
            if after == last, next.hasSuffix("ly") { return true }
            if !Self.isFunctionWord(after), !after.isEmpty, out.count > 3, !Self.isNumber(after), out.suffix(5).contains(where: { Self.bare($0.text) == after }), out.suffix(5).contains(where: { Self.bare($0.text) == "no" }) { return true }
            // "I have a question, um, about the invoice.", "I need a favour, uh, from you.", "There are three, um, chairs."
            if next == "about" || next == "from" && ["you", "me", "him", "her", "us", "them"].contains(after), ["question", "favour", "favor", "email", "message", "call", "idea", "present", "gift", "letter", "text", "complaint", "note", "reminder"].contains(last) { return false }
            if Self.isNumber(last), next.count > 3, next.hasSuffix("s"), !next.hasSuffix("ss"), Kinds.isThing(next), !Kinds.isDoing(next), out.count > 1, ["are", "were", "need", "have", "had", "want", "got", "buy", "order", "bring", "get"].contains(Self.bare(out[out.count - 2].text)) { return false }
            if Self.isNumber(next), last != "not", out.count > 2, Self.isNumber(Self.bare(out[out.count - 3].text)), after == Self.bare(out[out.count - 2].text) { return true }
            // "It's, um, just slow", "or at least, uh, written permission", "a balance of 4,310, um, pounds", "a function, um, that reverses"
            if ["it's", "that's", "he's", "she's", "they're", "we're", "i'm", "you're", "there's"].contains(last.replacingOccurrences(of: "’", with: "'")) || last == "least" && out.count > 1 && Self.bare(out[out.count - 2].text) == "at" { return false }
            if last.last?.isNumber == true || Self.isNumber(last), Held.units.contains(next) || next == "only" { return false }
            if next == "that", !Tidy.helpers.contains(after), !after.hasPrefix("was"), after != "one", words[n].text.last == "t", Kinds.isDoing(after.hasSuffix("s") ? String(after.dropLast()) : after) || Self.subjectPronouns.contains(after) { return false }
            // "She likes tea, he likes coffee, I like, um, water."
            if last == "like", out.count > 1, Self.subjectPronouns.contains(Self.bare(out[out.count - 2].text)) { return false }
        }
        let s = (0..<(out.count - 1)).last { ",.?!;:…".contains(out[$0].text.last ?? " ") }.map { $0 + 1 } ?? 0, part = out[s...].map { Self.bare($0.text) }
        let first = s == 0 || ".?!…".contains(out[s - 1].text.last ?? " ")
        guard english, !["just", "only", "still"].contains(last), !(next == "at" && n + 1 < words.count && Self.bare(words[n + 1].text) == "all") else { return false }
        let when: Set<String> = ["if", "when", "once", "after", "before", "until", "while", "since", "because", "as", "for", "in", "on", "at"]
        // "The claimant, um, seeks damages", "The client, you know, wants it by June"
        if english, part.count > 1, !Self.isFunctionWord(last), Repair.small.contains(part[part.count - 2]) || part.count == 3 && Repair.small.contains(part[0]), next.count > 3, next.hasSuffix("s"), !next.hasSuffix("ss"), words[n].text.last == "s", n + 1 < words.count, Kinds.isDoing(String(next.dropLast())), !["and", "or"].contains(after),
           !part.dropLast(2).contains(where: { Tidy.helpers.contains($0) || Tidy.pasts.contains($0) }) { return false }
        if first, part.count == 1 { return ["also", "however", "yes", "yeah", "no", "sorry", "thanks", "okay", "ok", "hi", "hey", "hello", "well", "then", "anyway", "finally", "maybe", "today", "tomorrow", "yesterday", "tonight"].contains(last) || !Self.isFunctionWord(last) && !Tidy.helpers.contains(next) }
        if first, part.count > 1, when.contains(part[0]), !["the", "a", "an", "my", "our", "your", "and", "or", "to", "of", "with", "is", "are", "was"].contains(last) { return !Tidy.helpers.contains(next) }
        if ["is", "was"].contains(last), Self.subjectPronouns.contains(next) || next.contains("'") || next.contains("’") { return true }
        // "I called him, um, he didn't answer", "I finished it, um, you can have it back"
        if ["it", "him", "them", "her", "me", "us", "that", "this", "there", "here"].contains(last), part.count > 2, !part.contains(where: { ["told", "tell", "tells", "asked", "promised", "said", "say", "think", "thought", "hope", "guess", "bet", "mean", "sure", "way", "time", "what", "how"].contains($0) }), Self.subjectPronouns.contains(String(next.prefix { $0 != "'" && $0 != "’" })) { return true }
        // "Lock the door behind it, uh, turn off the lights"
        if first, ["it", "him", "them", "her", "me", "us"].contains(last), part.count > 2, Lists.isChore(part[0]), Lists.isChore(next) { return true }
        if Self.isFunctionWord(last) || Tidy.helpers.contains(next) || ["of", "to", "with"].contains(next) { return false }
        if last.hasSuffix("ly"), Self.subjectPronouns.contains(next), !first || part.count > 2 { return true }
        // "I really want, um, a pizza": what comes next belongs to what was said last.
        let k = Kinds.of(out.suffix(12).map(\.text)).last
        return !(k == .verb || last.hasSuffix("ly")) || part.contains(next) || !first && s > 0 && part.count == 1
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
    /// "main.py" keeps its small letter.
    static func capitalised(_ s: String) -> String {
        if let dot = s.prefix(while: { !$0.isWhitespace }).firstIndex(of: "."), dot > s.startIndex, Codes.files.contains(s[s.index(after: dot)...].prefix { $0.isLetter || $0.isNumber }.lowercased()), s[..<dot].allSatisfy({ $0.isLowercase || $0.isNumber || "_-".contains($0) }) { return s }
        return s.prefix(1).uppercased() + s.dropFirst()
    }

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
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }      // a lone smiley has no letters
        var row = Array(0...b.count)
        for i in 1...a.count {
            var prev = row[0]; row[0] = i
            for j in 1...b.count { let up = row[j]; row[j] = min(up + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1)); prev = up }
        }
        return row[b.count]
    }
}

/// Is this an ordinary English word? Looks it up in a list that stays on disk.
public enum EnglishWords {
    /// iOS has no such list, so the keyboard brings the Mac's along (`ios/project.yml`).
    private static let file: Data? = {
        #if os(macOS)
        let u: URL? = URL(fileURLWithPath: "/usr/share/dict/words")
        #else
        let u = Bundle.main.url(forResource: "words", withExtension: nil)
        #endif
        return u.flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }
    }()
    /// Without the list the English clean-up would hardly do anything.
    public static var isThere: Bool { file != nil && contains("cloud") }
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
