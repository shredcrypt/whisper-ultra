import Foundation

/// "twenty five" → "25", "ten percent" → "10%", "twenty twenty six" → "2026". Numbers below ten stay words, and so does
/// everything that is not plainly one number ("seventy third", "hundreds", "seven fifteen"). A plain time of day is written as one:
/// "at six thirty" → "at 6:30", and "one point five million" → "1.5 million".
enum Numbers {
    private static let small = ["zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
                                "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19]
    private static let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
    /// Words that belong to the number before them, so that the whole of it stays as it was said: "seventy third", "ten thousands".
    private static let endings: Set<String> = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth", "thirteenth", "fourteenth",
                                               "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth", "thirtieth", "fortieth", "fiftieth", "sixtieth", "seventieth", "eightieth", "ninetieth",
                                               "hundredth", "thousandth", "millionth", "billionth", "half", "halves", "quarters", "thirds", "fourths", "fifths", "sixths", "eighths", "tenths", "hundredths", "thousandths",
                                               "tens", "twenties", "thirties", "forties", "fifties", "sixties", "seventies", "eighties", "nineties", "hundreds", "thousands", "millions", "billions"]
    private static let decades = ["hundreds": 0, "tens": 10, "twenties": 20, "thirties": 30, "forties": 40, "fifties": 50, "sixties": 60, "seventies": 70, "eighties": 80, "nineties": 90]
    private static func ends(_ w: String) -> Bool { parts(w).last.map(endings.contains) ?? false }

    static func run(_ words: [LiveTranscript.Word]) -> [LiveTranscript.Word] {
        guard words.contains(where: { parts(Polish.bare($0.text)).first.map(isStart) ?? false }) else { return words }
        var out: [LiveTranscript.Word] = [], i = 0, lastTime = -9     // where the last time of day went
        while i < words.count {
            if let n = clock(words, i, linked: lastTime == out.count - 2) {
                lastTime = out.count
                let last = words[i + n.count - 1]
                out.append(.init(text: n.text + mark(last.text), start: words[i].start, end: last.end, confidence: words[i..<(i + n.count)].map(\.confidence).min()!))
                i += n.count; continue
            }
            if let n = decimal(words, i) {
                let last = words[i + n.count - 1]
                out.append(.init(text: n.text + mark(last.text), start: words[i].start, end: last.end, confidence: words[i..<(i + n.count)].map(\.confidence).min()!))
                i += n.count; continue
            }
            if let n = decade(words, i) {
                let last = words[i + n.count - 1]
                out.append(.init(text: n.text + mark(last.text), start: words[i].start, end: last.end, confidence: words[i..<(i + n.count)].map(\.confidence).min()!))
                i += n.count; continue
            }
            // Numbers side by side that do not make one number are better left as they were said.
            let run = side(words, i)
            if run > 0 { out += words[i..<(i + run)]; i += run; continue }
            guard isStart(Polish.bare(words[i].text)), let hit = read(words, i) else { out.append(words[i]); i += 1; continue }
            var end = i + hit.count, text = hit.text
            var mark = mark(words[end - 1].text)
            if mark.isEmpty, end < words.count, Polish.bare(words[end].text) == "percent" {
                text += "%"; mark = self.mark(words[end].text); end += 1
            }
            out.append(.init(text: text + mark, start: words[i].start, end: words[end - 1].end, confidence: words[i..<end].map(\.confidence).min()!))
            i = end
        }
        return out
    }
    private static func mark(_ s: String) -> String { String(s.reversed().prefix { ",.?!;:".contains($0) }.reversed()) }

    /// How many words from here are numbers said side by side ("ten fifteen", "five five five"), or 0 when they make one number.
    private static func side(_ words: [LiveTranscript.Word], _ at: Int) -> Int {
        var end = at
        func number(_ i: Int) -> Bool { i < words.count && isStart(Polish.bare(words[i].text)) }
        guard number(at) else { return 0 }
        var pieces = 0
        while number(end) {
            let n = max(1, read(words, end)?.count ?? 1)
            end += n; pieces += 1
            if !mark(words[end - 1].text).isEmpty { break }
            if end < words.count, ["oh", "o"].contains(Polish.bare(words[end].text)), number(end + 1) { end += 1; pieces += 1 }
        }
        return pieces > 1 ? end - at : 0
    }
    /// "nineteen nineties" → "1990s", "eighteen hundreds" → "1800s".
    private static func decade(_ words: [LiveTranscript.Word], _ at: Int) -> (count: Int, text: String)? {
        var p = parts(Polish.bare(words[at].text)), n = 1
        if p.count == 1, at + 1 < words.count, mark(words[at].text).isEmpty { p += parts(Polish.bare(words[at + 1].text)); n = 2 }
        guard p.count == 2, let century = small[p[0]] ?? tens[p[0]], (13...20).contains(century), let d = decades[p[1]] else { return nil }
        return (n, "\(century * 100 + d)s")
    }
    /// "three point two", "one point five million", "twenty point five percent".
    private static func decimal(_ words: [LiveTranscript.Word], _ at: Int) -> (count: Int, text: String)? {
        func w(_ i: Int) -> String { i < words.count ? Polish.bare(words[i].text) : "" }
        func open(_ i: Int) -> Bool { mark(words[i].text).isEmpty }
        guard isStart(w(at)) else { return nil }
        let whole = read(words, at) ?? (1, String(small[w(at)] ?? 0))
        var i = at + whole.count
        guard open(i - 1), w(i) == "point", open(i), !whole.text.contains(" ") else { return nil }
        i += 1
        var digits = ""
        while let d = small[w(i)], d < 10 { digits += String(d); i += 1; if !open(i - 1) { break } }
        guard !digits.isEmpty, !(open(i - 1) && isStart(w(i))) else { return nil }
        if open(i - 1), w(i) == "percent" { return (i + 1 - at, "\(whole.text).\(digits)%") }
        if open(i - 1), ["thousand", "million", "billion"].contains(w(i)) { return (i + 1 - at, "\(whole.text).\(digits) \(w(i))") }
        return (i - at, "\(whole.text).\(digits)")
    }
    /// "at six thirty", "six thirty pm", "from nine oh five to ten fifteen".
    private static func clock(_ words: [LiveTranscript.Word], _ at: Int, linked: Bool) -> (count: Int, text: String)? {
        func w(_ i: Int) -> String { i >= 0 && i < words.count ? Polish.bare(words[i].text) : "" }
        func open(_ i: Int) -> Bool { i < words.count && mark(words[i].text).isEmpty }
        guard let hour = small[w(at)], (1...12).contains(hour), open(at) else { return nil }
        var n = 2, oh = false; let minute: Int
        if ["oh", "o"].contains(w(at + 1)), open(at + 1), let m = small[w(at + 2)], (1...9).contains(m) { minute = m; n = 3; oh = true }
        else if let m = small[w(at + 1)], m >= 10 { minute = m }
        else {
            let p = parts(w(at + 1))
            guard let first = p.first, let t = tens[first], t <= 50 else { return nil }
            if p.count == 2, let u = small[p[1]], (1...9).contains(u) { minute = t + u }
            else if p.count > 1 { return nil }
            else if open(at + 1), let u = small[w(at + 2)], (1...9).contains(u) { minute = t + u; n = 3 }
            else { minute = t }
        }
        let after = open(at + n - 1) ? w(at + n) : ""
        // "around two fifty" can be a price, so it stays in words. More numbers, or something that is counted: not a time.
        if isStart(after) || ["hundred", "thousand", "million", "billion", "percent", "point", "minute", "minutes", "second", "seconds", "hour", "hours", "day", "days", "week", "weeks", "month", "months",
                              "year", "years", "dollar", "dollars", "buck", "bucks", "euro", "euros", "pound", "pounds", "cent", "cents", "people", "times", "page", "pages", "k", "kilos", "grams", "degrees", "each", "per", "apiece", "a"].contains(after) { return nil }
        if after.contains("-") { return nil }
        let said = ["am", "pm", "a.m", "p.m", "a.m.", "p.m."].contains(after)
        let previous = w(at - 1)
        guard said || (linked && ["to", "and", "or"].contains(previous)) || ["at", "until", "till", "before", "after", "since"].contains(previous) || (oh && ["by", "around", "from"].contains(previous)) else { return nil }
        return (n, "\(hour):" + (minute < 10 ? "0" : "") + "\(minute)")
    }
    private static func parts(_ s: String) -> [String] { s.split(separator: "-").map(String.init) }
    private static func isStart(_ s: String) -> Bool { let p = parts(s); return !p.isEmpty && p.allSatisfy { small[$0] != nil || tens[$0] != nil } }

    /// The longest number that starts at `at`, or nil when it is better left as words.
    private static func read(_ words: [LiveTranscript.Word], _ at: Int) -> (count: Int, text: String)? {
        var total = 0, group = 0, i = at, lastKind = 0      // 0 nothing, 1 unit/teen, 2 tens, 3 hundred, 4 thousand and up
        var first: Int?                                      // "twenty" of "twenty twenty six"
        var scale = "", ended = false
        loop: while i < words.count, !ended {
            let raw = words[i].text, w = Polish.bare(raw)
            var kind = lastKind, g = group, t = total, f = first
            if w == "and", lastKind == 3 || lastKind == 4, i + 1 < words.count, isStart(Polish.bare(words[i + 1].text)), !raw.hasSuffix(",") { i += 1; continue }
            if w == "hundred", lastKind == 1, group > 0, group < 100 { g = group * 100; kind = 3 }
            else if let m = ["thousand": 1_000, "million": 1_000_000, "billion": 1_000_000_000][w], group > 0, scale.isEmpty || m < 1_000_000 {
                if m >= 1_000_000 { scale = w; i += 1; break loop }     // "two million" → "2 million"
                t = total + group * m; g = 0; kind = 4
            } else if isStart(w) {
                for p in parts(w) {
                    if let n = small[p] {
                        if kind == 1 || (kind == 2 && (n > 9 || n == 0)) { break loop }     // "five six" are two numbers
                        g += n; kind = 1
                    } else if let n = tens[p] {
                        if kind == 1 || kind == 2 {
                            guard f == nil, t == 0, g == 19 || g == 20 else { break loop }     // a year
                            f = g; g = n
                        } else { g += n }
                        kind = 2
                    }
                }
            } else { break }
            lastKind = kind; group = g; total = t; first = f
            i += 1
            if ",.?!;:".contains(raw.last ?? " ") { ended = true }
        }
        let value = (first ?? 0) * 100 + total + group
        // "one hundred and first" stays in words as a whole, like "seventy third".
        let next = i < words.count && Polish.bare(words[i].text) == "and" && lastKind >= 3 ? i + 1 : i
        if !ended, next < words.count, ends(Polish.bare(words[next].text)) { return (i - at, words[at..<i].map(\.text).joined(separator: " ")) }
        guard value >= 10 || !scale.isEmpty, i > at else { return nil }
        // "nineteen twelve", "twenty ten": a year said in two halves.
        let text = value >= 10_000 ? value.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US"))) : String(value)
        return (i - at, scale.isEmpty ? text : text + " " + scale)
    }
}
