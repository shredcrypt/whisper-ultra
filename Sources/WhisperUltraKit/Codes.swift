import Foundation

/// Numbers that are read out piece by piece or belong to something: a code ("four seven two nine" → "4729"), a phone number, a room ("two B" → "2B"),
/// a date ("the twenty first of March" → "the 21st of March"), an amount ("three dollars fifty" → "$3.50"), an address on the web ("example dot com").
/// Each of them needs its own sign in the words around it. Without one the words stay as they were said.
enum Codes {
    private static let small = ["zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
                                "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19]
    private static let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
    private static let ordinals = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10, "eleventh": 11, "twelfth": 12, "thirteenth": 13, "fourteenth": 14,
                                   "fifteenth": 15, "sixteenth": 16, "seventeenth": 17, "eighteenth": 18, "nineteenth": 19, "twentieth": 20, "thirtieth": 30]
    private static let months = set("january february march april may june july august september october november december")
    private static let thousands = set("hundred thousand million billion")
    /// What a row of digits belongs to: "the door code is ...", "extension ...".
    private static let coded = set("port ports status error code pin passcode password number no extension ext zip postcode postal order flight room id booking reference ref serial tracking invoice ticket account combination")
    private static let between = set("is was it's its are be of number code to as the my your our his her now still changed says reads currently")
    private static let calling = set("call phone number reach text whatsapp dial mobile cell ring contact fax sms telephone landline hotline")
    private static let places = set("room gate apartment apt unit flat suite seat block building house terminal platform bus row section class ward hall studio villa locker bay stand")
    private static let domains = set("com org net io ai co edu gov uk eu xyz gg biz")
    private static let dotted = set("env gitignore dockerignore npmrc zshrc bashrc editorconfig eslintrc prettierrc")
    private static let looseDomains = set("app dev tv info")             // "the blue dot app" is no address
    static let files = set("pdf js ts jsx tsx json csv png jpg jpeg svg gif txt html css docx xlsx pptx md py rb go sh swift kt java php sql yaml yml toml xml ini env log zip mp3 mp4 mov wav")
    private static let mails = set("gmail outlook hotmail yahoo icloud proton protonmail fastmail aol gmx")
    private static let measures = set("megabits megabytes gigabits gigabytes terabytes mbps gbps kbps watts volts amps degrees meters metres kilometers kilometres centimeters centimetres millimeters miles feet inches grams kilos kilograms milligrams milliliters liters litres calories pixels percent dollars euros pounds rupiah rupees yen k")
    private static let roads = set("take taking took on off along join joining joined leave leaving left drive driving drove via up down is junction traffic motorway road towards north south east west and to")
    /// What has versions: "Ubuntu twenty four point oh four".
    private static let versioned = set("version ubuntu debian fedora ios ipados macos android windows linux python node swift java php ruby react xcode postgres mysql release build v")
    private static let ways = set("leaves leave leaving left arrives arrive arriving departs depart departing departure arrival train flight ferry bus boat lands land landing boards board boarding starts start starting begins ends finishes opens closes meet meeting pickup check-in takeoff scheduled sunset sunrise be")
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    private struct Line {
        let words: [LiveTranscript.Word], bare: [String]
        init(_ words: [LiveTranscript.Word]) { self.words = words; bare = words.map { Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") } }
        func w(_ i: Int) -> String { bare.indices.contains(i) ? bare[i] : "" }
        func open(_ i: Int) -> Bool { words.indices.contains(i) && !",.?!;:".contains(words[i].text.last ?? " ") }
        func comma(_ i: Int) -> Bool { words.indices.contains(i) && ",:".contains(words[i].text.last ?? " ") }
        func ends(_ i: Int) -> Bool { !words.indices.contains(i) || ".?!".contains(words[i].text.last ?? " ") }
        func after(_ i: Int) -> String { open(i - 1) ? w(i) : "" }
        func capital(_ i: Int) -> Bool { words.indices.contains(i) && words[i].text.first?.isUppercase == true }
        /// "A", "GA": letters that are read out.
        func letters(_ i: Int) -> String? {
            guard words.indices.contains(i) else { return nil }
            let t = words[i].text.trimmingCharacters(in: .punctuationCharacters)
            return (1...3).contains(t.count) && t.allSatisfy { $0.isASCII && $0.isLetter && $0.isUppercase } ? t : nil
        }
        func has(_ set: Set<String>, before i: Int, _ n: Int) -> Bool {
            var k = i - 1
            while k >= 0, i - k <= n, !ends(k) || k == i - 1 { if set.contains(bare[k]) { return true }; k -= 1 }
            return false
        }
    }
    private typealias Hit = (count: Int, text: String)

    static func run(_ words: [LiveTranscript.Word]) -> [LiveTranscript.Word] {
        let l = Line(words)
        guard l.bare.contains(where: starts) else { return words }
        var out: [LiveTranscript.Word] = [], i = 0
        out.reserveCapacity(words.count)
        while i < words.count {
            guard let hit = web(l, i) ?? digits(l, i) ?? place(l, i) ?? hour(l, i) ?? hundred(l, i) ?? percent(l, i) ?? money(l, i) ?? date(l, i) ?? pair(l, i) else { out.append(words[i]); i += 1; continue }
            let last = words[i + hit.count - 1], said = words[i..<(i + hit.count)]
            out.append(.init(text: hit.text + String(last.text.reversed().prefix { ",.?!;:".contains($0) }.reversed()), start: words[i].start, end: last.end, confidence: said.map(\.confidence).min()!))
            i += hit.count
        }
        return out
    }
    /// After the numbers are written: "80 k" → "80k", "four K" → "4K", "10 x better" → "10x better".
    static func joined(_ words: [LiveTranscript.Word]) -> [LiveTranscript.Word] {
        let l = Line(words)
        guard l.bare.contains(where: { $0 == "k" || $0 == "x" }) else { return words }
        var out: [LiveTranscript.Word] = []
        for i in words.indices {
            let w = l.w(i)
            guard w == "k" || w == "x", l.open(i - 1), let last = out.last, let n = small[l.w(i - 1)].flatMap({ $0 > 0 ? String($0) : nil }) ?? (l.w(i - 1).allSatisfy { $0.isNumber || $0 == "." } ? l.w(i - 1) : nil),
                  !(l.after(i + 1).first?.isNumber ?? false), small[l.after(i + 1)] == nil, tens[l.after(i + 1)] == nil, !["by", "times"].contains(l.w(i - 2)) else { out.append(words[i]); continue }
            let ran = w == "k" && (l.has(set("ran run running race jog jogged jogging walk walked"), before: i - 1, 5) || set("run race walk jog").contains(l.after(i + 1)))
            let screen = w == "k" && ["4", "8", "5"].contains(n) && l.has(set("in video export screen monitor tv resolution record shoot shot film a"), before: i - 1, 3) && !set("followers users people dollars euros a views subscribers in").contains(l.after(i + 1))
            let mark = words[i].text.reversed().prefix { ",.?!;:".contains($0) }.reversed()
            out[out.count - 1] = .init(text: n + (ran || screen ? "K" : w) + String(mark), start: last.start, end: words[i].end, confidence: min(last.confidence, words[i].confidence))
        }
        return out
    }
    private static let others = set("dot hundred percent plus q oh o thousands")
    private static func starts(_ w: String) -> Bool { small[w] != nil || tens[w] != nil || ordinals[w] != nil || others.contains(w) || w.contains("-") }

    // MARK: Pieces

    /// A number below a hundred: "six", "forty five", "forty-five".
    private static func two(_ l: Line, _ i: Int) -> (count: Int, value: Int)? {
        let w = l.w(i)
        if let n = small[w] { return (1, n) }
        if let t = tens[w] {
            if let u = small[l.after(i + 1)], (1...9).contains(u) { return (2, t + u) }
            return (1, t)
        }
        let p = w.split(separator: "-").map(String.init)
        if p.count == 2, let t = tens[p[0]], let u = small[p[1]], (1...9).contains(u) { return (1, t + u) }
        return nil
    }
    private static func number(_ w: String) -> Bool { small[w] != nil || tens[w] != nil || w.first?.isNumber == true || w.split(separator: "-").first.map { tens[String($0)] != nil } ?? false }
    /// "first", "twenty first", "twenty-first".
    private static func ordinal(_ l: Line, _ i: Int) -> (count: Int, value: Int)? {
        if let n = ordinals[l.w(i)] { return (1, n) }
        if let t = tens[l.w(i)], let u = ordinals[l.after(i + 1)], u < 10 { return (2, t + u) }
        let p = l.w(i).split(separator: "-").map(String.init)
        if p.count == 2, let t = tens[p[0]], let u = ordinals[p[1]], u < 10 { return (1, t + u) }
        return nil
    }
    private static func suffixed(_ n: Int) -> String { "\(n)" + ((11...13).contains(n % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th") }
    /// Does the thing end here, or go on with a small word? "on the thirty first", "March third at noon".
    private static func over(_ l: Line, _ i: Int) -> Bool { !l.open(i - 1) || i >= l.bare.count || Polish.isFunctionWord(l.w(i)) }

    /// "we're", "I'll": a sentence goes on.
    private static func said(_ w: String) -> Bool { w.contains("'") && Tidy.subjects.contains(String(w.prefix { $0 != "'" })) }

    /// Digits said one by one, in the groups they were said in.
    private static func row(_ l: Line, _ at: Int) -> (count: Int, groups: [String])? {
        var i = at, groups = [""], hundred = false
        func digit(_ i: Int) -> String? {
            let w = l.w(i)
            if let n = small[w], n < 10 { return String(n) }
            if w.count == 1, w.first!.isASCII, w.first!.isNumber { return w }
            if w == "oh" || w == "o" { let next = l.after(i + 1); return i > at && !groups.last!.isEmpty && !l.open(i) || small[next].map { $0 < 10 } ?? false || (next == "oh" || next == "o") ? "0" : nil }
            let p = w.split(separator: "-").map(String.init)
            if p.count > 1, p.allSatisfy({ small[$0].map { $0 < 10 } ?? false }) { return p.map { String(small[$0]!) }.joined() }
            return nil
        }
        while i < l.bare.count {
            var used = 1, d = digit(i)
            if d == nil, ["double", "triple"].contains(l.w(i)), l.open(i), let n = digit(i + 1), n.count == 1 { d = String(repeating: n, count: l.w(i) == "double" ? 2 : 3); used = 2 }
            guard let d else { break }
            if l.after(i + used) == "hundred", i > at { groups[groups.count - 1] += d + "00"; used += 1; hundred = true }
            else { groups[groups.count - 1] += d }
            i += used
            if l.ends(i - 1) { break }
            if !l.open(i - 1) { groups.append("") }
        }
        if groups.last == "" { groups.removeLast() }
        guard !groups.isEmpty, groups.joined().count > 1 else { return nil }
        // "eight five hundred people": more of a number than of a row
        let next = l.after(i)
        if thousands.contains(next) || tens[next] != nil || small[next] != nil || hundred && groups.joined().count < 10 { return nil }
        return (i - at, groups)
    }

    // MARK: Codes and phone numbers

    private static func digits(_ l: Line, _ at: Int) -> Hit? {
        let w = l.w(at)
        if w == "plus", l.open(at), let r = row(l, at + 1), r.groups.joined().count > 7 { return (r.count + 1, "+" + phone(r.groups, abroad: true)) }
        let known = belongs(l, at)
        // "Ubuntu twenty four point oh four" → "24.04", "version two point ten"
        if versioned.contains(l.w(at - 1)), l.open(at - 1), let v = two(l, at), l.after(at + v.count) == "point", l.after(at + v.count + 1) == "oh" || l.after(at + v.count + 1) == "zero", let u = small[l.after(at + v.count + 2)], (1...9).contains(u) { return (v.count + 3, "\(v.value).0\(u)") }
        // "order number one two three dash four five six"
        if known, let x = row(l, at), x.groups.count == 1 {
            var i = at + x.count, text = x.groups[0], parts = 1
            while set("dash hyphen").contains(l.after(i)), l.open(i), let y = row(l, i + 1), y.groups.count == 1 { text += "-" + y.groups[0]; i += 1 + y.count; parts += 1 }
            if parts > 1 { return (i - at, text) }
        }
        // "order number A B one two three four", "flight GA four one five"
        if known, var name = l.letters(at), name != "I" || l.letters(at + 1) != nil || l.w(at + 1).first.map({ _ in number(l.w(at + 1)) }) ?? false {
            var i = at + 1
            while l.open(i - 1), let more = l.letters(i), name.count + more.count < 4 { name += more; i += 1 }
            if l.open(i - 1), let r = row(l, i), r.groups.count == 1, r.groups[0].count > 1 { return (i + r.count - at, name + r.groups[0]) }
        }
        guard small[w].map({ $0 < 10 }) ?? (w.count == 1 && w.first!.isNumber || ["oh", "o", "double", "triple"].contains(w) || w.contains("-")), !l.open(at - 1) || !number(l.w(at - 1)), let r = row(l, at) else { return nil }
        let all = r.groups.joined(), next = at + r.count
        // "one, two, three, four": somebody counts
        let counts = zip(all, all.dropFirst()).allSatisfy { $1.wholeNumberValue! - $0.wholeNumberValue! == 1 }, single = r.groups.count > 1 && r.groups.contains { $0.count == 1 }
        let hash = l.after(next) == "hash"
        let called = l.has(calling, before: at, 6)
        if all.count > 6, called || !counts, !single || r.groups.first == "1" && r.groups.dropFirst().allSatisfy({ $0.count > 1 }), called || "0".contains(all.first!) || all.count > 8 { return (r.count, phone(r.groups, abroad: false)) }
        if known, all.count > 2, r.groups.count == 1 || (single ? !counts && all.count > 3 && r.groups.allSatisfy { $0.count == 1 } : true) { return (r.count + (hash ? 1 : 0), all + (hash ? "#" : "")) }
        if all == "911", r.groups.count == 1, l.has(set("call called calling dial dialed"), before: at, 2) { return (r.count, all) }
        // "Menteng, Jakarta one zero three one zero."
        if all.count == 5, r.groups.count == 1, l.open(at - 1), l.capital(at - 1), l.w(at - 1).count > 1, !l.ends(at - 2), !l.open(next - 1) || next == l.bare.count { return (r.count, all) }
        return nil
    }
    /// Is a code what stands here: "the door code is", "extension", "my PIN is now"?
    private static func belongs(_ l: Line, _ at: Int) -> Bool {
        var i = at - 1, n = 0
        while i >= 0, n < 5, !l.ends(i) {
            // "The code for the box is …"
            if n > 0, i >= 3, ["the", "my", "our"].contains(l.w(i - 1)), ["for", "to", "on", "of"].contains(l.w(i - 2)), ["code", "pin", "passcode", "combination", "password"].contains(l.w(i - 3)), ["is", "was"].contains(l.w(i + 1)) { return true }
            if coded.contains(l.w(i)) { return !(l.w(i) == "order" && l.w(i - 1) == "in") && !(l.w(i) == "no" && l.words[i].text.first != "N") && !(["number", "order"].contains(l.w(i)) && l.w(i - 1) == "a") }
            guard between.contains(l.w(i)) || l.letters(i) != nil && l.w(i) != "i" && l.w(i) != "a" else { return false }
            i -= 1; n += 1
        }
        return false
    }
    private static func phone(_ groups: [String], abroad: Bool) -> String {
        var all = Substring(groups.joined())
        func cut(_ sizes: [Int], _ by: String) -> String { var parts: [String] = []; for n in sizes { parts.append(String(all.prefix(n))); all = all.dropFirst(n) }; return parts.joined(separator: by) }
        if abroad {
            let code = "17".contains(all.first!) ? 1 : set("20 27 30 31 32 33 34 36 39 40 41 43 44 45 46 47 48 49 51 52 53 54 55 56 57 58 60 61 62 63 64 65 66 81 82 84 86 90 91 92 93 94 95 98").contains(String(all.prefix(2))) ? 2 : 3
            let country = String(all.prefix(code))
            all = all.dropFirst(code)
            if groups.count > 1, code <= groups[0].count { return ([country, String(groups[0].dropFirst(code))] + groups.dropFirst()).filter { !$0.isEmpty }.joined(separator: " ") }
            let sizes = [11: [3, 4, 4], 10: [3, 3, 4], 9: [3, 3, 3], 8: [4, 4], 12: [4, 4, 4]][all.count]
            return country + " " + (sizes.map { cut($0, " ") } ?? String(all))
        }
        if all.first == "1", all.count == 11 { return cut([1, 3, 3, 4], "-") }
        if all.first != "0", all.count == 10 { return cut([3, 3, 4], "-") }
        if all.first != "0", all.count == 7 { return cut([3, 4], "-") }
        if groups.count > 1 { return groups.joined(separator: " ") }
        return [9: [3, 3, 3], 10: [4, 3, 3], 11: [4, 3, 4], 12: [4, 4, 4]][all.count].map { cut($0, " ") } ?? String(all)
    }
    /// "room two B" → "2B", "gate B twelve" → "B12", "Q three" → "Q3", "B two B" → "B2B"
    private static func place(_ l: Line, _ at: Int) -> Hit? {
        let near = places.contains(l.w(at - 1)) && l.open(at - 1) || l.w(at - 1) == "number" && l.open(at - 1) && places.contains(l.w(at - 2))
        if l.w(at) == "q", l.open(at), let n = small[l.w(at + 1)], (1...4).contains(n), !number(l.after(at + 2)) || tens[l.after(at + 2)] == 20 { return (2, "Q\(n)") }
        if l.w(at) == "b", l.after(at + 1) == "two", l.open(at + 1), let c = l.letters(at + 2), "BC".contains(c) { return (3, "B2\(c)") }
        if ["ps", "mp"].contains(l.w(at)), l.open(at), let n = small[l.w(at + 1)], (3...5).contains(n), !number(l.after(at + 2)) { return (2, l.w(at) == "ps" ? "PS\(n)" : "MP\(n)") }
        // "the M twenty five", "take the A one to …", "vitamin B twelve"
        if let c = l.letters(at), c.count == 1, l.open(at), let n = two(l, at + 1), n.value > 0, !number(l.after(at + 1 + n.count)), !thousands.contains(l.after(at + 1 + n.count)) {
            let vitamin = "BDK".contains(c) && (l.has(set("vitamin vitamins"), before: at, 6)), next = l.after(at + 1 + n.count)
            let road = "AM".contains(c) && l.w(at - 1) == "the" && l.open(at - 1) && (c == "M" && n.value > 1 || l.has(roads, before: at, 6) || roads.contains(next) || set("motorway road roundabout exit traffic").contains(next))
            if vitamin || road { return (1 + n.count, "\(c)\(n.value)") }
        }
        guard near else { return nil }
        if let n = two(l, at), n.value > 0, l.open(at + n.count - 1), let c = l.letters(at + n.count), c.count == 1, case let next = at + n.count + 1,
           !(c == "I" || c == "A") || !l.open(next - 1) || next == l.bare.count || c == "A" && set("and on at for is in by or").contains(l.w(next)) { return (n.count + 1, "\(n.value)\(c)") }
        if let c = l.letters(at), c.count == 1, l.open(at), let n = two(l, at + 1), n.value > 0, !number(l.after(at + 1 + n.count)), !thousands.contains(l.after(at + 1 + n.count)) { return (1 + n.count, "\(c)\(n.value)") }
        return nil
    }

    // MARK: Times, dates and amounts

    /// "at oh six hundred" → "0600", "leaves at seventeen forty five" → "17:45", "be there at around ten thirty" → "10:30"
    private static func hour(_ l: Line, _ at: Int) -> Hit? {
        let before = l.w(at - 1)
        if ["oh", "zero", "o"].contains(l.w(at)), l.open(at), let h = small[l.w(at + 1)], (1...9).contains(h), l.after(at + 2) == "hundred", !number(l.after(at + 3)),
           set("at by until till from to before after since around").contains(before) || l.after(at + 3) == "hours" { return (3, "0\(h)00") }
        guard let h = small[l.w(at)], l.open(at), let m = two(l, at + 1), (10...59).contains(m.value), case let next = at + 1 + m.count, over(l, next) || ["today", "tomorrow", "tonight", "sharp"].contains(l.w(next)),
              !["a", "an", "each", "per", "for", "point", "percent"].contains(l.after(next)) else { return nil }
        if (13...19).contains(h), set("at by until till before after").contains(before), l.has(ways, before: at, 6), !l.has(set("price sells priced costs"), before: at, 6) { return (1 + m.count, "\(h):\(m.value)") }
        if (1...12).contains(h), ["around", "about", "roughly", "approximately"].contains(before), l.w(at - 2) == "at", [15, 30, 45].contains(m.value), l.has(ways.union(set("there here arrive come over see you call dinner lunch")), before: at - 2, 7) { return (1 + m.count, "\(h):\(m.value)") }
        return nil
    }
    /// "a hundred and twenty thousand" → "120,000", "a hundred megabits" → "100 megabits", "ten and a half" → "10.5"
    private static func hundred(_ l: Line, _ at: Int) -> Hit? {
        if l.w(at) == "a", l.open(at), l.after(at + 1) == "hundred" {
            guard !["half", "between", "quarter", "hundred"].contains(l.w(at - 1)) else { return nil }
            if l.open(at + 1), measures.contains(l.w(at + 2)) { return l.w(at + 2) == "percent" ? (3, "100%") : (2, "100") }
            let and = l.after(at + 2) == "and" && l.open(at + 2), from = at + (and ? 3 : 2)
            guard l.open(at + 1), let n = two(l, from), n.value > 0, and || n.value > 9, case let next = from + n.count, !number(l.after(next)), !["hundred", "point", "to", "or"].contains(l.after(next)), n.value > 1 || l.after(next) != "of", ordinals[l.after(next)] == nil else { return nil }
            let value = 100 + n.value
            switch l.after(next) {
            case "thousand": return number(l.after(next + 1)) || l.after(next + 1) == "and" ? nil : (next + 1 - at, "\(value),000")
            case "percent": return (next + 1 - at, "\(value)%")
            default: return (next - at, String(value))
            }
        }
        if let n = two(l, at), l.after(at + n.count) == "and", l.after(at + n.count + 1) == "a", l.open(at + n.count + 1), l.w(at + n.count + 2) == "half", l.open(at + n.count), !number(l.after(at - 1)) || !l.open(at - 1) {
            let next = at + n.count + 3
            if l.after(next) == "percent" { return (next + 1 - at, "\(n.value).5%") }
            if n.value > 9 && !set("hour minute day").contains(l.after(next)) && l.w(at - 1) != "hundred" || ["size", "sizes"].contains(l.w(at - 1)) { return (next - at, "\(n.value).5") }
        }
        if l.w(at) == "two", l.after(at + 1) == "thousands", set("the early late mid").contains(l.w(at - 1)) { return (2, "2000s") }
        return nil
    }
    /// "seven percent" → "7%", "five to ten percent" → "5 to 10%"
    private static func percent(_ l: Line, _ at: Int) -> Hit? {
        guard let n = two(l, at), !l.open(at - 1) || !number(l.w(at - 1)) && !thousands.contains(l.w(at - 1)) && !["point", "and"].contains(l.w(at - 1)) || l.w(at - 1) == "and" && !thousands.contains(l.w(at - 2)), !(l.w(at - 1) == "of" && l.w(at - 2) == "out" && number(l.w(at - 3))) else { return nil }
        var i = at + n.count
        if l.after(i) == "percent" { return n.value < 10 && !(n.value == 1 && l.w(at - 1) == "the") ? (n.count + 1, "\(n.value)%") : nil }
        guard i < l.bare.count, !l.ends(i - 1) else { return nil }
        let pause = !l.open(i - 1), join = l.w(i)
        guard join == "to" && !pause || ["or", "maybe", "perhaps"].contains(join) || join == "and" && !pause && l.w(at - 1) == "between", l.open(i) else { return nil }
        i += 1
        if ["maybe", "even"].contains(l.w(i)), l.open(i) { i += 1 }
        guard let m = two(l, i) else { return nil }
        i += m.count
        if l.after(i) == "and", l.after(i + 1) == "a", l.after(i + 2) == "half" { i += 3 }
        return l.after(i) == "percent" ? (n.count, String(n.value)) : nil
    }
    /// "three dollars fifty" → "$3.50", "a dollar twenty" → "$1.20", "five pounds and ten pence" stays.
    private static func money(_ l: Line, _ at: Int) -> Hit? {
        let signs = ["dollar": "$", "dollars": "$", "euro": "€", "euros": "€", "pound": "£", "pounds": "£"]
        guard let n = l.w(at) == "a" ? (1, 1) : two(l, at), n.1 > 0, !l.open(at - 1) || !number(l.w(at - 1)) && !["hundred", "thousand", "and", "point"].contains(l.w(at - 1)), let sign = signs[l.after(at + n.0)], l.open(at + n.0) else { return nil }
        // "five pounds, five pounds fifty": the other one is in words
        if !l.open(at - 1), signs[l.w(at - 1)] != nil { return nil }
        var i = at + n.0 + 1
        let and = l.w(i) == "and"
        if and { i += 1 }
        guard let m = two(l, i), m.value > 0 else { return nil }
        i += m.count
        if l.after(i) == "cents" { return (i + 1 - at, "\(sign)\(n.1).\(m.value < 10 ? "0" : "")\(m.value)") }
        guard !and, m.value > 9, !number(l.after(i)), !thousands.contains(l.after(i)), over(l, i) && !["of", "and"].contains(l.after(i)) || ["each", "per", "apiece", "a"].contains(l.after(i)) else { return nil }
        return (i - at, "\(sign)\(n.1).\(m.value)")
    }
    /// "the twenty first of March" → "21st", "March third" → "March 3", "the twenty first century" → "21st"
    private static func date(_ l: Line, _ at: Int) -> Hit? {
        guard let n = ordinal(l, at), n.value > 0 else { return nil }
        let next = at + n.count, after = l.after(next), before = l.w(at - 1)
        if n.value < 32 {
            if n.value > 9, after == "of", l.open(next), months.contains(l.w(next + 1)), l.w(next + 1) != "may" && l.w(next + 1) != "march" || l.capital(next + 1) { return (n.count, suffixed(n.value)) }
            let the = before == "the" && l.open(at - 2), month = the ? at - 2 : at - 1
            if l.open(at - 1), months.contains(l.w(month)), !["in", "this", "last", "next", "every", "each"].contains(l.w(month - 1)) || !l.open(month - 1), over(l, next) || number(l.w(next)) || said(l.w(next)),
               !["may", "march"].contains(l.w(month)) || l.capital(month) && (!l.ends(month - 1) || number(l.w(next))), n.value > 2 || !l.open(next - 1) || number(after) || set("at and to is was through until we in for or").contains(after) {
                return (n.count, the ? suffixed(n.value) : String(n.value))
            }
        }
        // "from August first to fifth"
        if n.value < 32, ["to", "through", "until", "and"].contains(before), l.open(at - 1), let m = (2...3).first(where: { months.contains(l.w(at - 1 - $0)) && (ordinal(l, at - $0)?.count ?? 0) == $0 - 1 }), l.w(at - 1 - m) != "may" && l.w(at - 1 - m) != "march" || l.capital(at - 1 - m), over(l, next) || said(l.w(next)) { return (n.count, String(n.value)) }
        let things = set("century birthday anniversary percentile street avenue floor president place edition")
        if n.value > 10, n.count == 1 || !l.open(at - 1) || !number(before), things.contains(after) || after == "centuries" { return (n.count, suffixed(n.value)) }
        guard n.value > 20, n.count == 2 || l.w(at).contains("-"), n.value % 10 != 2, !l.open(at - 1) || !number(before) && !["hundred", "thousand", "and"].contains(before) else { return nil }
        // "thirty third parties", "twenty fourth graders": how many of them
        let many = after.hasSuffix("s") && !after.hasSuffix("ss") && !Polish.isFunctionWord(after) || ["time", "thing", "class", "grade", "party", "person", "half", "place"].contains(after)
        return many || !["the", "my", "your", "his", "her", "our", "their", "on", "this", "that", "a"].contains(before) ? nil : (n.count, suffixed(n.value))
    }
    /// "a fifty fifty chance" → "50/50", "the ratio is sixteen by nine" → "16:9", "twenty four seven" → "24/7"
    private static func pair(_ l: Line, _ at: Int) -> Hit? {
        guard !l.open(at - 1) || !number(l.w(at - 1)) else { return nil }
        if l.w(at) == "twenty", l.after(at + 1) == "four", l.after(at + 2) == "seven" || l.w(at) == "twenty-four" && l.after(at + 1) == "seven" {
            let n = l.w(at) == "twenty" ? 3 : 2, next = l.after(at + n)
            return number(next) || thousands.contains(next) || set("percent point am pm hour day week month year").contains(next) ? nil : (n, "24/7")
        }
        if let a = tens[l.w(at)], let b = tens[l.after(at + 1)], a + b == 100, !number(l.after(at + 2)), !thousands.contains(l.after(at + 2)), !measures.contains(l.after(at + 2)),
           a == 50 && !l.after(at + 2).hasSuffix("s") || l.has(set("split splits ratio chance odds rule mix equity share"), before: at, 5) || set("split rule ratio chance mix").contains(l.after(at + 2)) { return (2, "\(a)/\(b)") }
        if let a = two(l, at), l.after(at + a.count) == "by", l.open(at + a.count), let b = two(l, at + a.count + 1), case let n = a.count + 1 + b.count, !number(l.after(at + n)), !measures.contains(l.after(at + n)),
           [16 * 100 + 9, 900 + 16, 400 + 3, 300 + 4, 2100 + 9].contains(a.value * 100 + b.value), a.value + b.value == 25 && !Polish.isFunctionWord(l.after(at - 1)) || l.has(set("ratio aspect format video screen crop"), before: at, 6) || set("ratio aspect video format").contains(l.after(at + n)) { return (n, "\(a.value):\(b.value)") }
        return nil
    }

    // MARK: Addresses on the web

    /// "example dot com slash pricing" → "example.com/pricing", "john dot smith at gmail dot com" → "john.smith@gmail.com", "report dot pdf" → "report.pdf"
    private static func web(_ l: Line, _ at: Int) -> Hit? {
        // "add dot env to the example": a file whose name begins with the dot
        if l.w(at) == "dot", l.open(at), dotted.contains(l.w(at + 1)), !["dot", "at", "slash"].contains(l.after(at + 2)) { return (2, "." + l.w(at + 1)) }
        guard l.open(at), !l.w(at).isEmpty, l.w(at) != "dot", !(l.w(at + 1) == "dot" && dotted.contains(l.w(at + 2)) && l.open(at + 1)) else { return nil }
        let marks = ["dot": ".", "underscore": "_", "dash": "-", "hyphen": "-"]
        func plain(_ w: String) -> Bool { !w.isEmpty && w.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }
        func domain(_ i: Int) -> Hit? {
            guard plain(l.w(i)), l.open(i), l.w(i + 1) == "dot", l.open(i + 1), !Polish.isFunctionWord(l.w(i)) || l.w(i + 3) == "dot" else { return nil }
            var text = l.w(i), k = i + 1, last = ""
            while l.w(k) == "dot", l.open(k), plain(l.w(k + 1)), l.open(k - 1) { last = l.w(k + 1); text += "." + last; k += 2; if domains.contains(last), !(l.after(k) == "dot") { break } }
            if looseDomains.contains(last) { guard !l.open(k - 1) || k == l.bare.count || l.w(k) == "slash" || l.has(set("to visit website site link url page on at"), before: i, 3) else { return nil } }
            else if !domains.contains(last), !(["au", "id", "nz", "in"].contains(last) && k - i > 4) { return nil }
            return set("bubble boom crash era days company companies business startup startups bust world").contains(l.after(k)) ? nil : (k - i, text)
        }
        // An e-mail address
        var i = at, name = ""
        while plain(l.w(i)), l.open(i), i - at < 7 {
            name += two(l, i).map { String($0.value) } ?? l.w(i)
            i += two(l, i)?.count ?? 1
            if let mark = marks[l.w(i)], l.open(i) { name += mark; i += 1; continue }
            if two(l, i) != nil { continue }
            break
        }
        if l.w(i) == "at", l.open(i), l.open(i - 1), i > at, let d = domain(i + 1), !Polish.isFunctionWord(l.w(at)), !marks.keys.contains(l.w(at - 1)) {
            let host = mails.contains(l.w(i + 1)), dotted = i - at > 1, told = l.has(set("email mail e-mail address"), before: at, 6)
            let box = set("info support hello contact sales team admin help office billing press jobs careers hr hi mail noreply enquiries inquiries accounts orders bookings reservations feedback service").contains(l.w(at)) && i == at + 1
            if box && (set("to at is it's address email or and").contains(l.w(at - 1)) || told && set("now just still currently simply either").contains(l.w(at - 1))) || host || dotted && told || told && set("at to is it's address").contains(l.w(at - 1)) { return (i + 1 + d.count - at, name + "@" + d.text) }
        }
        // "notes underscore v two dot txt", "report dash final dot pdf"
        if i > at + 2, name.hasSuffix("."), l.open(i - 1), files.contains(l.w(i)), name.contains("_") || name.contains("-"), !Polish.isFunctionWord(l.w(at)), !marks.keys.contains(l.w(at - 1)) { return (i + 1 - at, name + l.w(i)) }
        // A file
        if l.w(at + 1) == "dot", l.open(at + 1), files.contains(l.w(at + 2)), !Polish.isFunctionWord(l.w(at)) { return (3, l.words[at].text + "." + l.w(at + 2)) }
        guard let d = domain(at), !marks.keys.contains(l.w(at - 1)) else { return nil }
        i = at + d.count
        var text = d.text
        while l.after(i) == "slash", l.open(i), plain(l.w(i + 1)) { text += "/" + l.w(i + 1); i += 2 }
        return (i - at, text)
    }
}
