import Foundation

/// "twenty five" → "25", "ten percent" → "10%", "twenty twenty six" → "2026". Numbers below ten stay words, and so does
/// everything that is not plainly one number ("hundreds", "seven fifteen"). `Codes` has already written what is read out piece by piece. A plain time of day is written as one:
/// "at six thirty" → "at 6:30", and "one point five million" → "1.5 million". What is said in two halves depends on the words around it: a street
/// number, a price, a heat, a size on a screen, a version. When they do not tell, the words stay: they are never wrong, and a wrong digit is.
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
    private static let oh: Set<String> = ["oh", "o"]
    private static let halfDay: Set<String> = ["am", "pm", "a.m", "p.m", "a.m.", "p.m."]
    /// After "two fifty": a price or a count, not a time, and not clear enough to be written in digits.
    private static let uncounted: Set<String> = ["hundred", "thousand", "million", "billion", "percent", "point", "minute", "minutes", "second", "seconds", "hour", "hours", "day", "days", "week", "weeks", "month", "months",
                                                 "year", "years", "dollar", "dollars", "buck", "bucks", "euro", "euros", "pound", "pounds", "cent", "cents", "people", "times", "page", "pages", "k", "kilos", "grams", "each", "per", "apiece", "a"]
    /// "twenty fifty watt bulbs": how many, and how big. That is not the year 2050.
    private static let sizes: Set<String> = ["watt", "volt", "amp", "liter", "litre", "milliliter", "gallon", "ounce", "meter", "metre", "kilometer", "centimeter", "millimeter", "foot", "inch", "yard", "mile", "gram", "kilo", "kilogram", "milligram",
                                             "gig", "gigabyte", "megabyte", "terabyte", "bedroom", "minute", "hour", "week", "month", "year", "page", "word", "dollar", "euro", "pound", "cent", "rep", "piece", "pack", "ton"]
    /// "at three fifty degrees": a measure, whatever comes before it.
    private static let measures: Set<String> = ["degrees", "celsius", "fahrenheit", "kelvin", "calories", "meters", "metres", "kilometers", "kilometres", "miles", "feet", "watts", "volts", "milligrams", "milliliters", "bpm", "mph", "kph", "kg", "km", "lbs"]
    /// "We're at three forty users"
    private static let counted: Set<String> = ["users", "customers", "clients", "subscribers", "followers", "members", "seats", "orders", "employees", "downloads", "installs", "signups", "sign-ups", "guests", "students", "tickets", "sales", "views", "likes",
                                               "attendees", "participants", "units", "stars", "reviews", "words", "reps", "points", "patients", "players", "spots", "beds", "rooms", "tests", "votes", "entries", "applicants", "copies", "stores", "sites"]
    private static let streets: Set<String> = ["street", "avenue", "road", "drive", "lane", "boulevard", "court", "place", "square", "terrace", "parkway", "highway", "circle", "crescent", "alley", "plaza", "way", "row", "broadway", "st", "ave", "rd", "blvd", "ln", "dr"]
    /// What stands at a number and not at a time: "the stock is at two thirty".
    private static let levels: Set<String> = ["stock", "stocks", "share", "shares", "bid", "rent", "sugar", "glucose", "cholesterol", "ldl", "triglycerides", "pulse", "heartbeat", "bpm", "pressure", "systolic", "weight", "speed", "temperature", "temp", "oven", "bitcoin",
                                              "count", "headcount", "attendance", "capacity", "total", "balance", "deposit", "altitude", "elevation", "voltage", "wattage", "output", "mileage", "cadence", "max", "bench", "deadlift", "squat"]
    /// "The rate is at seven thirty": 7.30 or 730, nobody knows. These stay in words.
    private static let unsure: Set<String> = ["rate", "rates", "price", "prices", "yield", "yields", "score", "average", "ratio", "gpa", "mortgage", "index", "cost", "costs", "fee", "budget"]
    private static let isAt: Set<String> = ["is", "was", "are", "were", "be", "been", "being", "am", "stays", "stay", "stayed", "staying", "remains", "remained", "sits", "sat", "sitting", "stands", "stood", "hovers", "hovered", "hovering", "holds", "held", "holding", "peaks", "peaked",
                                            "peaking", "closed", "closes", "opened", "ended", "finished", "trades", "traded", "trading", "runs", "ran", "running", "averaged", "averages", "averaging", "measured", "kept", "keeps", "spiked", "resting", "started", "starts", "steadied", "landed", "came", "comes", "has", "had", "set"]
    private static let little: Set<String> = ["right", "now", "still", "only", "already", "just", "about", "currently", "around", "up", "down", "out", "in", "steady", "back", "always", "usually", "even", "almost", "nearly", "mostly", "consistently", "today", "roughly", "me", "us", "you", "them", "him", "her", "exactly", "like", "maybe"]
    private static let heat: Set<String> = ["bake", "bakes", "baked", "baking", "roast", "roasts", "roasted", "roasting", "broil", "broiled", "broiling", "preheat", "preheated", "preheating", "oven", "ovens", "fryer", "thermostat"]
    private static let cook: Set<String> = ["cook", "cooks", "cooked", "cooking", "grill", "grilled", "grilling", "fry", "fried", "heat", "heated", "smoke", "smoked", "crisp", "toast"]
    private static let turns: Set<String> = ["to", "down", "up", "lower", "lowered", "raise", "raised", "drop", "dropped", "drops", "reduce", "reduced", "increase", "increased", "turn", "turned", "turning", "bring", "brought", "crank", "cranked", "went", "goes", "go", "going", "jumped", "fell", "rose", "climbed", "set", "heat"]
    private static let days: Set<String> = ["today", "tomorrow", "tonight", "sharp", "on", "this", "every", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    /// Before a year: "in nineteen ninety nine", "summer of twenty nineteen", "since twenty fifteen".
    private static let beforeYear: Set<String> = ["in", "since", "during", "of", "year", "by", "until", "till", "before", "after", "circa", "early", "mid", "late", "class", "between", "spring", "summer", "autumn", "fall", "winter", "january", "february", "march", "april", "may",
                                                  "june", "july", "august", "september", "october", "november", "december", "christmas", "copyright", "q1", "q2", "q3", "q4"]
    private static let paying: Set<String> = ["cost", "costs", "costing", "pay", "pays", "paid", "paying", "charge", "charges", "charged", "charging", "spend", "spent", "spending", "priced", "price", "pricing", "charges"]
    private static let buying: Set<String> = ["buy", "bought", "get", "got", "sell", "sold", "sells", "selling", "goes", "going", "went", "yours", "retails", "listed", "available", "grabbed", "mine", "priced", "price", "pricing", "retail"]
    /// Things with a price: "the pro plan is nineteen ninety nine".
    private static let priced: Set<String> = ["price", "plan", "tier", "subscription", "membership", "fee", "total", "bill", "check", "upgrade", "cost", "license", "licence", "package", "ticket", "tickets", "admission", "entry", "shipping", "delivery", "special", "offer", "deal", "option", "book", "app", "course", "version"]
    private static let goods: Set<String> = ["meal", "lunch", "dinner", "breakfast", "brunch", "gas", "petrol", "fuel", "shirt", "shirts", "t-shirt", "hat", "cap", "socks", "scarf", "belt", "pizza", "burger", "burrito", "sandwich", "salad", "steak", "pasta", "sushi", "coffee", "coffees", "beer", "beers", "cocktail",
                                             "cake", "cab", "taxi", "uber", "ride", "haircut", "bottle", "mug", "toy", "candle", "cable", "charger", "case", "parking", "toll", "snacks", "groceries", "popcorn", "box", "set", "pair", "order"]
    /// Nineteen ninety nine of these can be 1,999.
    private static let dear: Set<String> = ["laptop", "laptops", "computer", "macbook", "iphone", "phone", "ipad", "tv", "television", "camera", "bike", "car", "motorbike", "scooter", "sofa", "couch", "guitar", "rent", "flight", "flights", "vacation", "fridge", "mattress", "lens", "monitor", "watch", "deposit", "salary", "server", "roof"]
    private static let datable: Set<String> = ["year", "date", "car", "model", "vintage", "wine", "album", "movie", "film", "song", "record", "house", "building", "edition", "season", "deadline", "target", "copyright", "photo", "picture", "coin", "stamp", "bottling", "original", "calendar", "birthday", "setting", "founding", "release", "painting", "poster", "print", "map", "statue", "church", "school", "bridge", "apartment", "flat", "villa", "company", "brand", "law", "tape", "game", "show", "series", "piano", "clock", "tractor", "bus", "boat"]
    private static let each: Set<String> = ["month", "year", "week", "day", "night", "person", "piece", "unit", "seat", "head", "pop", "bottle", "kilo", "pound", "liter", "litre", "gallon", "ticket", "hour", "share", "user", "box", "pack", "meal", "class", "session", "lesson", "copy", "plate", "cup", "dozen", "ride"]
    private static func ends(_ w: String) -> Bool { parts(w).last.map(endings.contains) ?? false }

    static func run(_ words: [LiveTranscript.Word]) -> [LiveTranscript.Word] {
        guard words.contains(where: { parts(Polish.bare($0.text)).first.map { isStart($0) || $0.first?.isNumber == true } ?? false }) else { return words }
        let l = Line(words)
        var out: [LiveTranscript.Word] = [], i = 0, lastTime = -9     // where the last time of day went
        var ahead: [Int: Reading] = [:], priced = 0                    // what is already known about numbers further on, and how far the prices were looked at
        func put(_ n: Reading) {
            // "Twelve," she said: what is quoted stays as it was said, with its marks.
            let sign = { (s: String) in s.contains(where: { "\"“”".contains($0) }) }, back = words[max(0, i - 9)..<i].last { sign($0.text) }?.text
            let inside = back.map { t in "\"“".contains(t.first ?? " ") && !t.dropFirst().contains(where: { "\"”".contains($0) }) } ?? false
            guard let text = n.text, !words[i..<(i + n.count)].contains(where: { sign($0.text) }), !(inside && words[i...].prefix(9).contains { sign($0.text) }) else { out += words[i..<(i + n.count)]; i += n.count; return }
            let last = words[i + n.count - 1]
            out.append(.init(text: text + mark(last.text), start: words[i].start, end: last.end, confidence: words[i..<(i + n.count)].map(\.confidence).min()!))
            i += n.count
        }
        while i < words.count {
            guard let first = parts(l.w(i)).first, isStart(first) || first.first?.isNumber == true else { out.append(words[i]); i += 1; continue }
            if i >= priced { priced = prices(l, i, &ahead) }
            if let n = ahead[i] ?? halves(l, i, &ahead) { put(n); continue }
            if let n = clock(l, i, linked: lastTime == out.count - 2) {
                lastTime = out.count
                put(n); continue
            }
            if let n = version(l, i) ?? decimal(l, i) ?? decade(l, i) ?? year(l, i, after: out.count > 1 ? out[out.count - 2].text : "") { put(n); continue }
            // "3.5 by four metres"
            if out.count > 1, out[out.count - 1].text == "by", out[out.count - 2].text.contains("."), Double(out[out.count - 2].text) != nil, let d = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"].firstIndex(of: l.w(i)), l.open(i), ["metres", "meters", "feet", "inches", "centimetres", "centimeters", "millimetres", "millimeters"].contains(l.after(i + 1)) { put((1, String(d + 1))); continue }
            // Numbers side by side that do not make one number are better left as they were said, and so is "eight to ten" as a whole.
            let kept = max(side(l, i), range(l, i), coins(l, i))
            if kept > 0 { put((kept, nil)); continue }
            // "A House for Crows, and Seventeen Letters": a title keeps its words.
            if i > 0, words[i].text.first?.isUppercase == true, Repair.mark(words[i]) == nil, !Repair.ends(words[i - 1]), i + 1 < words.count, words[i + 1].text.first?.isUppercase == true, words[i + 1].text.count > 2, words[i + 1].text.dropFirst().contains(where: \.isLowercase), words[i].text.dropFirst().contains(where: \.isLowercase), !Polish.isNumber(l.w(i + 1)), !Polish.isPlan(l.w(i + 1)), !Held.units.contains(l.w(i + 1)), !Self.counted.contains(l.w(i + 1)), !Self.measures.contains(l.w(i + 1)) { out.append(words[i]); i += 1; continue }
            guard isStart(l.w(i)), let hit = read(l, i) else { out.append(words[i]); i += 1; continue }
            if let n = shared(l, i, hit) { put((hit.count, n)); continue }
            if l.open(i + hit.count - 1), l.w(i + hit.count) == "percent" { put((hit.count + 1, hit.text + "%")) } else { put((hit.count, hit.text)) }
        }
        return out
    }
    /// "between twenty and thirty thousand", "fifteen, twenty thousand dollars": the thousand belongs to both, so "20 and 30,000" would be wrong.
    private static func shared(_ l: Line, _ at: Int, _ hit: (count: Int, text: String)) -> String? {
        let end = at + hit.count - 1
        guard l.w(end) == "thousand", hit.count > 1, !(at..<end).contains(where: { l.w($0) == "thousand" }), let value = Int(hit.text.replacingOccurrences(of: ",", with: "")), value % 1000 == 0 else { return nil }
        var j = at - 1
        if ["to", "or", "till", "until"].contains(l.w(j)) || l.w(j) == "and" && l.has(["between"], at - 7, j) { j -= 1; guard l.open(j) else { return nil } } else if j < 0 || l.words[j].text.last != "," { return nil }
        // The number in front of it, as far as it goes: "a hundred", "twenty five", "80".
        var before = 0
        if let n = Int(l.w(j)) { before = n } else {
            var ones = 0, k = j
            if l.w(k) == "hundred" { let f = l.w(k - 1); guard f == "a" || small[f] != nil else { return nil }; before = (small[f] ?? 1) * 100 }
            else {
                while k >= 0, isStart(l.w(k)), j - k < 2, k == j || l.open(k) { for p in parts(l.w(k)) { ones += small[p] ?? tens[p] ?? 0 }; k -= 1 }
                if l.w(k) == "thousand" || l.w(k) == "hundred" { return nil }
                before = ones
            }
        }
        guard before > 0, before < value / 1000 else { return nil }
        return value < 10_000 ? l.words[at...end].map { mark($0.text).isEmpty ? $0.text : String($0.text.dropLast(mark($0.text).count)) }.joined(separator: " ") : "\(value / 1000) thousand"
    }
    /// How many words, and what is written for them; nil: the words as they were said.
    private typealias Reading = (count: Int, text: String?)
    /// The words as they are compared, worked out once.
    private struct Line {
        let words: [LiveTranscript.Word], bare: [String], shut: [Bool]
        init(_ words: [LiveTranscript.Word]) {
            self.words = words; bare = words.map { $0.text.first.map { "$€£+".contains($0) } == true ? $0.text : Polish.bare($0.text).replacingOccurrences(of: "’", with: "'") }        // "$3.50" is written already
            shut = words.map { $0.text.last.map { ",.?!;:".contains($0) } ?? false }
        }
        func w(_ i: Int) -> String { bare.indices.contains(i) ? bare[i] : "" }
        /// Does the next word belong to this one, or is there a comma or a full stop between them?
        func open(_ i: Int) -> Bool { shut.indices.contains(i) && !shut[i] }
        func after(_ i: Int) -> String { open(i - 1) ? w(i) : "" }
        func ends(_ i: Int) -> Bool { i < 0 || i >= words.count || ".?!".contains(words[i].text.last ?? " ") }
        /// Where the sentence with word `i` starts, not further back than anybody would look.
        func start(_ i: Int) -> Int { var s = i; while s > 0, i - s < 16, !ends(s - 1) { s -= 1 }; return s }
        func has(_ set: Set<String>, _ from: Int, _ to: Int) -> Bool { from < to && (max(0, from)..<min(to, bare.count)).contains { set.contains(bare[$0]) } }
        func capital(_ i: Int) -> Bool { words.indices.contains(i) && words[i].text.first?.isUppercase == true }
    }
    private static func mark(_ s: String) -> String { String(s.reversed().prefix { ",.?!;:".contains($0) }.reversed()) }

    // MARK: Numbers said in two halves

    /// A number below a hundred: "six", "twenty", "forty five", "forty-five".
    private static func two(_ ps: ArraySlice<(String, Int)>) -> (used: Int, value: Int)? {
        guard let p = ps.first else { return nil }
        if let n = small[p.0] { return (1, n) }
        guard let t = tens[p.0] else { return nil }
        if ps.count > 1, let u = small[ps[ps.startIndex + 1].0], (1...9).contains(u) { return (2, t + u) }
        return (1, t)
    }
    /// "one twenty" → 1 and 20, "twenty four ninety nine" → 24 and 99, "five oh one" → 5 and 1. Nothing but these two, no number before or after them.
    private static func pair(_ l: Line, _ at: Int, dots: Bool = false) -> (count: Int, high: Int, low: Int)? {
        guard isStart(l.w(at)) else { return nil }
        var ps: [(String, Int)] = [], i = at
        while ps.count < 5, i < l.bare.count, isStart(l.w(i)) || i > at && oh.contains(l.w(i)) {
            for p in parts(l.w(i)) { ps.append((p, i)) }
            i += 1
            if !l.open(i - 1) { break }
        }
        guard let a = two(ps[...]), a.value > 0, ps.count > a.used else { return nil }
        let rest = ps[a.used...], zero = oh.contains(rest.first!.0)
        guard let b = two(zero ? rest.dropFirst() : rest), zero ? (1...9).contains(b.value) : b.value > 9 else { return nil }
        let used = a.used + b.used + (zero ? 1 : 0)
        guard used == ps.count, !["hundred", "thousand", "million", "billion"].contains(l.after(i)), dots || !["point", "dot"].contains(l.after(i)), l.after(i).first?.isNumber != true, !isStart(l.after(i).replacingOccurrences(of: "'s", with: "")) else { return nil }
        guard !ends(l.after(i)) || l.capital(i) && streets.contains(l.after(i + 1)) else { return nil }          // "twenty twenty first", but "six forty five Fifth Avenue"
        return (i - at, a.value, b.value)
    }

    /// "one twenty three Main Street" → 123, "one twenty over eighty" → 120 over 80, "bake at three fifty" → 350, "nineteen twenty by ten eighty" → 1920 by 1080.
    private static func halves(_ l: Line, _ at: Int, _ ahead: inout [Int: Reading]) -> Reading? {
        guard let p = pair(l, at) else { return nil }
        let next = at + p.count, after = l.after(next), before = l.open(at - 1) ? l.w(at - 1) : "", value = p.high * 100 + p.low
        if halfDay.contains(after) { return nil }
        if p.high == 20, p.low == 20 {                                                // eyes, not the year
            let s = l.start(at)
            if ["vision", "hindsight", "eyesight"].contains(after) || l.has(["vision", "hindsight", "eyesight"], s, at) { return (p.count, nil) }
        }
        if p.low > 9, (10...20).contains(p.high), sizes.contains(after) { return (p.count, nil) }
        // Blood pressure
        if after == "over", p.high < 3, l.open(next), isStart(l.w(next + 1)) {
            let low = pair(l, next + 1).map { ($0.count, $0.high * 100 + $0.low) } ?? read(l, next + 1).flatMap { n in Int(n.text).map { (n.count, $0) } }
            if let low, (40...150).contains(low.1), low.1 < value, case let unit = l.after(next + 1 + low.0), !uncounted.contains(unit) || unit == "a" {
                ahead[next + 1] = (low.0, String(low.1))
                return (p.count, String(value))
            }
        }
        // A screen
        if after == "by", l.open(next), let q = pair(l, next + 1), max(p.high, q.high) > 9, !halfDay.contains(l.after(next + 1 + q.count)), !beforeYear.contains(before) {
            ahead[next + 1] = (q.count, String(q.high * 100 + q.low))
            return (p.count, String(value))
        }
        switch street(l, next, at) {
        case .some(true): return (p.count, String(value))
        case .some(false): return (p.count, nil)
        case nil: break
        }
        guard p.high < 13 else { return nil }
        if measures.contains(after) { return (p.count, String(value)) }
        guard let isLevel = level(l, at, p, after) else { return nil }
        if isLevel {           // "The stock is at two thirty, down from two fifty": the same thing again
            var i = next
            while i < l.bare.count, i < next + 12, !l.ends(i - 1) {
                if let q = pair(l, i), q.high < 13, ["to", "from"].contains(l.w(i - 1)), l.has(turns, i - 5, i - 1), !halfDay.contains(l.after(i + q.count)) { ahead[i] = (q.count, String(q.high * 100 + q.low)) }
                i += 1
            }
        }
        return (p.count, isLevel ? String(value) : nil)
    }
    /// Is "three thirty" the number of a house? true: yes, false: it may be, nil: no.
    private static func street(_ l: Line, _ from: Int, _ at: Int) -> Bool? {
        guard l.open(from - 1), !["until", "till", "before", "after", "since", "by"].contains(l.w(at - 1)) else { return nil }
        var i = from
        while i < from + 4, l.capital(i) {
            if i > from ? streets.contains(l.w(i)) : l.w(i) == "broadway" || ["jalan", "calle", "rue", "avenida", "highway"].contains(l.w(i)) && l.capital(i + 1) {
                return l.w(at - 1) == "at" && l.ends(at - 2) ? false : true          // "At six thirty Main Street was packed"
            }
            guard l.open(i) else { return nil }
            i += 1
        }
        // Without capitals: "I live at one twenty three main street"
        if i == from, l.open(from), !l.capital(from), ["street", "avenue", "boulevard", "road", "lane"].contains(l.w(from + 1)), !Polish.isFunctionWord(l.w(from)), !uncounted.contains(l.w(from)) {
            return l.has(["live", "lives", "lived", "living", "located", "address", "office", "house"], l.start(at), at)
        }
        return nil
    }
    /// "at three fifty": is it a heat, a weight, a price or a count (true), not clear (false), or a time (nil)?
    private static func level(_ l: Line, _ at: Int, _ p: (count: Int, high: Int, low: Int), _ after: String) -> Bool? {
        let s = l.start(at), value = p.high * 100 + p.low, before = l.open(at - 1) ? l.w(at - 1) : ""
        // "The oven repair", "the baking class" and "the roast" are things that happen at a time.
        let hot = (s..<at).contains { i in
            guard heat.contains(l.w(i)) else { return false }
            if ["oven", "ovens", "fryer", "thermostat"].contains(l.w(i)) { return ["at", "to", "on", "up", "down", "is", "was", "be", "should", "stays", "needs", "set", "for", "and", "has"].contains(l.w(i + 1)) }
            return !["the", "a", "our", "my", "your", "this", "sunday"].contains(l.w(i - 1))
        }, warm = hot || l.has(cook, s, at)
        if before == "to" {        // "Preheat the oven to three fifty"
            return hot && (110...550).contains(value) && value % 5 == 0 && l.has(turns.union(heat).subtracting(["to"]), s, at) && !l.has(["from", "until"], at - 5, at) ? true : nil
        }
        guard before == "at", !days.contains(after) else { return nil }
        if warm, (110...550).contains(value), value % 5 == 0 {
            let next = at + p.count
            if after == "for", isStart(l.w(next + 1)) || ["an", "a", "about", "half"].contains(l.w(next + 1)), l.has(["minute", "minutes", "hour", "hours"], next + 2, next + 6) { return true }
            let usual = value > 200 && p.low % 25 == 0 || value == 150
            let told = heat.contains(l.w(s)) || cook.contains(l.w(s)) || (s..<at).contains { i in i > s && (heat.contains(l.w(i)) || cook.contains(l.w(i))) && (!l.open(i - 1) || ["then", "and", "please", "to"].contains(l.w(i - 1))) }
            if usual, !told, l.has(["i'm", "we're", "i'll", "we'll", "let's", "he's", "she's", "they're"], s, at) { return hot ? false : nil }      // "We're baking pies at three twenty five"
            if usual, hot || told { return true }
            if hot, told { return false }
        }
        // "I bench at two twenty five", "we capped it at five fifty"
        if ["bench", "benched", "benching", "squat", "squatted", "squatting", "deadlift", "deadlifted", "deadlifting"].contains(l.w(at - 2)), p.high < 6, p.low % 5 == 0 { return true }
        if l.w(at - 2) == "in", ["weigh", "weighs", "weighed", "weighing"].contains(l.w(at - 3)) { return true }
        if l.has(["capped", "cap", "topped", "maxed", "tops", "maxes", "cruising", "cruised"], max(s, at - 5), at - 1),
           ["capped", "cap", "cruising", "cruised", "out", "it", "that", "them", "us"].contains(l.w(at - 2)) || counted.contains(after) || l.has(levels.union(counted), s, at - 1) { return true }
        if p.high == 1, ["the", "for", "all"].contains(after), l.has(["drive", "drove", "driving", "ride", "rode"], max(s, at - 4), at - 1), l.has(["way", "highway", "motorway", "freeway"], at + p.count + 1, at + p.count + 4) { return true }
        if l.has(["priced", "price", "sells", "trades", "traded", "trading", "valued", "listed"], max(s, at - 3), at - 1), !l.has(levels, s, at - 1) { return false }
        // "The stock is still at two thirty": what is at that number?
        var v = at - 2
        while v > s, little.contains(l.w(v)) { v -= 1 }
        guard v >= s, isAt.contains(l.w(v)) || ["'re", "'s", "'m"].contains(where: l.w(v).hasSuffix) else { return nil }
        if counted.contains(after) { return true }
        if !isAt.contains(l.w(v)) { return l.w(v) == "we're" && !["for", "and", "in"].contains(after) ? false : levels.contains(String(l.w(v).dropLast(2))) ? true : nil }
        var head = v
        while head > s, isAt.contains(l.w(head)) || little.contains(l.w(head)) || ["has", "have", "will", "would", "can", "could"].contains(l.w(head)) { head -= 1 }
        let event = ["closed", "closes", "opened", "ended", "finished", "started", "starts", "came", "comes", "ran", "runs", "landed", "has", "had", "set"].contains(l.w(v))
        func what(_ i: Int) -> Bool? {
            if event, levels.contains(l.w(i)), !["stock", "stocks", "share", "shares", "bitcoin"].contains(l.w(i)) || value == 930 {      // "the bid closes at three thirty" is a time
                return ["bid", "count", "total", "rent", "deposit", "balance", "attendance", "capacity", "output"].contains(l.w(i)) ? nil : false
            }
            if ["bench", "squat", "deadlift", "max"].contains(l.w(i)), p.high > 5 { return nil }
            if levels.contains(l.w(i)) || ["rate", "score"].contains(l.w(i)) && ["heart", "pulse", "resting", "credit"].contains(l.w(i - 1)) { return true }
            return unsure.contains(l.w(i)) ? false : nil
        }
        if let known = what(head) { return known }
        for i in s..<max(s, head) where ["of", "for", "on", "in", "this", "after", "during", "when"].contains(l.w(i + 1)) { if let known = what(i) { return known } }
        return nil
    }

    /// "It costs nineteen ninety nine a month", "from twenty four ninety nine to nineteen ninety nine": looks at every number of the
    /// sentence once, and writes them all down as prices when one of them is. Returns where the sentence ends.
    private static func prices(_ l: Line, _ from: Int, _ ahead: inout [Int: Reading]) -> Int {
        var end = from, found: [(at: Int, count: Int, high: Int, low: Int, price: Bool?)] = []
        while end < l.bare.count, end - from < 40 {
            if let p = pair(l, end) {
                found.append((end, p.count, p.high, p.low, price(l, end, p))); end += p.count
            } else if isStart(l.w(end)) { while isStart(l.w(end)), l.open(end) { end += 1 }; if isStart(l.w(end)) { end += 1 } } else { end += 1 }
            if l.ends(end - 1) { break }
        }
        guard found.contains(where: { $0.high > 9 }) else { return end }
        // "from nineteen ninety nine to twenty four ninety nine": the second one is no year, so neither is the first.
        if found.count > 1 { for i in 1..<found.count {
            let a = found[i - 1], b = found[i], gap = a.at + a.count
            func round(_ n: Int) -> Bool { [0, 5, 9].contains(n % 10) }
            let both = min(a.high, b.high) > 9 && max(a.high, b.high) > 20 || (a.high < b.high ? a.low : b.low) > 59 && max(a.high, b.high) > 9      // "nine ninety nine" is no time either
            if b.at - gap == 1, ["to", "or", "not"].contains(l.w(gap)), both, (19...20).contains(a.high) != (19...20).contains(b.high), round(a.low), round(b.low), !beforeYear.contains(l.w(a.at - 1)) {
                found[i - 1].price = true; found[i].price = true
            }
        } }
        guard found.contains(where: { $0.price != nil }) else { return end }
        let sure = found.contains { $0.price == true && $0.high > 9 }
        for n in found {
            let linked = ["to", "from", "not", "or", "and", "is", "are", "was", "than", "of", "now", "just", "only"].contains(l.w(n.at - 1)) && !halfDay.contains(l.after(n.at + n.count))
            if n.price == true || n.price == nil && sure && linked { ahead[n.at] = (n.count, sure ? "\(n.high)." + (n.low < 10 ? "0" : "") + "\(n.low)" : nil) }
            else if n.price == false { ahead[n.at] = (n.count, nil) }
        }
        return end
    }
    /// true: a price, false: a price or a year, nobody knows, nil: not a price.
    private static func price(_ l: Line, _ at: Int, _ p: (count: Int, high: Int, low: Int)) -> Bool? {
        guard (19...20).contains(p.high) else { return nil }              // the others stay in words anyway, unless they are said together with one of these
        let next = at + p.count, after = l.after(next), before = l.open(at - 1) ? l.w(at - 1) : "", s = l.start(at)
        let recent = p.high == 20 && p.low < 50
        guard !beforeYear.contains(before), !["by", "over"].contains(after), !sizes.contains(after), !uncounted.contains(after) || ["each", "per", "apiece", "a"].contains(after) else { return nil }
        let costly = l.has(dear, s, at) || l.has(dear, next, next + 5)
        func sure(_ yes: Bool = true) -> Bool? { yes && !costly }
        // What comes after it
        if after == "a" || after == "an", each.contains(l.w(next + 1)) { return sure() }
        if ["each", "apiece", "monthly"].contains(after) || after == "per" && !(recent && before == "for") { return sure() }
        if ["with", "plus", "before", "including", "after", "without"].contains(after), ["tip", "tax", "taxes", "shipping", "delivery"].contains(l.w(next + 1)) { return sure() }
        if l.w(next) == "plus", ["tip", "tax", "taxes", "shipping", "delivery"].contains(l.w(next + 1)) { return sure() }
        if before == "the" || before == "a" || before == "our", !recent, ["plan", "tier", "package", "subscription", "deal", "option"].contains(after) { return sure() }
        // What comes before it
        var i = at - 1
        while i > s, at - i < 4, l.open(i), little.contains(l.w(i)) || ["only", "over", "under", "it", "this", "that"].contains(l.w(i)) { i -= 1 }
        guard at > s, l.open(i) else { return nil }
        if paying.contains(l.w(i)) {
            if l.w(i) == "spent", after == "in" || after == "at" || after == "with" { return nil }        // "She spent twenty twenty in London"
            return recent && !after.isEmpty && !Polish.isFunctionWord(after) ? nil : sure()
        }
        if ["comes", "came", "coming", "adds", "added", "amounts", "amounted"].contains(l.w(i - 1)) || ["out", "up"].contains(l.w(i - 1)), before == "to", l.has(["comes", "came", "adds", "added", "amounts", "bill", "total"], s, at) { return sure() }
        if before == "at", l.has(["price", "priced", "pricing", "listed", "sells", "sell", "selling", "retails"], max(s, at - 5), at - 1) { return sure() }
        if before == "for", l.has(buying, max(s, at - 4), at - 1) { return recent ? (["it", "them", "this", "that", "one"].contains(l.w(at - 2)) ? false : nil) : sure() }
        // "The shirt was nineteen fifty"
        let subject = l.w(i - 1), polite = ["please", "sir", "madam", "ma'am"].contains(l.w(next))
        if ["that'll", "that's", "it's", "it'll"].contains(l.w(i)) || l.w(i) == "be" && ["that'll", "will", "it'll"].contains(subject) || ["is", "was"].contains(l.w(i)) && ["it", "that"].contains(subject) {
            if polite { return sure() }
            return after == "for" && (isStart(l.w(next + 1)) || ["a", "both", "all"].contains(l.w(next + 1))) && !["time", "years", "months", "weeks"].contains(l.w(next + 3)) && !uncounted.contains(l.w(next + 2)) ? sure() : nil
        }
        guard ["is", "was", "are", "were"].contains(l.w(i)) else { return nil }
        let usual = p.low % 10 == 0 || p.low % 10 == 5 || p.low % 10 == 9
        if goods.contains(subject) { return sure(usual) }
        if priced.contains(subject) || ["ours", "theirs", "mine", "yours"].contains(subject) && l.has(priced, s, i) { return recent ? nil : sure(usual) }
        // "My jacket was nineteen ninety", "the house is nineteen thirty"
        return p.high == 19 && !datable.contains(subject) && !l.has(datable, s, i) && ["the", "my", "this", "your", "our", "his", "her", "a", "that", "their"].contains(l.w(s)) ? false : nil
    }
    /// "in twenty nineteen", "since eighteen sixty five", "between twenty fifteen and twenty twenty": years that are read in two halves.
    private static func year(_ l: Line, _ at: Int, after last: String) -> Reading? {
        guard let p = pair(l, at), (17...20).contains(p.high) else { return nil }
        if p.high > 18, p.low > 19 { return nil }                              // `read` knows these
        let next = at + p.count, after = l.after(next), before = l.w(at - 1)
        guard !sizes.contains(after), !uncounted.contains(after), !counted.contains(after), !measures.contains(after), !halfDay.contains(after) else { return nil }
        func isYear(_ i: Int) -> Bool { pair(l, i).map { (19...20).contains($0.high) } ?? false }
        let year = String(p.high * 100 + p.low), sure = beforeYear.subtracting(["by", "until", "till", "before", "after", "of", "between"])
        if sure.contains(before) || before == "of" && l.has(["summer", "spring", "winter", "fall", "autumn", "class", "end", "start", "beginning", "middle"], at - 2, at - 1) { return (p.count, year) }
        if ["between", "from"].contains(before), ["and", "to", "until", "till", "through"].contains(after), isYear(next + 1) { return (p.count, year) }
        if ends(before), l.has(["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"], at - 4, at - 1) { return (p.count, year) }
        if p.high > 18, ["by", "until", "till", "before", "after"].contains(before), p.low > 12 || p.high == 19 { return (p.count, year) }
        if ["and", "to", "or", "until", "till", "through"].contains(before), last.count == 4, let y = Int(last), (1700...2099).contains(y) { return (p.count, year) }
        return nil
    }

    // MARK: Versions, ranges and amounts

    /// "two point one point four" → "2.1.4", "ten dot zero dot zero dot one" → "10.0.0.1", "three point one" with a "dot".
    private static func version(_ l: Line, _ at: Int) -> Reading? {
        func piece(_ i: Int, first: Bool) -> (count: Int, text: String, loose: Bool)? {
            let t = l.w(i)
            if let c = t.first, c.isNumber { return t.allSatisfy { $0.isNumber || $0 == "." } ? (1, t, false) : nil }
            if !first, oh.contains(t) { return (1, "0", false) }
            if let p = pair(l, i, dots: true), p.high < 10 { return (p.count, String(p.high * 100 + p.low), first) }      // "one twenty seven dot zero"
            if let n = read(l, i), n.text.allSatisfy(\.isNumber) { return (n.count, n.text, false) }
            var j = i, digits = ""
            while let d = small[l.w(j)] ?? (j > i && oh.contains(l.w(j)) ? 0 : nil), d < 10 { digits += String(d); j += 1; if !l.open(j - 1) { break } }
            return digits.isEmpty ? nil : (j - i, digits, digits.count > 1 && first)
        }
        guard let whole = piece(at, first: true) else { return nil }
        var i = at + whole.count, text = whole.text, n = 1, dots = false
        while l.open(i - 1), l.open(i), l.w(i) == "point" || l.w(i) == "dot", n == 1 || (l.w(i) == "dot") == dots, let p = piece(i + 1, first: false) {
            dots = l.w(i) == "dot"; text += "." + p.text; i += 1 + p.count; n += 1
        }
        let pieces = text.split(separator: ".").count
        guard n > 1, pieces > 2 || dots, !isStart(l.after(i)) else { return nil }
        return (i - at, whole.loose && pieces < 4 ? nil : text)       // "one twenty seven dot zero dot one": something is missing
    }
    /// "eight to ten", "nine out of ten", "five, ten, fifteen": one small number and one big one together stay in words, not one of each.
    private static func range(_ l: Line, _ at: Int) -> Int {
        var i = at, end = at, n = 0, low = false, high = false, clocks = false, most = 0, commas = 0
        while isStart(l.w(i)) {
            let count: Int
            if let p = pair(l, i), !(p.high > 16 && p.high < 21) || n > 0 && clocks {   // "twelve and one thirty", "from nine fifty to nineteen thirty"
                guard p.high < 13 || clocks, p.low < 60, p.low % 5 == 0 else { break }
                if p.high < 13 { low = true; clocks = true } else { high = true }
                count = p.count
            } else if let d = decimal(l, i) { count = d.count; high = true; most = 100 }
            else if let r = read(l, i) {
                if pair(l, i) != nil || side(l, i) > 0 { break }                       // a year, or a row of numbers
                count = r.count; high = true; most = max(most, Int(r.text) ?? 100)
            } else { count = 1; low = true; if isStart(l.after(i + 1)) || ["hundred", "point", "dot"].contains(l.after(i + 1)) { break } }
            end = i + count; n += 1; i = end
            if l.after(i) == "percent" { i += 1 }
            if !l.open(i - 1) {
                guard l.words[i - 1].text.last == "," else { break }
                if ["and", "or"].contains(l.w(i)), l.open(i) { i += 1 } else { commas += 1 }
            } else if ["to", "or", "and", "by", "through", "in", "of", "plus", "minus", "times", "past"].contains(l.w(i)), l.open(i) {
                i += 1
                if ["maybe", "even", "minus"].contains(l.w(i)), l.open(i) { i += 1 }
            } else if l.w(i) == "out", l.after(i + 1) == "of" { i += 2 } else { break }
        }
        return n > 1 && low && high && (n > 2 || commas == 0 || most <= 20) ? end - at : 0
    }
    /// "three dollars fifty", "one meter seventy five", "forty euros fifty": in words, or all of it in digits, but not half.
    private static func coins(_ l: Line, _ at: Int) -> Int {
        let units: Set<String> = ["dollar", "dollars", "euro", "euros", "pound", "pounds", "buck", "bucks", "quid", "meter", "meters", "metre", "metres", "hour", "hours", "minute", "minutes", "foot", "feet"]
        func rest(_ i: Int) -> Int? {              // "seventy five", with nothing counted after it
            guard isStart(l.w(i)), side(l, i) == 0, let n = read(l, i), n.text.count == 2 else { return nil }
            let after = l.after(i + n.count)
            if ["cents", "inches"].contains(after) { return small[l.w(at)].map { $0 < 10 } ?? true && (at < i || small[l.w(at - 2)].map { $0 < 10 } ?? true) ? n.count : nil }
            return uncounted.contains(after) && !["a", "each", "per", "apiece"].contains(after) || sizes.contains(after) || measures.contains(after) || counted.contains(after) || ["percent", "out"].contains(after) ? nil : n.count
        }
        // "a hundred and fifty": the start of it is in words already
        if ["hundred", "thousand"].contains(l.w(l.w(at - 1) == "and" ? at - 2 : at - 1)), l.open(at - 1), l.open(at - 2), !(isStart(l.w(at - 3)) && l.w(at - 1) == "and" && ["hundred", "thousand"].contains(l.w(at + 1))) { return max(1, read(l, at)?.count ?? 1) }
        if units.contains(l.w(at - 1)), l.open(at - 1), l.open(at - 2), isStart(l.w(at - 2)) || ["a", "an"].contains(l.w(at - 2)) { return rest(at) ?? 0 }
        guard side(l, at) == 0, let n = read(l, at), case let unit = at + n.count, units.contains(l.after(unit)), l.open(unit), let m = rest(unit + 1) else { return 0 }
        return unit + 1 + m - at
    }
    /// How many words from here are numbers said side by side ("ten fifteen", "five five five"), or 0 when they make one number.
    private static func side(_ l: Line, _ at: Int) -> Int {
        var end = at
        func number(_ i: Int) -> Bool { isStart(l.w(i)) }
        guard number(at) else { return 0 }
        var pieces = 0
        while number(end) {
            let n = max(1, read(l, end)?.count ?? 1)
            end += n; pieces += 1
            if !l.open(end - 1) { break }
            if ["oh", "o"].contains(l.w(end)), number(end + 1) { end += 1; pieces += 1 }
        }
        return pieces > 1 ? end - at : 0
    }
    /// "nineteen nineties" → "1990s", "eighteen hundreds" → "1800s".
    private static func decade(_ l: Line, _ at: Int) -> Reading? {
        var p = parts(l.w(at)), n = 1
        if p.count == 1, l.open(at) { p += parts(l.w(at + 1)); n = 2 }
        guard p.count == 2, let century = small[p[0]] ?? tens[p[0]], (13...20).contains(century), let d = decades[p[1]] else { return nil }
        return (n, "\(century * 100 + d)s")
    }
    /// "three point two", "one point five million", "twenty point five percent", "three point eleven", "two point oh".
    private static func decimal(_ l: Line, _ at: Int) -> Reading? {
        guard isStart(l.w(at)) else { return nil }
        let whole = read(l, at) ?? (1, String(small[l.w(at)] ?? 0))
        var i = at + whole.count
        guard l.open(i - 1), l.w(i) == "point", l.open(i), !whole.text.contains(" ") else { return nil }
        i += 1
        var digits = ""
        while let d = small[l.w(i)], d < 10 { digits += String(d); i += 1; if !l.open(i - 1) { break } }
        if digits.isEmpty || l.open(i - 1), oh.contains(l.w(i)), !["my", "no", "well", "yes", "yeah", "god", "wait"].contains(l.after(i + 1)), !isStart(l.after(i + 1)) { digits += "0"; i += 1 }
        // "three point eleven", but not "one point ten minutes later"
        if digits.isEmpty, isStart(l.w(i)), let n = read(l, i), n.text.count == 2, l.after(i + n.count) == "percent" || !uncounted.contains(l.after(i + n.count)), !sizes.contains(l.after(i + n.count)) { digits = n.text; i += n.count }
        guard !digits.isEmpty, !isStart(l.after(i)) else { return nil }
        // "At one point ten cats lived here"
        if whole.text == "1", ["at", "by"].contains(l.w(at - 1)), !l.after(i).isEmpty, !["percent", "thousand", "million", "billion"].contains(l.after(i)) { return nil }
        if l.after(i) == "percent" { return (i + 1 - at, "\(whole.text).\(digits)%") }
        if ["thousand", "million", "billion"].contains(l.after(i)) { return (i + 1 - at, "\(whole.text).\(digits) \(l.w(i))") }
        return (i - at, "\(whole.text).\(digits)")
    }
    /// "at six thirty", "six thirty pm", "from nine oh five to ten fifteen".
    private static func clock(_ l: Line, _ at: Int, linked: Bool) -> Reading? {
        func w(_ i: Int) -> String { l.w(i) }
        func open(_ i: Int) -> Bool { l.open(i) }
        if let t = dotted(l, at) { return (1, t) }
        guard let hour = small[w(at)] ?? hourDigits(w(at)), (1...12).contains(hour), open(at) else { return nil }
        var n = 2, oh = false; let minute: Int
        if ["oh", "o"].contains(w(at + 1)), open(at + 1), let m = small[w(at + 2)], (1...9).contains(m) { minute = m; n = 3; oh = true }
        else if let m = small[w(at + 1)], m >= 10 { minute = m }
        else if hourDigits(w(at)) != nil, let m = minuteDigits(w(at + 1)) { minute = m }      // the model writes "at 7 30" now and then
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
        if isStart(after) || after.first?.isNumber == true || uncounted.contains(after) { return nil }
        if after.contains("-") { return nil }
        let said = halfDay.contains(after)
        let previous = w(at - 1)
        guard said || (linked && ["to", "and", "or"].contains(previous)) || ["at", "until", "till", "before", "after", "since"].contains(previous) || (oh && ["by", "around", "from"].contains(previous)) else { return nil }
        return (n, "\(hour):" + (minute < 10 ? "0" : "") + "\(minute)")
    }
    /// The model also writes "at 7.30". Next to a rate, a price or a version it stays what it is.
    private static func dotted(_ l: Line, _ at: Int) -> String? {
        func w(_ i: Int) -> String { l.w(i) }
        let words = l.words, p = w(at).split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 2, let h = hourDigits(p[0]), minuteDigits(p[1]) != nil, ["at", "until", "till", "before", "after"].contains(w(at - 1)) else { return nil }
        let half = halfDay.contains(w(at + 1)), ends = words[at].text.last.map { ".,?!;:".contains($0) } == true
        guard half || ends || ["", "today", "tonight", "tomorrow", "on", "in", "and", "or", "for", "sharp", "if", "so", "then", "with"].contains(w(at + 1)) else { return nil }
        let money: Set<String> = ["rate", "rates", "price", "prices", "priced", "stock", "stocks", "version", "closed", "trading", "traded", "yield", "yields", "score", "rated", "average", "gpa", "ph"]
        guard half || !l.bare[max(0, at - 8)..<at].contains(where: { money.contains($0) }) else { return nil }
        return "\(h):\(p[1])"
    }
    private static func hourDigits(_ s: String) -> Int? { s.count <= 2 && s.allSatisfy(\.isASCII) ? Int(s).flatMap { (1...12).contains($0) && s.first != "0" ? $0 : nil } : nil }
    private static func minuteDigits(_ s: String) -> Int? { s.count == 2 && s.allSatisfy { $0.isASCII && $0.isNumber } ? Int(s).flatMap { $0 < 60 ? $0 : nil } : nil }
    private static func parts(_ s: String) -> [String] { s.split(separator: "-").map(String.init) }
    private static func isStart(_ s: String) -> Bool { let p = parts(s); return !p.isEmpty && p.allSatisfy { small[$0] != nil || tens[$0] != nil } }

    /// The longest number that starts at `at`, or nil when it is better left as words.
    private static func read(_ l: Line, _ at: Int) -> (count: Int, text: String)? {
        let words = l.words
        var total = 0, group = 0, i = at, lastKind = 0      // 0 nothing, 1 unit/teen, 2 tens, 3 hundred, 4 thousand and up
        var first: Int?                                      // "twenty" of "twenty twenty six"
        var scale = "", ended = false
        loop: while i < words.count, !ended {
            let raw = words[i].text, w = l.w(i)
            var kind = lastKind, g = group, t = total, f = first
            if w == "and", lastKind == 3 || lastKind == 4, i + 1 < words.count, isStart(l.w(i + 1)), !raw.hasSuffix(",") {
                // "between two hundred and three hundred", "one thousand and two thousand": two numbers.
                var k = i + 1, most = 0
                while k < words.count, k < i + 7, isStart(l.w(k)) || ["hundred", "thousand", "million"].contains(l.w(k)) || l.w(k) == "and" && isStart(l.w(k + 1)) && most > 0 { most = max(most, ["hundred": 3, "thousand": 4, "million": 5][l.w(k)] ?? 0); if !l.open(k) { break }; k += 1 }
                // "one hundred and fifteen thousand" is one.
                if lastKind == 3, most > 3, !(i + 1..<k).contains(where: { l.w($0) == "hundred" }), k == words.count || !["hundred"].contains(l.w(k)), at == 0 || !["between", "from"].contains(l.w(at - 1)) { i += 1; continue }
                if most >= lastKind || most > 0 && lastKind == 3 { break loop }
                i += 1; continue
            }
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
        let next = i < words.count && l.w(i) == "and" && lastKind >= 3 ? i + 1 : i
        if !ended, next < words.count, ends(l.w(next)) { return (i - at, words[at..<i].map(\.text).joined(separator: " ")) }
        guard value >= 10 || !scale.isEmpty, i > at else { return nil }
        // "nineteen twelve", "twenty ten": a year said in two halves.
        let text = value >= 10_000 ? value.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US"))) : String(value)
        return (i - at, scale.isEmpty ? text : text + " " + scale)
    }
}
