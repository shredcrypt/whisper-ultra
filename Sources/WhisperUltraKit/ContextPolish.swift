import Foundation
import NaturalLanguage

/// Pure, testable text intelligence for screen context vocabulary, cursor-aware formatting, and post-paste edit learning.
/// Runs strictly in memory (< 1 ms); nothing extracted from screen text is ever written to disk or logs.
public enum ContextPolish {
    /// Extracts technical identifiers, CamelCase names, acronyms, domains, emails, handles, and proper terms
    /// from the frontmost window title and text around the cursor.
    public static func extractTerms(windowTitle: String, surroundingText: String, limit: Int = 40) -> [String] {
        var out: [String] = []
        var seen: Set<String> = []

        func add(_ raw: String) {
            let t = raw.trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "@._-")))
                .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]{}<>\"'“”‘’"))
            guard t.count >= 2, t.count <= 40, out.count < limit else { return }
            let key = t.lowercased()
            guard !seen.contains(key) else { return }
            seen.insert(key)
            out.append(t)
        }

        func scan(_ text: String) {
            let segments = text.split(whereSeparator: { "/\\|()[]{}<>\"'“”‘’,;:=+—–·•\n\r".contains($0) })
            for segment in segments {
                let tokens = segment.split(whereSeparator: \.isWhitespace).map(String.init)
                for (idx, raw) in tokens.enumerated() {
                    let t = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
                    guard t.count >= 2, t.count <= 40, t.contains(where: \.isLetter) else { continue }
                    let lower = t.lowercased()
                    // 1. Domains, emails, handles (e.g. webvue.com, sam@example.com, @reeshard)
                    if (t.contains(".") || t.contains("@")), !t.hasPrefix("."), !t.hasSuffix("."), t.count >= 4 {
                        add(t)
                        continue
                    }
                    // 2. CamelCase / PascalCase / mixed-case technical identifiers (e.g. WhisperUltraKit, SwiftUI, macOS, T3)
                    let hasUpper = t.contains(where: \.isUppercase)
                    let hasLower = t.contains(where: \.isLowercase)
                    let hasDigit = t.contains(where: \.isNumber)
                    let innerUpper = t.dropFirst().contains(where: \.isUppercase)
                    if (hasLower && innerUpper) || (hasUpper && hasDigit) || (hasLower && hasDigit && t.count <= 16) {
                        add(t)
                        continue
                    }
                    // 3. Acronyms (2-8 uppercase letters) — NEVER extract ordinary English words written in ALL CAPS ("DO", "NOT", "PUSH", "ALL", "TODO").
                    if t.count >= 2, t.count <= 8, t.allSatisfy({ $0.isUppercase || $0.isNumber }), t.contains(where: \.isUppercase) {
                        if Self.knownTechAcronyms.contains(t) || (!EnglishWords.containsExactLowercase(lower) && !commonAllCapsStopwords.contains(t)) {
                            add(t)
                        }
                        continue
                    }
                    // 4. Capitalized non-ordinary words (brand names / people / projects like Pamance, Webvue, Wispr, Reeshard, Lisbon).
                    //    Never extract ordinary English words (even from window titles like "Visual Studio Code" or "Daily Standup")
                    //    so they never hijack normal lowercase speech mid-sentence.
                    if t.first?.isUppercase == true, t.count >= 3, !EnglishWords.containsExactLowercase(lower) {
                        if !commonCapitalizedStopwords.contains(lower) {
                            add(t)
                            if idx + 1 < tokens.count {
                                let next = tokens[idx + 1].trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
                                let nextLow = next.lowercased()
                                if next.first?.isUppercase == true, next.count >= 2, next.count <= 20, next.allSatisfy({ $0.isLetter || $0.isNumber }),
                                   !EnglishWords.containsExactLowercase(nextLow), !commonCapitalizedStopwords.contains(nextLow) {
                                    add("\(t) \(next)")
                                }
                            }
                        }
                    }
                }
            }
        }
        scan(windowTitle.count > 400 ? String(windowTitle.prefix(400)) : windowTitle)
        scan(surroundingText.count > 2000 ? String(surroundingText.prefix(2000)) : surroundingText)
        return out
    }

    private static let knownTechAcronyms: Set<String> = [
        "WER", "RAM", "CPU", "GPU", "ANE", "UI", "UX", "AI", "ML", "OS", "IP", "DB", "CI", "CD",
        "JS", "TS", "PR", "API", "SQL", "CLI", "SDK", "URL", "SSH", "DNS", "LLM", "ASR", "VAD",
        "PCM", "SNR", "FPS", "MCP", "JSON", "HTML", "CSS", "HTTP", "HTTPS", "YAML", "TOML", "UUID",
        "WAV", "PDF", "PNG", "SVG", "JWT", "TLS", "SSL", "TCP", "UDP", "VPN", "VPS", "AWS", "GCP",
        "SEO", "ROI", "KPI", "CTA", "ARR", "MRR", "PRD", "OKR", "FAQ"
    ]

    private static let commonAllCapsStopwords: Set<String> = [
        "OK", "AM", "PM", "NO", "OR", "IN", "ON", "AT", "TO", "OF", "AS", "BY", "IF", "IS", "IT",
        "SO", "UP", "US", "WE", "AN", "BE", "DO", "GO", "HE", "ME", "MY", "TODO", "FIXME", "NOTE", "FYI", "WIP"
    ]

    static let commonCapitalizedStopwords: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december",
        "english", "french", "spanish", "german", "italian", "portuguese", "dutch", "polish", "russian", "japanese", "chinese", "korean",
        "settings", "history", "window", "document", "untitled", "chrome", "safari", "finder", "terminal", "messages", "notes", "mail"
    ]

    /// Adjusts leading space, mid-sentence capitalization, and smart trailing space based on text around the cursor.
    public static func formatForCursor(
        _ rawText: String,
        before: String,
        after: String,
        trailingSpace: Bool,
        preserveCase: Set<String> = [],
        english: Bool = true
    ) -> String {
        guard !rawText.isEmpty else { return rawText }
        var text = rawText
        // A list begins on a line of its own, and nothing is put behind its last line.
        let lines = text.split(separator: "\n"), endsInList = lines.count > 1 && lines.last.map(Lists.isLine) == true
        if lines.count > 1, Lists.isLine(lines[0]) {
            let line = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
            return (line.allSatisfy(\.isWhitespace) ? "" : "\n") + text
        }
        // Said right after a finished list: a new sentence, not more of its last line.
        let above = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).suffix(2)
        if above.count == 2, above.allSatisfy({ Lists.isLine($0) }), before.last?.isWhitespace == false, text.split(separator: " ").count >= 4 {
            text = "\n\n" + text
            return trailingSpace && !endsInList ? text + " " : text
        }
        let trimmedBefore = before.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))

        // 1. Mid-sentence lowercasing: if cursor is mid-sentence (not after sentence-ending punctuation, prompt, bullet, ellipsis, or newline).
        // Small letters are decided with the English word list, so any other language keeps its capitals (German nouns).
        if english, let lastNonSpace = trimmedBefore.last, !".?!…\n\r:;([{\"“‘—–->$%#•›»❯➜→*◦▪‣~|".contains(lastNonSpace), !startsFresh(trimmedBefore) {
            text = lowercaseLeadingWordIfOrdinary(text, before: before, preserveCase: preserveCase)
        }

        // 2. Leading space: add one when pasting directly after a word/punctuation with no space between.
        let needsLeadingSpace: Bool = {
            guard let prev = before.last else { return false }
            if prev.isWhitespace || "([{\"'“‘/-–—\n\r".contains(prev) { return false }
            if let first = text.first, ".,?!;:)]}\"'”’".contains(first) || LiveTranscript.isSpaceless(first) || LiveTranscript.isSpaceless(prev) { return false }
            return true
        }()
        if needsLeadingSpace { text = " " + text }

        // 3. Smart trailing space: skip if the text after the cursor already starts with whitespace or punctuation.
        if trailingSpace, !endsInList, !(text.last.map(LiveTranscript.isSpaceless) ?? false) {
            let nextIsBoundary: Bool = {
                guard let next = after.first else { return false }
                return next.isWhitespace || ".,?!;:)]}\"'”’\n\r".contains(next)
            }()
            if !nextIsBoundary && !text.hasSuffix(" ") { text += " " }
        }
        return text
    }

    /// After "(see above.) ", “Done.” , an emoji, or a list mark like "1)" or "a." a new sentence begins.
    private static func startsFresh(_ before: String) -> Bool {
        let line = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last.map(String.init) ?? before
        if line.range(of: #"^\s*(\d{1,3}|[A-Za-z])[.)]$"#, options: .regularExpression) != nil { return true }
        if let l = before.last, l.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }) { return true }
        let open = before.reversed().drop { "”’)]\"'".contains($0) }.first
        return "”’)]".contains(before.last ?? " ") && open.map { ".?!…".contains($0) } == true
    }

    private static func lowercaseLeadingWordIfOrdinary(_ text: String, before: String, preserveCase: Set<String>) -> String {
        guard let firstChar = text.first, firstChar.isUppercase else { return text }
        let wordEnd = text.firstIndex(where: { $0.isWhitespace }) ?? text.endIndex
        let firstWord = String(text[..<wordEnd])
        let bare = firstWord.trimmingCharacters(in: .punctuationCharacters)
        guard !bare.isEmpty else { return text }

        // Never lowercase "I" or "I'm"/"I've"/"I'll"/"I'd"
        let lower = bare.lowercased()
        if lower == "i" || lower.hasPrefix("i'") || lower.hasPrefix("i’") { return text }
        // Never lowercase acronyms or CamelCase (e.g. "API", "T3", "MacBook", "iPhone")
        if bare.dropFirst().contains(where: \.isUppercase) || bare.contains(where: \.isNumber) { return text }
        // Never lowercase domains/emails
        if bare.contains(".") || bare.contains("@") { return text }
        // Never lowercase dictionary or on-screen context terms that have intentional capitals
        if preserveCase.contains(lower) { return text }
        // Only lowercase if the exact lowercase word exists in the English dictionary (leaves Tuesday, Paris, Reeshard capitalized)
        guard EnglishWords.containsExactLowercase(lower) else { return text }
        // Tag with preceding sentence context so names that are also English words ("tell Grace...", "Ask Will...")
        // are recognized as personal/place/organization names instead of sentence-initial ordinary words.
        let beforeClean = before.trimmingCharacters(in: .whitespaces)
        let contextPrefix: String = {
            if let cut = beforeClean.lastIndex(where: { ".?!\n\r".contains($0) }) {
                return String(beforeClean[beforeClean.index(after: cut)...]).trimmingCharacters(in: .whitespaces)
            }
            return beforeClean
        }()
        let combined = contextPrefix.isEmpty ? text : contextPrefix + " " + text
        let wordIndex = contextPrefix.isEmpty ? combined.startIndex : combined.index(combined.startIndex, offsetBy: contextPrefix.count + 1)
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = combined
        let tag = tagger.tag(at: wordIndex, unit: .word, scheme: .nameType).0
        if tag == .personalName || tag == .placeName || tag == .organizationName { return text }
        // Backup guard for common word-names ("Grace", "Will", "Mark", "May", "Bill", "Hope", "Faith", "Joy", "Chase", "Drew", "Grant", "Lane", "Max", "Ray", "Robin", "Rose", "Summer", "April", "June", "August", "Hunter", "Mason", "Miles", "Reed", "Wade", "Jack", "Pat", "Art", "Bob", "Sue") directly after person-directed verbs.
        if let prevWord = contextPrefix.split(whereSeparator: \.isWhitespace).last.map({ $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }),
           Self.personCueVerbs.contains(prevWord), Self.commonWordNames.contains(lower) {
            return text
        }

        return firstChar.lowercased() + text.dropFirst()
    }

    private static let personCueVerbs: Set<String> = [
        "tell", "ask", "call", "email", "mail", "text", "message", "ping", "dm", "meet", "with", "from", "hi", "hey", "dear", "thanks", "thank"
    ]
    static let commonWordNames: Set<String> = [
        "grace", "will", "mark", "bill", "hope", "faith", "joy", "chase", "drew", "grant", "lane", "max", "ray",
        "robin", "rose", "summer", "april", "june", "august", "may", "hunter", "mason", "miles", "reed", "wade",
        "jack", "pat", "art", "bob", "sue", "frank", "nick", "don", "dan", "dean", "earl", "gene", "glen", "guy",
        "hal", "ira", "jay", "ken", "kit", "lee", "leo", "lou", "mac", "ned", "norm", "paul", "phil", "rob", "rod",
        "roy", "sal", "sam", "sid", "ted", "tim", "tom", "vic", "ann", "eve", "fay", "gail", "iris", "jade", "jean",
        "joan", "kay", "kim", "lily", "mae", "meg", "pam", "pearl", "penny", "ruby", "sage", "sky", "violet"
    ]

    static func tokenizeWords(_ s: String) -> [String] {
        s.split(whereSeparator: \.isWhitespace).compactMap { raw in
            let trimmed = String(raw).trimmingCharacters(in: CharacterSet(charactersIn: ",.?!;:()[]{}<>\"'“”‘’"))
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    static func looksLikeLearnWorthyTerm(_ s: String) -> Bool {
        let parts = s.split(separator: " ").map(String.init)
        guard !parts.isEmpty else { return false }
        if parts.allSatisfy({ commonCapitalizedStopwords.contains($0.lowercased()) }) { return false }
        // Domains, emails, handles, CamelCase, acronyms, hyphenated or non-English terms are always learn-worthy.
        if s.contains(".") || s.contains("@") || s.contains("-") { return true }
        if parts.contains(where: { $0.dropFirst().contains(where: \.isUppercase) || $0.contains(where: \.isNumber) }) { return true }
        if parts.contains(where: { $0.count >= 2 && $0.allSatisfy(\.isUppercase) && !EnglishWords.containsExactLowercase($0.lowercased()) }) { return true }
        // Non-ordinary word (not in lowercase English dictionary and not a day/month/language stopword)
        if parts.contains(where: { !EnglishWords.containsExactLowercase($0.lowercased()) && !commonCapitalizedStopwords.contains($0.lowercased()) }) { return true }
        return false
    }

    static func isPlausibleMishearing(heard: String, fixed: String) -> Bool {
        let a = Array(Polish.key(heard)), b = Array(Polish.key(fixed))
        guard !a.isEmpty, !b.isEmpty else { return false }
        let maxLen = Double(max(a.count, b.count))
        let distRatio = Double(Polish.distance(a, b)) / maxLen
        if distRatio <= 0.60 { return true }
        if Polish.soundex(String(a)) == Polish.soundex(String(b)) { return true }
        if a[0] == b[0] && distRatio <= 0.72 { return true }
        return false
    }
}
