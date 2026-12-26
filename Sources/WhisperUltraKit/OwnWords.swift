import Foundation

/// Names and unusual words that somebody says again and again, found in what was heard before. Nobody has to add or correct anything:
/// a name that came out clearly in two recordings helps in the third one, where the café was too loud to be sure.
/// It only listens for them (see `CohereHints`); nothing that was heard clearly is replaced.
public enum OwnWords {
    public static let most = 60
    /// Below this the model was guessing, and a guess is no word of somebody's.
    static let sure: Float = 0.6

    /// The words worth listening for, the most used first. `skip`: what is in the dictionary already, or was thrown out by hand.
    public static func find(_ notes: [VoiceNote], skip: Set<String> = []) -> [String] {
        struct Seen { var spelled: [String: Int] = [:], count = 0 }
        var seen: [String: Seen] = [:], small = Set<String>()
        for n in notes where n.guest != true && (n.others ?? 0) == 0 {
            let fixed = n.full ?? n.meant
            let words = fixed.map { $0.split(whereSeparator: \.isWhitespace).map { LiveTranscript.Word(text: String($0), start: 0, end: 0, confidence: 1) } } ?? n.raw
            guard Polish.isEnglish(words.map(\.text), language: n.language) else { continue }
            var here = Set<String>(), begins = true
            for w in words {
                let starts = begins
                begins = w.text.last.map { ".!?:\"”".contains($0) } ?? false
                guard let t = name(w.text) else { continue }
                if t.first!.isLowercase { small.insert(t.lowercased()); continue }
                let inner = t.dropFirst().contains(where: \.isUppercase)
                guard !starts || inner, w.confidence >= sure, !EnglishWords.containsExactLowercase(t), !ContextPolish.commonCapitalizedStopwords.contains(t.lowercased()), !here.contains(t.lowercased()) else { continue }
                here.insert(t.lowercased())
                // Typed by hand is worth more than heard once.
                seen[t.lowercased(), default: Seen()].count += fixed == nil ? 1 : 2
                seen[t.lowercased()]!.spelled[t, default: 0] += 1
            }
        }
        var all = seen.filter { !small.contains($0.key) && !skip.contains($0.key) }.map { (key: $0.key, count: $0.value.count, text: $0.value.spelled.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key) }
        all.sort { ($1.count, $0.key) < ($0.count, $1.key) }
        // "Leucadia" once and "Leocadia" five times is one name, misheard once.
        var out: [(key: String, count: Int, text: String)] = []
        for w in all where w.count >= 2 && !out.contains(where: { $0.count >= w.count * 3 && alike($0.key, w.key) }) { out.append(w) }
        return out.prefix(most).map(\.text)
    }
    /// "Leocadia's," → "Leocadia". Nil for numbers, addresses and anything short.
    private static func name(_ raw: String) -> String? {
        var t = raw.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols))
        for s in ["'s", "’s"] where t.hasSuffix(s) { t.removeLast(2) }
        return t.count >= 3 && t.count <= 30 && t.allSatisfy(\.isLetter) ? t : nil
    }
    private static func alike(_ a: String, _ b: String) -> Bool {
        Polish.soundex(a) == Polish.soundex(b) || Polish.distance(Array(a), Array(b)) * 3 <= max(a.count, b.count)
    }
}
