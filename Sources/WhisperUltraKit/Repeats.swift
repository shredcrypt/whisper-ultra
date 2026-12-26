import Foundation

/// Words said twice by accident: "I, I think", "the the app", "I want to, I want to build", "th- the". Repeats that mean something stay:
/// "very very good", "no, no, no", "again and again and again", "555 555 1234", "I know, I know". Only for English.
enum Repeats {
    typealias Word = LiveTranscript.Word

    /// Said twice on purpose, or good English: "had had", "that that", "long, long time", "much much better", "knock knock".
    private static let meant: Set<String> = [
        "had", "that", "is", "was", "will", "do", "can", "bye", "no", "yes", "yeah", "nope", "yep", "yup", "her", "him", "his", "in", "on", "up", "out", "go",
        "there", "here", "very", "so", "too", "really", "ha", "haha", "oh", "ok", "okay", "blah", "yada", "wait", "stop", "bang", "boom", "hey", "hello", "hi",
        "please", "thanks", "sorry", "never", "ever", "more", "work", "knock", "tick", "cheers", "right", "well", "good", "nice", "come", "look", "listen",
        "way", "super", "many", "big", "little", "tiny", "huge", "long", "old", "far", "great", "bad", "same", "extra", "real", "deep", "easy",
    ]
    /// Words that leave a sentence hanging. Said again after a pause, the first one was a false start.
    private static let hanging: Set<String> = [
        "the", "a", "an", "my", "our", "your", "their", "and", "but", "or", "because", "if", "we", "they", "he", "she", "i",
        "i'm", "i've", "i'll", "i'd", "we're", "we've", "we'll", "we'd", "they're", "they've", "they'll", "he's", "she's", "it's", "that's", "there's", "you're", "you've", "you'll",
        "what's", "let's", "gonna", "wanna", "whether",
    ]
    /// These too, but they can also end a sentence ("I saw you, you looked great"): only right at the start of one, or at the end of a longer repeat.
    private static let hangingAtStart: Set<String> = [
        "it", "you", "this", "that", "so", "to", "of", "for", "with", "at", "from", "by", "in", "on", "as", "when", "what", "how", "why", "where", "who", "which", "then", "than", "into", "about",
        "is", "are", "was", "were", "am", "be", "do", "does", "did", "don't", "doesn't", "didn't", "can", "can't", "could", "would", "should", "will", "won't", "have", "has", "had", "not", "just", "like", "also", "even", "maybe",
    ]
    /// "Better than she, she said", "such as they are, they are fine": the first one ends its part of the sentence. So does "So do I, I think".
    private static let endsThere: Set<String> = ["than", "as", "what", "whatever", "who", "whoever", "wherever", "however"]
    private static let chants: Set<String> = ["thank", "thanks", "please", "hey", "wait", "no", "yes", "yeah", "okay", "ok", "come", "let's", "go", "oh", "bye", "good", "blah", "hello"]

    private static func bare(_ s: String) -> String { Polish.bare(s).replacingOccurrences(of: "’", with: "'") }
    private static func isNumber(_ w: String) -> Bool { w.contains(where: \.isNumber) || Polish.isNumber(w) }

    static func run(_ words: [Word]) -> [Word] {
        guard words.count >= 2 else { return words }
        var w = cutOff(words), b = w.map { bare($0.text) }, i = 0
        // From left to right; after something was taken out the same place is looked at again ("I, I, I think").
        while i < w.count {
            var n = min(8, (w.count - i) / 2), found = false
            while n > 0 {
                if b[i] == b[i + n], b[i..<(i + n)] == b[(i + n)..<(i + 2 * n)], slip(w, b, i, n) {
                    let first = w[i], capital = first.text.first?.isUppercase == true && (n > 1 || w[i + 1].text.first?.isLowercase == true)
                    w.removeSubrange(i..<(i + n)); b.removeSubrange(i..<(i + n))
                    if capital { w[i].text = Polish.capitalised(w[i].text) }
                    // A pause between the two can have given the second one a capital that does not belong there.
                    else if first.text.first?.isLowercase == true, w[i].text.first?.isUppercase == true { w[i].text = w[i].text.prefix(1).lowercased() + w[i].text.dropFirst() }
                    w[i].start = first.start
                    if n == 1 { w[i].confidence = max(w[i].confidence, first.confidence) }
                    found = true; break
                }
                n -= 1
            }
            if !found { i += 1 } else { i = max(0, i - 1) }
        }
        return w
    }

    /// Are the `n` words from `i`, which are said again right after, a slip of the tongue?
    private static func slip(_ w: [Word], _ b: [String], _ i: Int, _ n: Int) -> Bool {
        let one = b[i..<(i + n)]
        guard !one.contains(""), !one.allSatisfy(isNumber) else { return false }
        // Nothing but the last word may be followed by a mark: "yes, sir yes, sir" is no slip.
        guard !w[i..<(i + n - 1)].contains(where: { ",.?!;:…".contains($0.text.last ?? " ") }) else { return false }
        guard n == 1 || !w[(i + n)..<(i + 2 * n - 1)].contains(where: { ",.?!;:…".contains($0.text.last ?? " ") }) else { return false }
        let mark = w[i + n - 1].text.last.flatMap { ",.?!;:…—–-".contains($0) ? $0 : nil }
        let starts = i == 0 || ",.?!;:…—–".contains(w[i - 1].text.last ?? " ")
        let last = b[i + n - 1], before = i > 0 ? b[i - 1] : ""

        if n == 1 {
            switch mark {
            case nil:
                if ["in", "on", "is", "was"].contains(last), starts, i + 2 < w.count { return true }
                if meant.contains(last) { return false }
                // "I told you you could", "when I got to it it was gone": one ends its part, the other starts the next.
                if ["you", "it"].contains(last), ["tell", "told", "to", "into", "with", "of", "about", "see", "saw", "got", "get", "gave", "give", "show", "showed", "know", "knew", "hope", "do", "did", "than", "as"].contains(before) { return false }
                // Names stay ("Bora Bora"), and so does a word said three times ("work work work").
                if hanging.contains(last) || hangingAtStart.contains(last) { return true }
                if w[i].text.first?.isUppercase == true, w[i + 1].text.first?.isUppercase == true { return false }
                return !(i + 2 < b.count && b[i + 2] == last) && !(i > 0 && before == last)
            case ",", "…", "—", "–", "-":
                if endsThere.contains(before) || last == "i" && ["do", "did", "am", "was", "have", "had", "can", "could", "will", "would", "should", "said", "says", "nor"].contains(before) { return false }
                if hanging.contains(last) { return true }
                return starts && hangingAtStart.contains(last) && !["so", "do", "not", "like", "that"].contains(last)
            case ".": return ["the", "a", "an", "my", "our", "your", "and", "because"].contains(last)
            default: return false
            }
        }
        // "again and again and again", "step by step by step", "day by day"
        if before == last || one.first == last { return false }
        let joins: Set<String> = ["and", "by", "or", "after"]
        if joins.contains(last) || last == "to" && before == "from" || last == "on" && one.contains("so") { return false }
        if mark == ",", endsThere.contains(before) || endsThere.contains(b[i]) && !hanging.contains(last) { return false }
        if n == 2, chants.contains(b[i]), !hanging.contains(last) { return false }
        let openEnd = hanging.contains(last) || hangingAtStart.contains(last)
        if joins.contains(b[i]), !openEnd { return false }                 // "a little worse and a little worse and a little worse"
        // Said again and then nothing more: that is stress ("I love you I love you"), not a new start.
        let goesOn = i + 2 * n < w.count && !",.?!;:…".contains(w[i + 2 * n - 1].text.last ?? " ")
        switch mark {
        case nil: return goesOn || openEnd || (n >= 3 && !starts)
        case ",", "…", "—", "–", "-": return goesOn && (openEnd || n >= 3)
        case ".": return goesOn && (hanging.contains(last) || ["to", "of", "with"].contains(last))
        default: return false
        }
    }

    /// "th- the", "re- the redesign": a word broken off and then said in full. "Pre- and post-launch" stays.
    private static func cutOff(_ words: [Word]) -> [Word] {
        guard words.contains(where: { "-–—".contains($0.text.last ?? " ") && $0.text.count > 1 }) else { return words }
        var out: [Word] = [], raise = false
        for (i, w) in words.enumerated() {
            let part = bare(w.text)
            if "-–—".contains(w.text.last ?? " "), !part.isEmpty, part.count <= 8, !["pre", "post", "non", "anti", "self", "multi", "semi"].contains(part),
               words[(i + 1)...].prefix(4).contains(where: { let n = bare($0.text); return n.hasPrefix(part) && n.count > part.count }) {
                raise = raise || w.text.first?.isUppercase == true && (out.last.map { ".?!".contains($0.text.last ?? " ") } ?? true)
                continue
            }
            var w = w
            if raise { w.text = Polish.capitalised(w.text); raise = false }
            out.append(w)
        }
        return out
    }
}
