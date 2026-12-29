import Foundation

/// Reads the whole text and marks every word: it stays, it goes (a restart, a repeat, a word taken back), or it belongs to a list.
/// A small model of its own that runs on the processor in a few milliseconds. It can only leave words out or put them on separate
/// lines, never write new ones. English only. What the plain rules in `Repeats`, `Polish` and `Lists` know comes first.
public final class Tidy: @unchecked Sendable {
    typealias Word = LiveTranscript.Word
    enum Mark: Int { case stays, goes, begins, inside }
    public static let shared = Tidy()
    /// Where the model is: inside the app or the keyboard, or in the source folder for the checks.
    public static var file: URL? = {
        if let u = Bundle.main.url(forResource: "Tidy", withExtension: "model") { return u }
        #if os(macOS)
        let u = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Tidy.model")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
        #else
        return nil
        #endif
    }()
    /// How sure the model has to be before a word goes. A word too many is a small thing, a missing one is not.
    static let sure: Float = 0.7
    /// Next to a word that goes, less is enough: a false start goes whole or not at all.
    private static let near: Float = 0.4
    private static let most = 190          // pieces of words read at once

    private let lock = NSLock()
    private var reader: TidyReader?, tried = false
    private var last: (words: [String], marks: [Mark])?

    /// Opens the model; takes a few milliseconds. Safe to call often.
    public func open() {
        lock.lock(); defer { lock.unlock() }
        guard !tried, let f = Self.file else { return }
        tried = true
        let t = nowMs()
        reader = TidyReader(f)
        if !EnglishWords.isThere { Log.write("tidy: the list of English words is missing") }
        Log.write(reader == nil ? "tidy: the model cannot be opened" : String(format: "tidy: ready in %.0f ms", nowMs() - t))
    }
    public var isReady: Bool { lock.lock(); defer { lock.unlock() }; return reader != nil }

    // MARK: Reading

    /// One mark for every word, or nil when the model is not there.
    func marks(_ words: [String]) -> [Mark]? {
        open()
        lock.lock(); defer { lock.unlock() }
        guard let reader, !words.isEmpty else { return nil }
        if let last, last.words == words { return last.marks }
        var out: [Mark] = [], close: [Bool] = [], from = 0
        // Long texts are read in parts that end with a sentence.
        while from < words.count {
            var ids: [Int32] = [101], at: [Int] = [], i = from, stop: (word: Int, ids: Int)?
            while i < words.count {
                let p = split(words[i])
                if ids.count + p.count > Self.most { break }
                at.append(ids.count); ids += p; i += 1
                if ".?!".contains(words[i - 1].last ?? " ") { stop = (i, ids.count) }
            }
            if i < words.count, let s = stop, s.word > from { i = s.word; ids.removeLast(ids.count - s.ids); at.removeLast(at.count - (i - from)) }
            guard i > from else { return nil }
            ids.append(102)
            let y = reader.read(ids)
            for (k, a) in at.enumerated() {
                // A word without any letters or signs the model knows stays.
                if k + 1 < at.count ? at[k + 1] == a : ids.count - 1 == a { out.append(.stays); close.append(false); continue }
                var p = Array(y[(a * 4)..<(a * 4 + 4)])
                close.append(p[1] >= Self.near)
                if p[1] < Self.sure { p[1] = 0 }
                out.append(Mark(rawValue: p.indices.max { p[$0] < p[$1] }!)!)
            }
            from = i
        }
        for i in out.indices.dropFirst() where close[i] && out[i - 1] == .goes { out[i] = .goes }
        for i in out.indices.dropLast().reversed() where close[i] && out[i + 1] == .goes { out[i] = .goes }
        last = (words, out)
        return out
    }
    /// The pieces of a word the model was made with: small letters, no accents, signs on their own.
    private func split(_ word: String) -> [Int32] {
        var parts: [String] = [], now = ""
        for c in word.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars where c.properties.generalCategory != .nonspacingMark {
            let sign = c.isASCII ? !(c.properties.isAlphabetic || (48...57).contains(c.value)) : [.connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation].contains(c.properties.generalCategory)
            if sign { if !now.isEmpty { parts.append(now); now = "" }; parts.append(String(c)) } else { now.unicodeScalars.append(c) }
        }
        if !now.isEmpty { parts.append(now) }
        var out: [Int32] = []
        for p in parts {
            let c = Array(p); var i = 0, own: [Int32] = []
            while i < c.count {
                var e = c.count, hit: Int32?
                while e > i { if let v = reader!.pieces[(i > 0 ? "##" : "") + String(c[i..<e])] { hit = v; break }; e -= 1 }
                guard let hit else { own = [100]; break }
                own.append(hit); i = e
            }
            out += own
        }
        return out
    }

    // MARK: Leaving words out

    private static let fillers: Set<String> = ["um", "uh", "uhm", "er", "erm", "hmm", "like", "you", "know", "i", "mean", "well", "so", "basically", "okay"]
    /// Words that only lead from one thing on a list to the next.
    static let links: Set<String> = Set("and then also plus finally lastly next first second third fourth fifth sixth seventh firstly secondly thirdly number point step one two three four five six seven eight nine ten the last thing is that of all after to we have as well maybe".split(separator: " ").map(String.init))
    /// These say something on their own.
    private static let replies: Set<String> = ["uh-huh", "mm-hmm", "anyway", "anyways", "yeah", "yes", "no", "okay", "ok", "please", "sorry", "thanks", "right", "well", "oh"]
    /// "… on the way home", "… before Friday": what may follow the last thing on a list and still belong to the sentence in front of it.
    static let tails: Set<String> = ["on", "for", "before", "by", "from", "at", "in", "today", "tomorrow", "tonight", "please", "this", "as", "if", "to", "with", "after", "when", "later", "now", "next", "until"]
    private static let asking: Set<String> = ["can", "could", "would", "will", "should", "do", "did", "does", "is", "are", "may"]
    private static let taking: Set<String> = ["no", "wait", "sorry", "actually", "mean", "meant", "rather", "scratch", "oops", "make", "correction"]
    private static let times: Set<String> = ["next", "this", "tomorrow", "today", "half", "quarter", "after", "before", "any", "every", "earlier", "around", "about", "maybe", "whenever", "early", "late"]
    static let verbs: Set<String> = ["works", "work", "is", "was", "would", "will", "could", "can", "might", "sounds", "seems", "suits", "isn't", "doesn't", "won't", "can't", "looks", "has", "may", "should"]
    private static func isPlanStart(_ next: ArraySlice<String>) -> Bool { next.first.map { Polish.isPlan($0) || times.contains($0) } ?? false }
    private static func isNot(_ b: String) -> Bool { ["not", "never", "no", "nobody", "nothing", "without"].contains(b) || b.hasSuffix("n't") || b.hasSuffix("n’t") }

    /// The words without restarts, repeats and what was taken back. What stands between the things of a list stays: that is for `list`.
    func clean(_ words: [Word]) -> [Word] {
        guard words.count >= 2, let m = marks(words.map(\.text)) else { return words }
        let b = words.map { Polish.bare($0.text) }
        // Counting words the plain rules need for their list ("step one, … step two, …") are no slips.
        let counted = Lists.text(words) != nil
        var goes = m.map { $0 == .goes }, i = 0
        let held = Held.marks(words)
        // "Draft a reply [saying] we [accept the offer, hold on,] saying we'd like …": one start, not two.
        for k in goes.indices.dropFirst() where !goes[k] && goes[k - 1] {
            guard let on = (k..<min(goes.count, k + 4)).first(where: { goes[$0] }), let e = goes[on...].firstIndex(of: false) else { continue }
            let p = goes[..<k].lastIndex(of: false).map { $0 + 1 } ?? 0
            if b[e] == b[p], !["it", "them", "him", "her"].contains(b[min(e + 1, b.count - 1)]), on == k + 1 && Polish.isFunctionWord(b[k]) || (on..<e).contains(where: { Self.isCue(b, $0, e) || ["hold", "hang"].contains(b[$0]) }) && !words[p..<on].contains(where: { ",.?!".contains($0.text.last ?? " ") }) { for q in k..<on { goes[q] = true } }
        }
        while i < words.count {
            guard goes[i] else { i += 1; continue }
            var e = i; while e < words.count, goes[e] { e += 1 }
            // "[a projector, an HDMI cable, sorry,] a USB cable": only the last thing was wrong.
            if e + 1 < words.count, let c = (i..<e).first(where: { Self.isCue(b, $0, e) }), let p = (i..<max(i, c - 1)).last(where: { words[$0].text.last == "," }), p + 1 < c, Self.small.contains(b[p + 1]) {
                let s = Self.small.contains(b[i]) ? i : i - 1, to = Self.small.contains(b[e]) ? e : e - 1
                if s >= 0, to > c, Self.small.contains(b[s]), Self.small.contains(b[to]), to + 1 < words.count, b[s + 1] != b[to + 1] { for k in i...p { goes[k] = false }; if to < e { goes[to] = false; e = to }; i = p + 1 }
            }
            // "[Was it you who,] was it you who left": only one of the two goes.
            if let k = (2..<max(3, e - i)).last(where: { $0 < e - i && i + 2 * $0 > e && i + 2 * $0 <= b.count && b[i..<(i + $0)] == b[(i + $0)..<(i + 2 * $0)] }) { for q in (i + k)..<e { goes[q] = false }; e = i + k }
            let last = words[e - 1].text.last ?? " ", begin = (0..<i).last { ".?!".contains(words[$0].text.last ?? " ") }.map { $0 + 1 } ?? 0
            // "[Print the report, wait, no,] email the report": what to do was wrong, not the thing.
            if (1...2).contains(i - begin), Self.small.contains(b[i]), e + 1 < words.count, Self.small.contains(b[e + 1]), !Polish.isFunctionWord(b[begin]), !Polish.isFunctionWord(b[e]), (i..<e).contains(where: { Self.isCue(b, $0, e) }), b[i + 1] == b[min(e + 2, b.count - 1)] { for k in begin..<i { goes[k] = true }; i = e; continue }
            var stop = (e..<words.count).first { ".?!".contains(words[$0].text.last ?? " ") } ?? words.count - 1
            // "the printer on [the fourth floor, no] the fifth floor, is jammed"
            if let c = (i..<e).first(where: { Self.isCue(b, $0, e) }), c > i, let k = (e..<min(words.count, e + 5)).first(where: { words[$0].text.last == "," }), k - e == c - 1 - i, k > e, b[k] == b[c - 1], b[e] == b[i] { stop = k }
            // "the photo of the [garden. Then the story about the] garden. Then …"
            let twoSentences = e - i > 3 && e + 1 < words.count && words[i..<(e - 1)].contains { ".?!".contains($0.text.last ?? " ") } && b[i + 1] != b[e + 1] && !(i..<e).contains { Self.isCue(b, $0, e) }
            if twoSentences || !Self.takesPlace(b, i, e, begin: begin, stop: stop, asked: stop < words.count && words[stop].text.last == "?") || Self.comesBack(words, b, i, e, begin: begin) || !allowed(b, i, e, pause: !last.isLetter, paused: i > 0 && !(words[i - 1].text.last ?? "a").isLetter, capital: e < words.count && words[e].text.first?.isUppercase == true, ended: ".?!".contains(last), start: i > 0 && ".?!".contains(words[i - 1].text.last ?? " "), listed: counted || e < words.count && m[e] == .begins, named: e - i == 1 && e < words.count && words[i].text.first?.isUppercase == true && words[e].text.first?.isUppercase == true && i > begin, echo: b[i] != b[min(e, b.count - 1)] && Self.echoes(words, b, i, e, begin)) {
                for k in i..<e { goes[k] = false }
                // "What happened was, [the driver,] the driver took …": what is said again word for word goes all the same.
                if e < words.count, let n = (2..<max(3, e - i)).last(where: { $0 < e - i && e + $0 <= b.count && b[(e - $0)..<e] == b[e..<(e + $0)] }), !words[(e - n)..<(e - 1)].contains(where: { ".?!".contains($0.text.last ?? " ") }), !Self.comesBack(words, b, e - n, e, begin: begin) { for k in (e - n)..<e { goes[k] = true } }
            }
            // "If [you could,] could you open the window?": the "if" goes with the start it belongs to.
            else if i > 0, b[i - 1] == "if", e + 1 < words.count, Self.asking.contains(b[e]), ["you", "we", "i", "he", "she", "they", "it"].contains(b[e + 1]), b[i..<e].contains(b[e]) { goes[i - 1] = true }
            // "Make the title [bigger, sorry,] make the text smaller": the thought starts anew, so all of it goes.
            else if e < words.count, !b[i..<e].contains(b[e]), !(Self.small.contains(b[e]) && Self.small.contains(b[i])), !(b[e] == "i" && e + 1 < words.count && b[e + 1] == "mean"), (i..<e).contains(where: { Self.isCue(b, $0, e) }),
                    let p = (max(0, i - 8)..<i).last(where: { b[$0] == b[e] }), !words[p..<i].contains(where: { ".?!".contains($0.text.last ?? " ") }), !Self.isReason(b[p..<e], b[e...]) {
                // "Paint the fence [white, no, paint it] grey": "it" is still the fence.
                let points = e + 2 < words.count && ["it", "them", "him", "her"].contains(b[e + 1]) && !b[p..<e].contains(b[e + 1])
                let named = points && b[(p + 1)..<i].contains { !Polish.isFunctionWord($0) }
                let made = (i..<(e - 1)).contains { b[$0] == "make" && ["it", "that"].contains(b[$0 + 1]) } && b[(p + 1)..<i].contains(where: Self.places.contains)
                if made || points && !named || !Self.takesPlace(b, p, e, begin: begin, stop: stop, asked: words[stop].text.last == "?") { for k in p..<e { goes[k] = false } } else { for k in p..<i { goes[k] = !named } }
                if named { goes[e] = true; goes[e + 1] = true; e += 2 }
            }
            // "I have to leave [early, sorry,] I have an appointment": a whole new thought does not take the place of one word.
            else if i > 0, e + 1 < words.count, b[i] != b[e], !".?!".contains(words[i - 1].text.last ?? " "), (i..<e).contains(where: { Self.isCue(b, $0, e) }), Self.isThought(b, e, after: b[((0..<i).last { ".?!".contains(words[$0].text.last ?? " ") } ?? -1) + 1..<i]) { for k in i..<e { goes[k] = false } }
            // "all the [JPEG files, I mean] PNG files"
            if i < e, i < goes.count, goes[i], let c = (i..<e).first(where: { Self.isCue(b, $0, e) }), let k = (1...2).first(where: { e + $0 < b.count && b[e + $0] == b[i] }), !Polish.isFunctionWord(b[i]), c - i <= 2, i - k > begin, !b[(i - k)..<i].contains(where: Polish.isFunctionWord), !b[e..<(e + k)].contains(where: Polish.isFunctionWord) { for q in (i - k)..<i { goes[q] = true } }
            i = e
        }
        // Whatever touches a word that is meant stays whole.
        i = 0
        while i < goes.count {
            guard goes[i] else { i += 1; continue }
            var e = i; while e < goes.count, goes[e] { e += 1 }
            // A "no" or "sorry" that goes alone would leave the wrong word and the right one side by side, and nobody could tell which.
            let mid = i > 0 && !".?!".contains(words[i - 1].text.last ?? " "), begun = (0..<i).last { ".?!".contains(words[$0].text.last ?? " ") }.map { $0 + 1 } ?? 0
            // "one point zero point zero", "ten dot zero dot zero dot one": every word counts.
            let version = b[i..<e].allSatisfy { Polish.isNumber($0) || ["point", "dot", "oh"].contains($0) } && b[max(0, i - 2)..<min(b.count, e + 2)].contains { $0 == "point" || $0 == "dot" }
            let alone = mid && b[i..<e].contains(where: Self.taking.contains) && b[i..<e].allSatisfy { Self.taking.contains($0) || ["i", "hold", "hang", "on", "it", "that", "oh"].contains($0) }
            // "Yeah, I mean, why not?" and "working, I mean?" lose nothing.
            let says = b[i..<e].allSatisfy { ["i", "mean"].contains($0) } && (i == 1 || i > 0 && e < words.count && (b[i - 1].hasSuffix("ly") || Polish.isFunctionWord(b[i - 1]) && !["it", "that", "this", "them", "him", "her", "you", "me", "us", "in", "on", "off", "up", "down", "out"].contains(b[i - 1]) || b[e] == "if" || Self.helpers.contains(b[e]) || Self.lacks.contains(b[e]) || ["more", "less", "some"].contains(b[e]) || Self.small.contains(b[e]) && Polish.isFunctionWord(b[i - 1]) == false && Kinds.of(words[max(0, i - 8)..<i].map(\.text)).last == .verb) || ".?!".contains(words[max(0, i - 2)].text.last ?? " ") || ".?!".contains(words[e - 1].text.last ?? " ") || e == words.count)
            // "an aisle seat, actually window", "a hot latte, no, iced": it may as well be the word in front that is wrong.
            let vague = e < words.count && (e + 1 == words.count || ".?!".contains(words[e].text.last ?? " ")) && i > 1 && mid && !Polish.isFunctionWord(b[i - 1]) && i + 1 < e && !Polish.isFunctionWord(b[i]) && !Polish.isPlan(b[i]) && !b[i].hasSuffix("ly") && !Polish.isPlan(b[i - 1]) && b[(i + 1)..<e].allSatisfy({ Self.taking.contains($0) || ["i", "mean", "wait", "hold", "hang", "on", "oh"].contains($0) }) && {
                let k = Kinds.of(words[max(0, i - 6)...i].map(\.text)).suffix(2), new = Kinds.of(["it", "is", words[e].text])[2]
                return k.last == .noun && (k.first == .noun && Self.small.contains(b[i - 2]) && !Polish.isNameLike(words[i].text) || k.first == .adjective && (new == .adjective || b[e].hasSuffix("ed")))
            }()
            // "This blood test can show if you know, this blood test can show …", "Do you know if, no wait, know what …": all of it starts anew.
            let anew = e < b.count && (zip(b[i..<e], b[e...]).prefix { $0 == $1 }.count).advanced(by: 0) >= 3 && (zip(b[i..<e], b[e...]).prefix { $0 == $1 }.count < e - i || Self.runsOn(words[e - 1]) && 2 * e - i < words.count && Self.runsOn(words[2 * e - i - 1])) || e < b.count && b[i] == b[e] && !held[e - 1] && Self.isCue(b, e - 1, e) && e - i >= 3
            // "The keys are under | in the mailbox": the place in front has nothing left to stand with.
            let stranded = e < b.count && i > 0 && Self.places.contains(b[i - 1]) && Self.places.contains(b[e]) && b[i - 1] != b[e] && b[i..<e].contains(where: Self.taking.contains)
            let taken = (i..<min(goes.count, e + 2)).contains { held[$0] && ($0 < e || words[$0].text.last == ",") && (Self.taking.contains(b[$0]) || b[$0] == "hold") && b[$0] != "i" }
            let cues = b[i..<e].contains(where: Self.taking.contains)
            // "in Graz, well, near Graz"
            if e + 1 < b.count, i > begun, Self.places.contains(b[i - 1]), Self.places.contains(b[e]), b[i - 1] != b[e], b[i] == b[e + 1] { goes[i - 1] = true; i = e; continue }
            // "I grew up in Spain, actually, near the coast": that says more, it takes nothing back.
            let more = e < b.count && ["near", "with", "by"].contains(b[e]) && b[i] != b[e] && Self.places.contains(b[i]) && b[i..<e].filter(Self.taking.contains) == ["actually"] && words[e - 1].text.last == "," && e - i > 2 && words[e - 2].text.last == ","
            // "I'm up to here with it, up to here": nothing new comes after it.
            let ending = e < b.count ? (e..<b.count).first { ".?!".contains(words[$0].text.last ?? " ") }.map { $0 - e + 1 } ?? 0 : 0
            let echoed = ending > 1 && ending < 4 && !cues && ending < e - i && mid && b[i..<(i + ending)] == b[e..<(e + ending)]
            // "Do it today, or rather, start today": something to do of its own.
            if e + 1 < b.count, b[i..<e].contains("rather"), i > begun, Kinds.isDoing(b[e]), !Kinds.isDoing(b[i]), b[e...].prefix(8).contains(b[i]) {
                if Kinds.isDoing(b[begun]) { for k in begun..<i { goes[k] = true } } else { for k in i..<e { goes[k] = false } }
                i = e; continue
            }
            // "Send the welcome email, and make it async.": something more to do, no slip.
            if e - i == 3, mid, ["and", "then", "but"].contains(b[i]), b[i + 1] == "make", ["it", "them"].contains(b[i + 2]), e < b.count, words[i + 2].text.last?.isLetter == true { for k in i..<e { goes[k] = false }; i = e; continue }
            // "butter, sugar, [and] flour": the last thing in a row keeps its "and".
            if e - i == 1, mid, e < b.count, b[i] == "and", b[e] != "and", i < 2 || b[i - 1] != "and", words[i].text.last?.isLetter == true { goes[i] = false; i = e; continue }
            // "We have to talk, [so] call me, text me or email me.": it says why.
            if e - i == 1, mid, e < b.count, ["so", "but", "otherwise"].contains(b[i]), b[e] != b[i], b[i - 1] != b[i], words[i - 1].text.last == ",", words[i].text.last?.isLetter == true { goes[i] = false; i = e; continue }
            // "Add the tape and wait wait two seconds": only the double goes.
            if e - i == 2, mid, e < b.count, b[i] == "and", b[i + 1] == b[e], words[i + 1].text.last?.isLetter == true { goes[i] = false; i = e; continue }
            // "The report is is due": one of them stays.
            if i > 0, e < b.count, e - i >= 2, b[e] != b[i], b[i - 1] != b[i], b[i..<e].allSatisfy({ $0 == b[i] }), !["um", "uh", "no"].contains(b[i]) { goes[e - 1] = false }
            // "all [lowercase, no,] capital S"
            if i > 0, e < b.count, b[i - 1] == "all", ["lowercase", "uppercase", "caps", "capitals"].contains(b[i]), ["capital", "one", "first"].contains(b[e]), cues { goes[i - 1] = true }
            // "can [you] check the pump", "[one] margherita, one pepperoni": one small word that is said once is no slip, and the sentence needs it.
            let once = e - i == 1 && e < b.count && b[i] != b[e] && (i == 0 || b[i] != b[i - 1]) && (i > 0 && !b[e...].prefix(3).contains(b[i]) && ["you", "we", "i", "he", "she", "they"].contains(b[i]) && Self.asking.contains(b[i - 1]) && !Self.subjects.contains(b[e]) && !Self.asking.contains(b[e])
                || Polish.isNumber(b[i]) && !Polish.isNumber(b[e]) && !Polish.isFunctionWord(b[e]))
            // "broke with the [update on Thursday, no,] on Friday": the thing itself was right.
            if i > begun, e < b.count, Self.pointing.contains(b[i - 1]), !["this", "that", "these", "those"].contains(b[i - 1]), Self.places.contains(b[e]), !Polish.isFunctionWord(b[i]) {
                let k = (i + 1..<e).first { b[$0] == b[e] } ?? e
                for q in i..<k { goes[q] = false }
                i = k; if k < e, !held[k..<e].contains(true) { i = e }; if k == e { continue } else if i == e { continue }
            }
            // "I'm so great. I [mean,] look at me."
            if e - i == 1, b[i] == "mean", i == begun + 1, b[i - 1] == "i", !words[i].text.last!.isLetter { goes[i - 1] = true }
            if once || more || echoed || taken || !cues && Self.addsTo(words, b, i, e, begun) || Self.breaks(words, b, i, e, begun) || Self.isWhole(words, b, i, e) || vague || version || stranded || alone && !says || held[i..<e].contains(true) && (!anew || held[i..<min(held.count, 2 * e - i)].allSatisfy { $0 } || e > 2 && b[e - 1] == "mean" && b[e - 3] == "and") { for k in i..<e { goes[k] = false } }
            // "I need it in [a day, no,] two": the "a" belongs to the day.
            else if i > 0, e < b.count, ["a", "an"].contains(b[i - 1]), Polish.isNumber(b[e]), b[e] != "one", !b[e].contains(where: \.isLetter) || !["hundred", "thousand", "million", "dozen"].contains(b[e]), b[i..<e].contains(where: Self.taking.contains) { goes[i - 1] = true }
            i = e
        }
        // "Tuesday [we lay the floor. No, sorry,] Wednesday we lay the floor": two days side by side say nothing.
        for k in goes.indices.dropFirst() where goes[k - 1] && !goes[k] && Polish.isMonthOrDay(b[k]) {
            guard let p = goes[..<k].lastIndex(of: false), p + 2 < k, Polish.isMonthOrDay(b[p]), b[p] != b[k] else { continue }
            for q in (p + 1)..<k { goes[q] = false }
        }
        guard goes.contains(true), goes.contains(false) else { return words }
        // "three more slides, I mean two more slides, at the end": the pause belonged to the correction.
        var words = words
        for k in goes.indices.dropFirst() where goes[k - 1] && !goes[k] {
            let g = goes[..<k].lastIndex(of: false).map { $0 + 1 } ?? 0
            guard g > 0, b[g..<k].contains(where: Self.taking.contains), let c = (k..<min(k + 3, words.count - 1)).first(where: { words[$0].text.last == "," }), Self.goesOn.contains(b[c + 1]) else { continue }
            words[c].text.removeLast()
        }
        return Self.without(words, goes)
    }
    /// "He took [the key.] The keys were on the hook", "Pass me [the pen,] the pencil is broken", "He left. He left his keys.": nothing broke off here.
    private static func isWhole(_ words: [Word], _ b: [String], _ i: Int, _ e: Int) -> Bool {
        guard e < b.count, e - i >= 2, !b[i..<e].contains(where: taking.contains), let m = words[e - 1].text.last, ".,?!".contains(m), !words[e - 1].text.hasSuffix(".."), m == "," || words[e].text.first?.isUppercase == true else { return false }
        let l = b[e - 1], to = min(b.count - 1, 2 * e - i - 1), new = b[to]
        guard !Polish.isFunctionWord(l) || closing.contains(l) || places.contains(l), !fillers.contains(l) || l == "know" else { return false }
        if b[i..<e].elementsEqual(b[e...to]) { return m != "," && !["in", "on", "at", "to", "for", "with", "by"].contains(l) && b[i..<e].count <= 2 && to + 1 < b.count && words[to].text.last?.isLetter == true }
        // The same word with something more to it: "the key" and "the keys".
        if new != l, l.count > 2, new.hasPrefix(l) || l.hasPrefix(new), b[i..<(e - 1)].elementsEqual(b[e..<to]), !Polish.isFunctionWord(l) { return m != "," || doesSomething(b[min(b.count, to + 1)...]) }
        // After a full stop only what was left hanging had broken off.
        return m != "," && !Polish.isFunctionWord(l) && i > 0 && !".?!".contains(words[i - 1].text.last ?? " ") && b[i] == b[e]
    }
    /// Whoever ends on one of these has not said all of it.
    private static let hangingEnds: Set<String> = ["the", "a", "an", "my", "our", "your", "their", "his", "and", "but", "or", "because", "if", "to", "of", "for", "with", "at", "in", "on", "from", "by", "i", "we", "they", "he", "she", "i'm", "we're", "they're", "he's", "she's", "it's", "that's", "is", "are", "was", "were", "that", "which", "who", "what", "not", "so", "like", "just", "really", "very", "have", "has", "had", "will", "would", "can", "could", "should", "up", "out", "off", "over"]
    private static let follows: Set<String> = ["that", "which", "who", "where", "with", "about", "from", "in", "on", "for", "of", "our", "my", "his", "her", "their", "your", "i", "we", "you", "he", "she", "they"]
    private static let pointing: Set<String> = small.union(["this", "that", "these", "those"])
    private static let aside: Set<String> = ["on the other", "for example", "for instance", "in turn", "of course", "in fact", "at least"]
    /// What would leave a broken sentence behind, whatever word stands in it.
    private static func breaks(_ words: [Word], _ b: [String], _ i: Int, _ e: Int, _ begun: Int) -> Bool {
        guard e < b.count else { return false }
        func at(_ k: Int) -> String { k >= 0 && k < b.count ? b[k] : "" }
        let gone = b[i..<e], f = b[i], l = b[e - 1], n = b[e], before = i > begun ? at(i - 1) : "", cues = gone.contains(where: taking.contains), end = words[e - 1].text.last ?? " "
        func pause(_ k: Int) -> Bool { k < 0 || k >= b.count || ",.?!;:…".contains(words[k].text.last ?? " ") }
        // "[Actually the] actual problem", "[Make that] one blue"
        if f == "actually", n == "actual" || at(e + 1) == "actual" { return true }
        // "a real [no, like] card declined", "the week after, next week I'm away"
        if f == "no", ["a", "an"].contains(at(i - 2)), !Polish.isFunctionWord(before) { return true }
        if before == "the", l == "after", e - i == 2, n == "next" { return true }
        // "on Tuesday [and Thursday, on Tuesday] all day", "[on Tuesday and Thursday,] on Tuesday all day"
        if n == "on", let and = gone.firstIndex(of: "and"), Polish.isMonthOrDay(at(and - 1)), Polish.isMonthOrDay(at(and + 1)), gone.contains(at(e + 1)) { return true }
        if f == "and", before == l, Polish.isMonthOrDay(l), gone.dropLast().contains(where: { Polish.isMonthOrDay($0) && $0 != l }) { return true }
        if i == begun, f == "make", e - i == 2, ["that", "this", "it"].contains(l), !Polish.isNumber(n) || n == "one" && !pause(e) { return true }
        // "if he says no, [a real no, like] get out", "turning it off and [on,] reinstalling it"
        if pointing.contains(f), i > begun, pause(i - 1), e - i >= 3, at(i + 2) == before { return true }
        if e - i == 1, before == "and" || before == "or", opposites.contains(where: { $0.contains(f) && $0.contains(at(i - 2)) }) { return true }
        // "He was friendly [about it,] friendly but serious": twice the same word is no better.
        if !cues, e - i >= 2, before == n, !Polish.isFunctionWord(n), !n.isEmpty { return true }
        // "because [they need the order] they really need the order anyway"
        if !cues, f == n, subjects.contains(n), e - i >= 3, at(e + 1) == "really", at(e + 2) == at(i + 1), !Polish.isFunctionWord(l) { return true }
        // "call [the other one] the one in Turkey"
        if !cues, f == "the", n == "the", l == "one", at(e + 1) == "one", e - i == 3 { return true }
        // "put [the order number on it] the order number is in the email"
        if !cues, i > begun, pointing.contains(f), ["it", "them", "there", "him", "her"].contains(l), let k = (2...4).last(where: { i + $0 < e && e + $0 < b.count && b[i..<(i + $0)].elementsEqual(b[e..<(e + $0)]) }), helpers.contains(at(e + k)) { return true }
        // "at one [because she has a call until quarter to.] The Thai place is closed": the end of one sentence and nothing said anew.
        if !cues, end == ".", !words[e - 1].text.hasSuffix(".."), words[e].text.first?.isUppercase == true, e - i >= 3, i > begun, f != n, !gone.contains(n) || pointing.contains(n) { return true }
        return false
    }
    /// A word that comes back to say more about it: "a good book, a book that people enjoy", "gravity and inertia, inertia is …", "I was scared. Scared of losing you".
    private static func addsTo(_ words: [Word], _ b: [String], _ i: Int, _ e: Int, _ begun: Int) -> Bool {
        guard e < b.count else { return false }
        func at(_ k: Int) -> String { k >= 0 && k < b.count ? b[k] : "" }
        func mark(_ k: Int) -> Character? { k >= 0 && k < b.count ? words[k].text.last.flatMap { ",.?!;:…".contains($0) ? $0 : nil } : nil }
        func named(_ k: Int) -> Bool { k >= 0 && k < b.count && words[k].text.first?.isUppercase == true && !Polish.isFunctionWord(b[k]) && !Polish.isPlan(b[k]) }
        let gone = b[i..<e], l = b[e - 1], n = b[e], before = at(i - 1), one = e - i == 1, pause = mark(e - 1) != nil
        if gone.allSatisfy({ fillers.contains($0) }) { return false }
        let end = mark(e - 1), f = b[i], hangs = hangingEnds.contains(l)
        // "The results are in. Everybody is happy.", "Call me if the baby wakes up. If the baby wakes up, …": a sentence that is whole.
        if end == "." || end == "!" || end == "?", !words[e - 1].text.hasSuffix(".."), words[e].text.first?.isUppercase == true, e - i >= 3 || i > begun, !hangs || ["in", "on", "up", "off", "out", "over"].contains(l), i > begun || f != n || e - i >= 4 && at(i + 1) != at(e + 1) { return true }
        // "Sales are up, up by a lot."
        if end == ",", n == l, ["in", "up", "off", "out", "over", "down", "back"].contains(l), ["is", "are", "was", "were"].contains(at(e - 2)), Self.places.contains(at(e + 1)) || ["by", "to", "for"].contains(at(e + 1)) { return true }
        if end == ",", i == begun, f != n, ["in", "up", "off", "out", "over", "back"].contains(l), ["is", "are", "was", "were"].contains(at(e - 2)) { return true }
        // "today I'm grateful for, the rain stopping in time, …", "the people I'm waiting on, the plumber, …"
        if end == ",", e - i >= 2, l != "to", n != "let", places.contains(l) || ["of", "about"].contains(l), !gone.contains(n), !subjects.contains(n), !n.contains("'"), !Polish.isFunctionWord(at(e - 2)) || ["am", "is", "are"].contains(at(e - 2)) { return true }
        if end == ",", i + 1 == e || !gone.dropFirst().contains(f) {
            // "there, or before, or not at all"
            if ["and", "or"].contains(f), n == f, e - i >= 2, !hangs, !b[e...].starts(with: gone) { return true }
            // "I can't, I just can't", "I'd love to, I really would", "and I did, I stayed"
            if i == begun, e - i == 2, l.hasSuffix("n't") || l.hasSuffix("n’t"), n == f, ["just", "really", "simply", "honestly"].contains(at(e + 1)), at(e + 2) == l { return true }
            if l == "to", f.hasSuffix("'d") || f.hasSuffix("’d"), at(e + 1) == "really", at(e + 2) == "would" { return true }
            if ["did", "do", "does", "didn't", "don't", "doesn't"].contains(l), subjects.contains(at(e - 2)), at(e - 3) == "and" || at(e - 3) == "so" || at(e - 3) == "but", n == at(e - 2), at(e + 1) != l { return true }
        }
        // "He's gone, gone for good", "how she sings, she sings from the heart": the end of one part is where the next one begins.
        if end == ",", i > begun, !hangs, !Repair.small.contains(f), l != "except", b[e...].starts(with: gone), e + gone.count < b.count, !Polish.isFunctionWord(l), ["for", "like", "from", "than", "as", "in", "by", "at", "about", "to", "with", "on", "of"].contains(at(e + gone.count)) { return true }
        // "I don't like him like him"
        if !pause, f == "like", n == "like", at(e + 1) == l, ["him", "her", "them", "you"].contains(l) { return true }
        // "the first time, the very first time": nothing said here comes again, and nothing broke off.
        if !pause, pointing.contains(f), e - i == 2, !Polish.isFunctionWord(l), !Polish.isFunctionWord(n), !b[e..<min(b.count, e + 3)].contains(l) { return true }
        // "I was [scared. Scared of] losing you", "in a [realm beyond. A] realm where"
        if let m = (i..<(e - 1)).first(where: { mark($0) != nil && mark($0) != "," }), words[m + 1].text.first?.isUppercase == true, gone.first != n || m > i && e - m == 2 { return true }
        // "a good [book, a] book that", "a good [book,] a book that", "your old [life,] the life you had"
        for k in max(i - 1, begun + 1)..<e where mark(k) != nil && pointing.contains(at(k + 1)) && at(k + 2) == b[k] && k + 2 <= e + 1 && (!Polish.isFunctionWord(b[k]) || ["can", "will", "might"].contains(b[k])) {
            if !Polish.isFunctionWord(at(k - 1)), !Polish.isPlan(at(k - 1)), mark(k - 1) == nil, b[max(begun, k - 5)..<(k - 1)].contains(where: pointing.contains) || at(k + 3) == "then" { return true }
            if wondering.contains(at(k - 1)) { return true }                 // "You know what things, the things you said"
        }
        // "Not this time, this time it was a cat"
        if before == "not", pause, !Polish.isFunctionWord(l), b[e...].starts(with: gone), e + gone.count < b.count, !".?!".contains(mark(e + gone.count - 1) ?? " "), doesSomething(b[(e + gone.count)...]) || subjects.contains(at(e + gone.count)) || at(e + gone.count).contains("'") { return true }
        // "but I'll tell you what, why don't we", "I wish I could, Leah, but …"
        if pause, e - i > 3, gone.suffix(3).elementsEqual(["tell", "you", "what"]) { return true }
        if pause, helpers.contains(l), named(e), mark(e) == ",", joins.contains(at(e + 1)) { return true }
        // "overthrown by [my brothers and I,] we held a vote"
        if pause, e - i > 2, l == "i", at(e - 2) == "and", places.contains(before) { return true }
        // "I'm sorry to hear that [you are,] are you okay?"
        if pause, e - i >= 2, l == n, helpers.contains(l), subjects.contains(at(e - 2)), at(e + 1) == at(e - 2), !helpers.contains(at(e - 3)) { return true }
        // "Everyone, [this is Sarah,] Sarah, this is everyone."
        if pause, e - i > 1, l == n, mark(e) == ",", at(e + 1) == gone.first { return true }
        // "pushing and pushing [and pushing] until"
        if e - i == 2, gone.first == "and" && l == before && !Polish.isFunctionWord(l) || l == "and" && gone.first == n && before == "and" && at(i - 2) == n && !Polish.isFunctionWord(n) { return true }
        // "but like you are [Linus from] Linus Tech Tips"
        if e - i == 2, i > begun, !pause, named(i), places.contains(l) || l == "of", n == gone.first, at(e + 1) != l { return true }
        // "I [think a lot of] it has to do with": nothing broke off.
        if !pause, e - i > 1, l == "of", ["it", "them", "us", "this", "that", "these", "those"].contains(n), !gone.contains(n) { return true }
        // "[Actually the] actual problem", "[Make that one] one …": what is told to do does not go without a word.
        if i == begun, !pause, !one, !Polish.isFunctionWord(gone.first!), Kinds.isDoing(gone.first!), !gone.dropFirst().contains(gone.first!), !b[e...].prefix(6).contains(gone.first!) { return true }
        // "sell the [house, the] house our grandfather built", "write a test [for it, a test] that fails", "I got your [message,] the message about the keys"
        for k in max(i, begun + 1)..<e where mark(k) == "," && pointing.contains(at(k + 1)) && k + 2 <= e + 1 {
            let x = at(k + 2)
            if !Polish.isFunctionWord(x), follows.contains(at(k + 3)), b[max(begun, k - 6)...k].indices.contains(where: { $0 > begun + 1 && b[$0] == x && !named($0) && pointing.contains(b[$0 - 1]) && (places.contains(b[$0 - 2]) || !Polish.isFunctionWord(b[$0 - 2]) && !leading.contains(b[$0 - 2])) }) { return true }
        }
        // "the other [one the] one in Turkey", "they [need the order they] really need the order"
        if !pause, l == "the", n == "one", at(e - 2) == "one" { return true }
        if !one, n == "really", l == before, subjects.contains(l), at(e + 1) == gone.first { return true }
        // "Copy the [images into] a folder", "cancel [the meeting with] the bank", "the [pictures into a folder called] pictures"
        if !pause, !one, places.contains(l) || l == "called" || l == "named", !gone.contains(n) || l == "called", gone.contains(where: { !Polish.isFunctionWord($0) && Kinds.isThing($0) }), !gone.dropLast().contains(where: { places.contains($0) && $0 == n }), n != before { return true }
        // "don't [park there] park behind the building"
        if e - i == 2, !pause, ["don't", "never"].contains(before), n == gone.first, ["there", "that", "this", "it", "here"].contains(l) { return true }
        guard one else { return false }
        if l == "to", n == "in", at(e + 1) == "order" { return true }
        // "The point is that [that] TV had sentimental value."
        if l == "that", n == "that", !pause, !Polish.isFunctionWord(at(e + 1)), !at(e + 1).contains(where: { "'’".contains($0) }), e + 1 < b.count, words[e + 1].text.filter(\.isUppercase).count > 1 || !named(e + 1) && Kinds.isThing(at(e + 1)) { return true }
        // "the Theory of [Value] looks at the value of goods"
        if !pause, i > begun, !Polish.isFunctionWord(l), !l.contains(where: { "'’-".contains($0) }), !words[i].text.hasSuffix("-"), l.count > 3, !b[e..<min(b.count, e + 3)].contains(where: { $0.hasPrefix(l) || l.hasPrefix($0) && $0.count > 2 }) { return true }
        guard pause, l == n, i > begun + 1 else { return false }
        // "It's not too far from here, here, let me write it down"
        if ["here", "there"].contains(l), mark(e) == "," { return true }
        // "And with who, who was it?"
        if wondering.contains(l), places.contains(before), helpers.contains(at(e + 1)) { return true }
        // "It's just everything, everything is going wrong"
        let does = doesSomething(b[(e + 1)...], many: l.hasSuffix("s")) || at(e + 1) == "shall"
        if ["everything", "nothing", "everyone", "something", "anything"].contains(l), does { return true }
        guard !Polish.isFunctionWord(l) else { return false }
        // "She asked good questions, questions about how we work"
        if l.hasSuffix("s"), !l.hasSuffix("ss"), !Polish.isFunctionWord(before), before != "", mark(i - 1) == nil, ["about", "that", "which", "who", "where"].contains(at(e + 1)) { return true }
        if at(e + 1) == "than", ["what", "who"].contains(at(e + 2)) { return true }
        if mark(e) == ",", aside.contains(b[(e + 1)..<min(b.count, e + 4)].joined(separator: " ")) || aside.contains(b[(e + 1)..<min(b.count, e + 3)].joined(separator: " ")) { return true }
        // "gravity and inertia, inertia is …", "This is my daughter, Sarah, Sarah and I are very close"
        if before == "and" || before == "or", !Polish.isFunctionWord(at(i - 2)), does { return true }
        if named(i), mark(i - 1) == ",", at(e + 1) == "and", subjects.contains(at(e + 2)) || named(e + 2) { return true }
        if before == "called" || before == "named", does { return true }
        // "You were cheating, cheating is wrong", "some cells are eukaryotic, eukaryotic cells contain a nucleus"
        if ["is", "are", "was", "were"].contains(before), i > begun + 1, l.hasSuffix("ing") && at(e + 1) == "is" || l.hasSuffix("ic") && e + 2 < b.count && doesSomething(b[(e + 2)...]) { return true }
        return false
    }
    /// Whether only the "I mean" or "no" would go while the sentence it takes back stays and the next one starts the same.
    private static func echoes(_ words: [Word], _ b: [String], _ i: Int, _ e: Int, _ begin: Int) -> Bool {
        guard i > 0, e < b.count, i == begin, b[i..<e].allSatisfy({ fillers.contains($0) || taking.contains($0) || $0 == "oh" || $0 == "hold" || $0 == "on" }), b[i..<e].contains(where: { taking.contains($0) }) else { return false }
        let p = (0..<(i - 1)).last { ".?!".contains(words[$0].text.last ?? " ") }.map { $0 + 1 } ?? 0
        return b[p..<i].contains(b[e]) && (!Polish.isFunctionWord(b[e]) || e + 1 < b.count && zip(b[p..<i], b[(p + 1)..<(i + 1)]).contains { $0 == b[e] && $1 == b[e + 1] })
    }
    private static let whens: Set<String> = ["online", "today", "tomorrow", "tonight", "now", "later", "here", "there", "home", "early", "first", "outside", "inside", "upstairs", "downstairs", "again"]
    /// After these a "that" leads on: "I think that that we should …"
    static let telling: Set<String> = ["think", "thought", "said", "says", "say", "know", "knew", "believe", "hope", "so", "sure", "is", "told", "mean", "feel"]
    static let places: Set<String> = ["to", "in", "on", "at", "for", "from", "with", "by", "into", "under", "over", "near"]
    /// "Send the email to John, no, send it to Peter" → "Send the email to Peter": without this, nobody would know what "it" is.
    static func carried(_ words: [Word]) -> [Word] {
        let b = words.map { Polish.bare($0.text) }
        // "We can do Friday, sorry, not Friday, Saturday" → "We can do Saturday"
        for k in b.indices.dropFirst(2) where b[k] == "not" {
            var cue = k; while cue > 0, ["no", "wait", "sorry", "actually", "oh", "mean", "i", "hang", "hold"].contains(b[cue - 1]) || b[cue - 1] == "on" && cue > 1 && ["hang", "hold"].contains(b[cue - 2]) { cue -= 1 }
            guard cue < k, b[cue..<k].contains(where: { taking.contains($0) || ["hang", "hold"].contains($0) }), let n = (1...3).last(where: { cue - $0 > 0 && k + $0 < b.count - 1 && b[(cue - $0)..<cue].elementsEqual(b[(k + 1)...(k + $0)]) }),
                  words[k + n].text.last == ",", !".?!".contains(words[cue - 1].text.last ?? " ") else { continue }
            // "Start with the easy ones, no, not the easy ones, the easy ones are done"
            if k + 2 * n < b.count, b[(k + n + 1)...(k + 2 * n)].elementsEqual(b[(k + 1)...(k + n)]) {
                guard cue - n > 1, words[cue - n - 1].text.last == "," else { continue }
                return Array(words[..<(cue - n)] + words[k...])
            }
            var next = k + n + 1
            // "mosquito spray, sorry not spray, the coils": the mosquito coils
            if ["the", "a", "an", "some"].contains(b[next]), next + 1 < b.count, cue - n > 0, Repair.mark(words[cue - n - 1]) == nil, !Polish.isFunctionWord(b[cue - n - 1]), !Kinds.isDoing(b[cue - n - 1]) { next += 1 }
            return Array(words[..<(cue - n)] + words[next...])
        }
        if let w = saidAnew(words, b) ?? putRight(words, b) { return carried(w) }
        guard words.count >= 8 else { return words }
        for e in 4..<(words.count - 3) where ["it", "them"].contains(b[e + 1]) && places.contains(b[e + 2]) {
            var cue = e; while cue > 0, ["no", "wait", "sorry", "actually", "oh", "scratch"].contains(b[cue - 1]) || b[cue - 1] == "that" && cue > 1 && b[cue - 2] == "scratch" { cue -= 1 }
            guard cue < e, cue >= 4, let i = (max(0, cue - 14)..<(cue - 3)).last(where: { b[$0] == b[e] }),
                  let q = ((i + 2)..<(cue - 1)).last(where: { places.contains(b[$0]) }) ?? (whens.contains(b[cue - 1]) || Polish.isPlan(b[cue - 1]) ? cue - 1 : nil), !words[i..<(cue - 1)].contains(where: { ".?!".contains($0.text.last ?? " ") }) else { continue }
            var out = Array(words[..<q] + words[(e + 2)...])
            // "Can you send it to John? No, wait, send it to Jane." is still a question.
            if words[cue - 1].text.last == "?", let s = out[q...].firstIndex(where: { ".?!".contains($0.text.last ?? " ") }), out[s].text.last == "." { out[s].text = out[s].text.dropLast() + "?" }
            return out
        }
        return words
    }
    /// "Call Mom. I mean, call Dad.", "I'll take the train. No, I'll take the bus.": the second sentence says the first one anew with
    /// something else in one place, so it takes its place. When anything speaks for two thoughts, both stay, and so does the word between them.
    private static func putRight(_ words: [Word], _ b: [String]) -> [Word]? {
        func ends(_ k: Int) -> Bool { ".?!…".contains(words[k].text.last ?? " ") }
        for n in b.indices.dropFirst(2) where ends(n - 1) {
            guard let (e, cue) = takesBack(b, n), e < b.count - 1, cue.count > 1 && cue != ["i", "mean"] || ",.…-–—".contains(words[e - 1].text.last ?? " ") || cue == ["i", "mean"] else { continue }
            let p = (0..<(n - 1)).last(where: ends).map { $0 + 1 } ?? 0, stop = (e..<b.count).first(where: ends).map { $0 + 1 } ?? b.count
            let onlyMean = cue.allSatisfy { ["i", "mean", "meant"].contains($0) }, firm = cue.contains { ["no", "wait", "scratch", "hold", "hang"].contains($0) }
            let asked = words[n - 1].text.last == "?"
            if asked, words[stop - 1].text.last != "?" || cue == ["no"] { continue }
            for q in p..<(n - 1) where b[q] == b[e] && !Polish.isNumber(b[q]) {
                let same = zip(b[q..<n], b[e..<stop]).prefix { $0 == $1 }.count, old = b[(q + same)..<n], new = b[(e + same)..<stop]
                let does = !Polish.isFunctionWord(b[q]) && !b[q].contains { "'’".contains($0) } && !small.contains(b[q])
                guard same >= 2 || does && (q == p || words[q - 1].text.last == ","), q == p || same >= 2 || words[q - 1].text.last == ",",
                      (1...5).contains(old.count), (1...6).contains(new.count), abs(old.count - new.count) <= (onlyMean ? 1 : 2), let x = old.first, let y = new.first else { continue }
                // "I can't come. Sorry, I can't find my keys.", "It was bad. I mean, it was terrible."
                if !firm, !onlyMean, cue.contains("sorry"), ["i", "we", "i'm", "we're", "i’m", "we’re"].contains(b[q]), same < 3 { continue }
                if !firm, same < 4, ["is", "was", "are", "were", "so", "very", "really", "it's", "it’s", "i'm", "i’m"].contains(b[q + same - 1]) { continue }
                if (old + new).contains(where: { isNot($0) }) || new.contains(where: { ["also", "too", "another", "even", "more", "again", "both", "everyone", "everything", "all", "because", "but", "if", "just", "only"].contains($0) && !old.contains($0) }) { continue }
                // "I can't keep doing this. I mean, I can't keep living like this."
                if onlyMean, b[q..<n].contains(where: isNot) { continue }
                // "Ask Tom. No, ask him later.": nobody would know who "him" is.
                if new.contains(where: { ["it", "him", "her", "them", "he", "she", "they", "there"].contains($0) && !b[q..<n].contains($0) }) { continue }
                if onlyMean, !opposites.contains(where: { $0.contains(x) && $0.contains(y) }), old.allSatisfy({ subjects.contains($0) || closing.contains($0) }) != new.allSatisfy({ subjects.contains($0) || closing.contains($0) }) { continue }
                if Polish.isFunctionWord(x) != Polish.isFunctionWord(y), same < 3, !small.contains(x), !small.contains(y) { continue }
                var w = words[e]; if q == p { w.text = Polish.capitalised(w.text) } else if EnglishWords.containsExactLowercase(b[e]), b[e] != "i" { w.text = w.text.prefix(1).lowercased() + w.text.dropFirst() }
                return Array(words[..<q] + [w] + words[(e + 1)...])
            }
        }
        return nil
    }
    /// The words between two sentences that take the first one back: "No, wait,", "I mean,", "Actually, sorry,".
    private static func takesBack(_ b: [String], _ n: Int) -> (end: Int, cue: [String])? {
        var e = n, strong = false
        while e < b.count {
            let next = e + 1 < b.count ? b[e + 1] : ""
            if b[e] == "i", ["mean", "meant"].contains(next) { e += 2; strong = true }
            else if ["hold", "hang"].contains(b[e]), next == "on" { e += 2; strong = true }
            else if ["no", "wait", "sorry", "actually", "oops", "nope"].contains(b[e]) { e += 1; strong = true }
            else if ["oh", "or", "well", "um", "uh", "ah"].contains(b[e]) { e += 1 } else { break }
        }
        return strong && e - n <= 6 ? (e, Array(b[n..<e])) : nil
    }
    static let opposites: [[String]] = [["on", "off"], ["left", "right"], ["up", "down"], ["in", "out"], ["with", "without"], ["open", "closed"], ["am", "pm"], ["top", "bottom"], ["front", "back"], ["bigger", "smaller"], ["more", "less"], ["yes", "no"], ["higher", "lower"], ["north", "south"], ["east", "west"], ["inside", "outside"], ["indoors", "outdoors"], ["upstairs", "downstairs"], ["upstream", "downstream"], ["northbound", "southbound"]]
    /// Sentences that start over with the same words, and one word taken back for its opposite.
    private static func saidAnew(_ words: [Word], _ b: [String]) -> [Word]? {
        func ends(_ k: Int) -> Bool { ".?!".contains(words[k].text.last ?? " ") }
        func from(_ p: Int, _ n: Int) -> [Word] {
            var w = words[n]; if p == 0 || ends(p - 1) { w.text = Polish.capitalised(w.text) }
            return Array(words[..<p] + [w] + words[(n + 1)...])
        }
        // "a sign in the new in the window": the thing itself was never said.
        if b.count > 5, let k = (0..<(b.count - 5)).first(where: { places.contains(b[$0]) && b[$0 + 1] == "the" && ["global", "local", "new", "whole", "entire", "current", "previous", "upcoming", "actual", "important", "different"].contains(b[$0 + 2]) && b[$0 + 3] == b[$0] && b[$0 + 4] == "the" && !ends($0 + 2) }) { return from(k, k + 3) }
        lazy var meant = Held.marks(words)
        for c in b.indices.dropLast(1) where words[c].text.last == "," && c > 0 {
            // "If we leave now, if we leave right now": all of it comes again with a word or two more. "It was good, really good" is said with weight.
            let n = c + 1, start = (0..<c).last(where: ends).map { $0 + 1 } ?? 0
            for p in (max(start, c - 11)...c) where c - p >= 2 && n + c - p < b.count && b[p] == b[n] && b[p + 1] == b[n + 1] {
                var q = p, k = n, more: [String] = []
                while q <= c, k < b.count, more.count < 3 { if b[k] == b[q] { q += 1 } else { more.append(b[k]) }; if q <= c, ends(k) { break }; k += 1 }
                // "I was hoping that, I was hoping we could …": it broke off after the same words.
                if c - p >= 3, ["the", "a", "an", "my", "your", "our", "his", "of", "for", "with", "and", "if"].contains(b[c]) || b[c] == "that" && Polish.isFunctionWord(b[min(n + c - p, b.count - 1)]), b[p..<c] == b[n..<min(b.count, n + c - p)], b[n + c - p] != "this" { return from(p, n) }
                if q > c, !Polish.isFunctionWord(b[c]) || closing.contains(b[c]), !meant[n], (1...2).contains(more.count), !more.contains(where: { isNot($0) || weighty.contains($0) || joins.contains($0) || taking.contains($0) || Polish.isNumber($0) }) { return from(p, n) }
            }
            // The words that take it back: "…, no, wait, …"
            var e = n; while e < b.count - 1, ["no", "wait", "sorry", "actually", "oh", "or", "i", "mean"].contains(b[e]), b[e] != "i" || b[e + 1] == "mean" { e += 1 }
            let cue = b[n..<e]; guard !cue.isEmpty, words[e - 1].text.last == "," || ["actually", "no", "wait"].contains(b[e - 1]) && b[e] != b[c], cue.contains(where: { $0 != "oh" && $0 != "or" }) else { continue }
            // "Turn it off, wait, turn it on": things to do, one after the other.
            if (n..<e).contains(where: { b[$0] != "i" && meant[$0] }), !(meant[n] == false && cue.count > 1) { continue }
            // "Turn the lights on, sorry, off."
            if words[e - 1].text.last == ",", opposites.contains(where: { $0.contains(b[c]) && $0.contains(b[e]) && b[c] != b[e] }), !["yes", "no"].contains(b[c]) || c > start { return from(c, e) }
            // "The button is blue, no, the button is round": the same start, then something else in the same place.
            for p in (max(start, c - 11)...c) where b[p] == b[e] && (p == start || words[p - 1].text.last == ",") {
                let same = zip(b[p...c], b[e...]).prefix { $0 == $1 }.count, stop = (e..<b.count).first { ends($0) || words[$0].text.last == "," } ?? b.count - 1
                guard same >= 2, p + same <= c, e + same < b.count, isNot(b[p + same]) == isNot(b[e + same]), !b[p...c].contains(where: isNot), !b[e...stop].contains(where: isNot) else { continue }
                if same >= 3 || !cue.contains("sorry") && c - p == stop - e && Polish.isFunctionWord(b[p + same]) == Polish.isFunctionWord(b[e + same]) { return from(p, e) }
            }
        }
        return nil
    }
    static let weighty: Set<String> = ["really", "very", "so", "truly", "exactly", "just", "only", "definitely", "absolutely", "too", "always", "still"]
    /// Whether the word takes back what was said. "Make it bold", "I can't wait", "I have no time" and "I'm sorry" don't.
    private static func isCue(_ b: [String], _ i: Int, _ to: Int) -> Bool {
        let before = i > 0 ? b[i - 1] : "", after = i + 1 < b.count ? b[i + 1] : ""
        switch b[i] {
        case "make": return i + 2 == to && ["it", "that"].contains(after)
        case "mean", "meant": return before == "i"
        case "scratch": return after == "that"
        case "rather": return before == "or" || before == "no"
        case "no": return !["not", "there's", "is", "are", "was", "have", "has", "had", "got", "with", "say", "said", "says", "in", "of", "by"].contains(before) && !["thanks", "thank", "problem", "problems", "worries", "need", "rush", "idea", "way", "matter", "doubt", "one", "more", "longer", "pressure", "hurry"].contains(after)
        case "sorry": return !["i'm", "am", "so", "was", "be", "feel", "say", "really", "very", "i’m", "we're"].contains(before)
        case "wait": return !["can't", "to", "please", "can’t", "you", "we", "just", "don't", "the"].contains(before) && !["for", "until", "till", "to"].contains(after)
        case "actually": return i + 1 == to || taking.contains(after) || i > 0 && taking.contains(before)
        default: return taking.contains(b[i])
        }
    }
    private func allowed(_ b: [String], _ from: Int, _ to: Int, pause: Bool, paused: Bool, capital: Bool, ended: Bool, start: Bool, listed: Bool, named: Bool, echo: Bool) -> Bool {
        let gone = b[from..<to], next = b[to..<min(b.count, to + 10)]
        let cues = gone.indices.filter { Self.isCue(b, $0, to) }, taken = !cues.isEmpty
        if listed, gone.allSatisfy(Self.links.contains) { return false }
        // "Make that bug go away", "sorted by created at, in that order"
        if from == 0, gone.elementsEqual(["make", "that"]) { return false }
        if gone.last == "at", next.first != "at", from + gone.count > 1, ["created", "updated", "deleted", "published", "modified", "started", "finished", "expires", "sent", "paid"].contains(b[to - 2]) { return false }
        // "Call Mom. I mean, call Dad.": without the "I mean" both would have to be called.
        if echo { return false }
        if gone.count == 1, gone.first == next.first {
            if Repeats.isSpelled(b, from, pause: pause) { return false }
            // "Walla Walla", "Bora Bora"
            if named, !pause, !Polish.isPlan(gone.first!), !Polish.isFunctionWord(gone.first!) { return false }
        }
        // "That is, is it really done?"
        if gone.last == "is", pause, next.first == "is", let w = next.dropFirst().first, Self.subjects.contains(w) || Self.small.contains(w), !next.starts(with: gone) { return false }
        // "Remove the word actually from the title"
        if let k = gone.indices.dropLast().first(where: { b[$0] == "word" }), Self.fillers.contains(b[k + 1]) || Self.taking.contains(b[k + 1]) { return false }
        if from > 0, ["word", "words", "called", "say", "says"].contains(b[from - 1]), gone.allSatisfy({ Self.fillers.contains($0) || Self.taking.contains($0) }) { return false }
        // "We were like brothers", "They fight like cats and dogs", "I'm glad I mean so much to you"
        // "If they like, they can join us", "people who like, really like, spicy food", "What was it like, living there?"
        if gone.elementsEqual(["like"]), !paused, from > 0, ["i", "you", "we", "they", "who", "can", "could", "might", "may", "will", "would", "to", "don't", "really", "don’t"].contains(b[from - 1]) && (b[from - 1] == "who" || pause && to + 3 == b.count && ["and", "or"].contains(b[to + 1])) || b[from - 1] == "it" && b[..<from].suffix(6).contains(where: { ["what", "what's"].contains($0) }) { return false }
        if gone.elementsEqual(["like"]), !pause, !paused, from > 0, let n = next.first, !Polish.isFunctionWord(n), !Polish.isNumber(n), !Self.weighty.contains(n), !["pretty", "totally", "super", "kind", "sort", "actually", "literally", "completely"].contains(n), !Self.small.contains(b[from - 1]), !Self.weighty.contains(b[from - 1]), !["me", "already", "to", "can", "will", "would", "should", "could", "i'll", "we'll", "you'll", "they'll", "i’ll", "we’ll", "you’ll", "they’ll", "don't", "don’t"].contains(b[from - 1]), n.hasSuffix("s") || !Polish.isFunctionWord(b[from - 1]) { return false }
        // "I can't make it, I'm so sorry"
        if gone.count > 2, pause, gone.contains(where: { $0.hasSuffix("n't") || $0.hasSuffix("n’t") || $0 == "not" }), next.prefix(4).contains("sorry") { return false }
        if !taken, from >= 0, let l = gone.last, let n = next.first {
            // "For the cake I need flour", "allergic to walnuts": nothing after it takes its place.
            if gone.count == 1, ["i", "we", "you", "he", "she", "they"].contains(l), !pause, from > 0, !next.prefix(5).contains(where: { Self.subjects.contains($0) || $0.hasPrefix("i'") || $0.hasPrefix("i’") || $0.contains("'") && Self.subjects.contains(String($0.prefix { $0 != "'" })) }) { return false }
            if gone.count == 1, ["to", "for", "from", "with", "about", "of", "at", "in", "on"].contains(l), !pause, from > 0, !Polish.isFunctionWord(n), !next.prefix(4).contains(l) { return false }
            // "Neither can I, I love you", "Yes, you are, are you nervous?"
            if gone.count > 2, Self.subjects.contains(l), Self.helpers.contains(gone[to - 2]), ["neither", "nor", "so", "what", "who", "why", "how", "where"].contains(gone[to - 3]) { return false }
            // "And then what, what are you going to do?", "I know so, so what do you say?"
            if gone.count > 1, l == n, Self.wondering.contains(l) && ["now", "then", "like", "from", "for", "else", "about", "or"].contains(gone[to - 2]) || l == "so" && ["know", "think", "guess", "hope", "say", "said"].contains(gone[to - 2]) { return false }
            if (2...3).contains(gone.count), from > 0, Repeats.whole.contains(b[from - 1]), Self.subjects.contains(gone.first!), next.starts(with: gone), pause { return false }
            // "Neither did they, they were asleep", "She can't swim, can she, she grew up …"
            if pause, l == n, from > 0, Self.subjects.contains(l), (gone.count == 1 ? Self.helpers.contains(b[from - 1]) && from > 1 && !Self.wondering.contains(b[from - 2]) && !Self.joins.contains(b[from - 2]) : gone.count == 2 && Self.helpers.contains(gone.first!) && !Self.wondering.contains(b[from - 1]) && !Self.joins.contains(b[from - 1])) { return false }
            // "I [paid the driver,] the driver paid for the fuel": only the end is said again.
            if gone.count > 2, gone.first != n, !Polish.isFunctionWord(gone.first!), next.starts(with: gone.dropFirst()), next.dropFirst(gone.count - 1).first == gone.first { return false }
            // "Don't delete the drafts. Delete the duplicates."
            if ended, capital, from > 0, Self.isNot(b[from - 1]) { return false }
            // "We've been through those. Can you find half an hour?": a sentence that came to its end.
            if ended, capital, gone.count > 1, gone.first != n, !Self.small.contains(l), !Self.places.contains(l), !Self.joins.contains(l) { return false }
            // "I know that you know that I know"
            if !pause, gone.count > 2, ["i", "you", "he", "she", "we", "they"].contains(l), gone.dropFirst().contains(n), gone.first != l, gone.first.map(Self.subjects.contains)! { return false }
            // "If we move, we move in August", "Whatever you decide, decide soon"
            if pause, gone.count > 1, from > 0, !Polish.isFunctionWord(l), next.starts(with: gone), ["if", "when", "once", "whatever", "whoever"].contains(b[from - 1]) { return false }
            if gone.count == 1, l == n, pause, from > 1, Self.subjects.contains(b[from - 1]), ["whatever", "whoever", "wherever", "whenever", "if", "when"].contains(b[from - 2]) { return false }
            // "the report in English, the summary in English and Spanish", "like I'm ten, like I'm twelve"
            if gone.count > 1, !gone.allSatisfy(Self.fillers.contains), !Polish.isFunctionWord(l), !next.prefix(2).contains(where: gone.contains) { return false }
            if gone.count > 1, !gone.contains(n), next.dropFirst().starts(with: gone) || next.dropFirst(2).starts(with: gone) { return false }
            // "on Friday at. Two."
            if gone.count == 1, Self.places.contains(l), Polish.isPlan(n) { return false }
            // "read more, the more you read"
            if ["more", "less"].contains(l), n == "the" { return false }
            // "a better way, a way that …": the first "a" is no slip.
            if gone.count == 1, Self.small.contains(l), !pause, !Polish.isFunctionWord(n) { return false }
            // "It sounds like you like him", "We might. What are you looking for?", "I need this. I need to go."
            if gone.contains("you") && !gone.contains("know") || gone.contains("i") && !gone.contains("mean"), gone.allSatisfy(Self.fillers.contains), gone.count > 1, gone.first != n { return false }
            if ended, capital, gone.count > 1, Self.helpers.contains(l), Self.subjects.contains(gone[to - 2]), !next.starts(with: gone.suffix(2)) { return false }
            if ended, capital, gone.count > 2, Self.subjects.contains(gone.first!), ["it", "this", "that", "me", "you", "him", "them", "us"].contains(l), !next.prefix(gone.count + 1).contains(l) { return false }
            if gone.count == 2, Self.subjects.contains(gone.first!), l == n, Self.helpers.contains(l), from > 0, ["yes", "yeah", "no", "sure", "course"].contains(b[from - 1]) { return false }
            // "Everything from skincare to haircare to cleaning", "the greatest good for the greatest number"
            if l == "to", from > 0, b[from - 1] == "from", !gone.contains(n) { return false }
            if gone.count > 2, Self.places.contains(l) || l == "of", gone.contains(where: { $0.count > 4 && $0.hasSuffix("est") && next.prefix(3).contains($0) }) { return false }
        }
        // "our one on one to next week", "face to face", "back to back"
        // "He said no, no, no, and walked out", "less blue, not no blue"
        if Self.saying.contains(gone.first!), gone.count > 1, gone.dropFirst().allSatisfy({ $0 == "no" || $0 == "yes" }) { return false }
        if gone.contains("not"), next.first == "no" || gone.last == "no" { return false }
        // "I want to, I really do, but …"
        if !taken, pause, gone.count > 2, gone.last == "to", next.first == gone.first, next.prefix(3).contains("do") || next.prefix(3).contains("did") { return false }
        // "Could you, could your sister pick it up?"
        if gone.last == "you", gone.count > 1, next.dropFirst(gone.count - 1).first == "your", next.starts(with: gone.dropLast()) { return false }
        // "The person I called called me back", "She gave her her keys"
        if gone.count == 1, !pause, gone.first == next.first, Repeats.twice(b, from) { return false }
        if gone.count == 2, Repeats.isPair(gone.first!, gone.last!), next.first == gone.first { return false }
        // "After the call, call your mom back", "March third, third floor"
        if gone.count == 1, pause, gone.first == next.first, let g = gone.first, !Polish.isFunctionWord(g) || Polish.isNumber(g) {
            if Polish.isPlan(g) || g.hasSuffix("rd") || g.hasSuffix("th") || g.hasSuffix("st") && g.count > 4 { return false }
            if from > 0, Self.small.contains(b[from - 1]), let w = next.dropFirst().first, Self.small.contains(w) || ["me", "you", "him", "us", "them", "it"].contains(w) { return false }
        }
        // "Leave the user name as user name", "one coffee, one more coffee"
        if !taken, !pause, gone.count > 1, gone.last == "as", gone.first != "as" { return false }
        if !taken, gone.count > 1, let k = (0..<gone.count).first(where: { $0 < next.count && gone[from + $0] != next[to + $0] }), ["more", "another", "other", "less", "last"].contains(next[to + k]), next.dropFirst(k + 1).starts(with: gone.dropFirst(k)) { return false }
        // "Do you know that you know more about this than anyone?"
        if !taken, !pause, gone.count > 2, gone.first == next.first, ["that", "what", "how", "if", "why"].contains(gone.last!), Self.subjects.contains(gone.first!), next.dropFirst().first == gone.dropFirst().first, !next.starts(with: gone) { return false }
        // "Add a button to the settings page, actually make that a toggle": the page still counts.
        if let f = cues.first, f > from, gone.indices.dropLast().contains(where: { b[$0] == "make" && ["it", "that"].contains(b[$0 + 1]) }), case let first = b[from..<f] {
            if let n = next.first, Polish.isNumber(n) ? first.count > 2 || !first.contains(where: Polish.isNumber) : Self.small.contains(n) && first.dropFirst().contains(where: Self.places.contains) { return false }
        }
        if gone.last == "i", next.first == "mean" || next.first == "meant" { return false }
        // "Whoever did this did a good job"
        if !taken, !pause, from > 0, gone.count < 4, gone.first == next.first, Self.closing.contains(gone.last!), ["who", "whoever", "what", "whatever"].contains(b[from - 1]) { return false }
        if gone.elementsEqual(["i", "mean"]), !pause, from > 0, b[from - 1] == "and" { return false }
        // "My brother is my brother"
        if !taken, !pause, gone.count > 1, ["is", "are", "was", "were"].contains(gone.last!), next.starts(with: gone.dropLast()), next.dropFirst(gone.count - 1).first != gone.last { return false }
        // "We [could use Postgres or, or actually] MySQL"
        if taken, from > 0, Self.subjects.contains(b[from - 1]), Self.helpers.contains(gone.first!), let n = next.first, n != gone.first, !Self.helpers.contains(n), !Self.isNot(n), !Self.pasts.contains(n), !Self.saying.contains(n), !n.hasSuffix("ed"), !n.hasSuffix("s") { return false }
        if gone.elementsEqual(["i", "mean"]), !pause, let n = next.first, ["so", "a", "it", "every", "nothing", "everything", "that", "the", "something"].contains(n) { return false }
        if gone.allSatisfy(Self.replies.contains) { return false }
        // "We can start on Monday, wait, no, Monday is a holiday": that is a reason, not another day.
        if let c = cues.first, c > from, let n = next.first, b[c - 1] == n, gone.first != n, !Polish.isFunctionWord(n) { return false }
        // "Don't [send it to Mark,] send it to Julia" would say the opposite.
        if !taken, from > 0, Self.isNot(b[from - 1]), gone.contains(where: { !Polish.isFunctionWord($0) && !next.contains($0) }) { return false }
        if taken, let n = next.first {
            // "yes, no, wait, maybe": with only the cue gone, both would stand there side by side.
            if from > 0, gone.allSatisfy({ Self.taking.contains($0) || ["oh", "or", "but", "well"].contains($0) }), gone.contains(where: { ["no", "wait", "sorry", "well"].contains($0) }), b[from - 1] != n { return false }
            // "I have to go, sorry, I have a meeting": that is the reason for it.
            if Self.isReason(gone, next) { return false }
            // "I can pick you up [at the airport, or wait,] my sister can pick you up": a place only gives way to a place.
            if from > 0, let f = gone.first, Self.places.contains(f), !Self.places.contains(n) { return false }
            // "after lunch, actually never mind", "the red one, I mean not the red one": that takes something back, it does not take its place.
            if gone.first != n, n != "no" && Self.isNot(n) || n == "forget" { return false }
            let cue = max(cues.last!, gone.lastIndex(where: Self.taking.contains)!), first = gone[..<cues.first!]
            // "Call Anna, no, call her later": nobody would know who "her" is.
            if let w = next.dropFirst().first, ["it", "them", "him", "her"].contains(w), from == 0 || gone.contains(n) || !b[max(0, from - 8)..<from].contains(n), !gone.dropFirst().prefix(1).contains(w), first.contains(where: { !Polish.isFunctionWord($0) && !next.contains($0) }) { return false }
            // "Write to [the client, wait, no,] call the client"
            if from > 0, Self.small.contains(gone.first!), !Polish.isFunctionWord(n), let w = next.dropFirst().first, Self.small.contains(w) { return false }
            // "Email John, no, just text him"
            if !gone.contains("scratch"), !Self.joins.contains(n), let w = next.dropFirst().prefix(2).first(where: { ["him", "her", "it", "them"].contains($0) }), from == 0 || start, !gone.contains(w), first.count > 2, first.contains(where: { !Polish.isFunctionWord($0) && !next.contains($0) && !Polish.isPlan($0) }) { return false }
            // "Sorry, [no, I can't make it,] maybe next week": what comes after the "no" is the answer, nothing was taken back.
            if first.allSatisfy(Self.fillers.contains), gone.contains(where: { !Self.taking.contains($0) && !Polish.isFunctionWord($0) && !Self.fillers.contains($0) && !next.contains($0) || Self.isNot($0) && $0 != "no" }) { return false }
            // "Anna and Ben, no, just Ben": without "just" it would say the opposite. What follows the "no" may only go when it was there before.
            let after = Array(gone[(cue + 1)...]).filter { !Self.fillers.contains($0) && !["it", "that", "to"].contains($0) }
            if !after.isEmpty, from < after.count || Array(b[(from - after.count)..<from]) != after { return false }
            if ["just", "only"].contains(n), first.contains(where: { !Polish.isFunctionWord($0) && next.prefix(4).contains($0) }) { return false }
            // "leave at nine, or no, stay until ten": a time only gives way to a time.
            if let f = first.first, f != "or" || first.count > 1, first.allSatisfy({ Polish.isPlan($0) || $0 == "or" }), !next.prefix(2).contains(where: { Polish.isPlan($0) || Self.times.contains($0) }), f != n { return false }
            // "by Friday, or actually, Thursday works too": a new sentence, not another day in the same one.
            if first.allSatisfy({ Polish.isPlan($0) || $0 == "or" }), let v = next.first(where: { !Polish.isPlan($0) && !Self.times.contains($0) }), Self.isPlanStart(next), Self.verbs.contains(v) { return false }
            // "I am not sure, I mean I am not against it" are two things; "mean" alone is too little to drop the first.
            if !gone.contains(where: { $0 != "mean" && $0 != "actually" && Self.taking.contains($0) }), let k = first.lastIndex(where: Self.isNot),
               first[(k + 1)...].contains(where: { !Polish.isFunctionWord($0) && !next.contains($0) }) { return false }
        }
        if gone.contains("scratch"), !pause { return false }                // "scratch that itch"
        if !taken, gone.allSatisfy(Polish.isNumber), !gone.allSatisfy(next.contains) { return false }      // a phone number
        let people = ["i", "you", "he", "she", "we", "they"]
        // "I think [that you] think that I'm wrong": somebody else is meant.
        if !taken, from > 0, people.contains(b[from - 1]) || from > 1 && people.contains(b[from - 2]), people.contains(gone.last!), !next.prefix(4).contains(gone.last!), gone.count < 4 { return false }
        for w in gone {
            // A "not" or a number only goes when it is said again, or when it was taken back out loud: "after nine, after ten" are two times.
            if Self.isNot(w), !Self.taking.contains(w), !taken, !next.contains(where: Self.isNot) { return false }
            if Polish.isNumber(w), w != "one", !next.contains(w), !taken { return false }
        }
        if !taken, !gone.allSatisfy(Self.fillers.contains) {
            // "[I left the] keys on the table": nothing breaks off and nothing is said again.
            // "[What are the] is there a way" does.
            if gone.count > 1, let n = next.first, !Self.small.contains(gone.last!) || !(Self.helpers.contains(n) || Self.wondering.contains(n) || Self.small.contains(n)) {
                if !next.contains(where: gone.contains), !pause || gone.count > 2 && Self.closing.contains(gone.last!) { return false }
                if !pause, Self.small.contains(gone.last!) || gone.count > 2 && Self.places.contains(gone.last!), !Polish.isFunctionWord(n), !gone.contains(n) { return false }
            }
            // "I was thinking we could, I don't know, maybe rent a boat": only a pause to think.
            if [["i", "don't", "know"], ["i", "don’t", "know"], ["i", "guess"], ["let's", "say"], ["how", "do", "i"], ["what's", "the", "word"]].contains(where: { next.starts(with: $0) }), gone.count > 1, gone.first != next.first || !next.starts(with: gone.prefix(2)) { return false }
            // "I [think that you know,] you think that I know"
            if from > 0, let n = next.first, people.contains(b[from - 1]), people.contains(n) { return false }
            // "Who is coming, who is not coming?"
            if next.prefix(gone.count + 1).contains(where: { Self.isNot($0) }), !gone.contains(where: Self.isNot), !Polish.isFunctionWord(gone.last!) || Self.closing.contains(gone.last!) { return false }
            // "Was it you who left?" with nothing said again
            if !pause, let n = next.first, ["who", "that", "which"].contains(n), gone.first != n, Self.closing.contains(gone.last!), !next.contains(gone.last!) { return false }
            // "We have. Do you want to see it?"
            if ended, gone.count > 1, gone.first != next.first, Self.closing.contains(gone.last!) { return false }
        }
        // Without "no" or "sorry" it is only a slip when it is said again or breaks off: "Anna, Bob, and Carl" are three people, and
        // "I need to call the bank and I need to call the landlord" are two calls.
        if !taken, !gone.allSatisfy(Self.fillers.contains), Self.isMeant(Array(gone), before: b[to..<min(b.count, to + max(10, gone.count + 4))]) { return false }
        // "after noon, after lunch": two times or places, unless one was taken back out loud.
        if !taken, gone.count == 2, gone.first == next.first, ["after", "before", "at", "by", "until", "till", "since", "from", "on", "in"].contains(gone.first!), !Polish.isFunctionWord(gone.last!), !next.contains(gone.last!) { return false }
        // "I really really like it"
        if gone.count == 1, gone.first == next.first, ["really", "very", "much", "way", "many", "super"].contains(gone.first!) { return false }
        // "a long, long road"
        if gone.count == 1, pause, gone.last == next.first, from > 0, ["a", "an", "the", "such"].contains(b[from - 1]), let n = next.dropFirst().first, !Polish.isFunctionWord(n) { return false }
        // One small word that isn't said again belongs to the sentence.
        if gone.count == 1, Polish.isFunctionWord(gone.last!), !Self.fillers.contains(gone.last!), !next.prefix(4).contains(gone.last!), !pause { return false }
        // At the very end nothing comes after it that could have replaced it.
        if to == b.count { return gone.allSatisfy(Self.fillers.contains) }
        return true
    }
    static let helpers: Set<String> = ["do", "did", "does", "am", "is", "are", "was", "were", "can", "could", "will", "would", "should", "have", "has", "had", "must", "may", "might"]
    private static let wondering: Set<String> = ["what", "when", "where", "who", "why", "how", "which", "what's", "what’s", "who's", "who’s", "where's", "where’s", "how's", "how’s", "whose"]
    /// After these a whole sentence may follow: "I think the blue one is better".
    private static let opening: Set<String> = ["think", "thought", "that", "because", "if", "and", "so", "but", "guess", "hope", "know", "believe", "say", "said", "says", "when", "while", "since", "sure", "where", "whether", "until", "before", "after", "what", "how", "why", "or", "then", "maybe", "mean", "suppose", "bet", "wish", "told", "heard", "see"]
    private static let saying: Set<String> = helpers.union(["already", "never", "just", "always", "still", "said", "says", "told", "wants", "needs", "works", "seems", "sounds", "looks", "isn't", "aren't", "wasn't", "don't", "doesn't", "didn't", "can't", "won't", "isn’t", "aren’t", "wasn’t", "don’t", "doesn’t", "didn’t", "can’t", "won’t"]).subtracting(["may"])
    /// Somebody or something, then what it does: "the kids have school", "Anna already did that", "you never told me".
    private static func isSentence(_ w: ArraySlice<String>) -> Bool {
        guard let n = w.first, w.count >= 3, !places.contains(w[w.startIndex + 1]) else { return false }
        if ["you", "he", "she", "we", "they", "there", "nobody", "everybody", "someone", "everyone"].contains(n) { return true }
        // "my passport expires in May", "the car needed a wash"
        if small.contains(n), w.count >= 4, case let (a, v, x) = (w[w.startIndex + 1], w[w.startIndex + 2], w[w.startIndex + 3]), !a.hasSuffix("s"), v.count > 3, v.hasSuffix("s") && !v.hasSuffix("ss") || v.hasSuffix("ed"), !Polish.isFunctionWord(v), !Polish.isPlan(v), places.contains(x) || small.contains(x) { return true }
        if small.contains(n) || ["this", "that", "these", "those"].contains(n) { return w.dropFirst(2).prefix(2).contains(where: saying.contains) || w.dropFirst().first.map { helpers.contains($0) } ?? false }
        return !Polish.isFunctionWord(n) && !Polish.isNumber(n) && saying.contains(w[w.startIndex + 1])
    }
    static let subjects: Set<String> = ["i", "you", "he", "she", "we", "they", "it", "that", "this", "there", "anyone", "anybody", "someone", "somebody", "everyone"]
    /// Whether what comes after "no", "wait", "actually" or "I mean" says the taken-back words anew. Often it is the next thought: "I can do it, but wait, can you check first?"
    private static func takesPlace(_ b: [String], _ from: Int, _ to: Int, begin: Int, stop: Int, asked: Bool) -> Bool {
        let cues = (from..<to).filter { isCue(b, $0, to) }
        guard let first = cues.first, let c = cues.last, first > from, stop > c, !b[from..<to].contains(where: { ["scratch", "make", "correction", "rather"].contains($0) }) else { return true }
        let leading = joins.union(["oh", "well", "um", "uh", "i", "no", "wait", "sorry", "actually", "okay", "yeah"])
        var said = b[from..<first]; while let l = said.last, leading.contains(l) { said.removeLast() }
        let before = b[min(begin, from)..<first].drop { leading.contains($0) && $0 != "i" }, front = b[min(begin, from)..<from].drop { leading.contains($0) && $0 != "i" }
        // "Wait for Anna, no, wait for Ben": that "wait" is something to do.
        var at = c + 1; while at < stop, leading.contains(b[at]), b[at] != "i", b[at] != "wait" || isCue(b, at, to) { at += 1 }
        let next = b[at...stop]
        guard let f = said.first, let n = next.first else { return true }
        // "I'm just a, no, what was the result?" broke off, so it goes.
        if small.contains(said.last!) || ["of", "than"].contains(said.last!) { return true }
        let second = next.dropFirst().first ?? "", asks = helpers.contains(n) || n.hasSuffix("n't") || n.hasSuffix("n’t")
        // A question after something that was none.
        let wasAsked = before.first.map { helpers.contains($0) || wondering.contains($0) || $0.hasSuffix("n't") || $0.hasSuffix("n’t") } ?? false
        if !wasAsked {
            if asks, asked || subjects.contains(second) { return false }
            if wondering.contains(n), !before.contains(where: wondering.contains) || asked && helpers.contains(second) { return false }
        }
        // The same start twice: "I know who you are, sorry, I know what you did", "Tell Mark, I mean, tell Lisa".
        let same = f == n && (said.dropFirst().first == second || !Polish.isFunctionWord(n))
        // One question for another: "In what year, no, sorry, what is the name …?"
        if asked, wasAsked, wondering.contains(n), b[first...c].contains(where: { ["no", "sorry"].contains($0) }) { return true }
        if !isAlike(said, next, onlyMean: cues.allSatisfy { b[$0] == "mean" || b[$0] == "meant" }, whole: front.isEmpty, front: front.last) { return false }
        if front.isEmpty, same { return true }
        // "I love you, no, I really do", "You should come, I mean, you really should": that points back to it.
        if let l = next.last(where: { $0 != "too" }), l != "may", helpers.contains(l), next.count > 1, said.count > 1 { return false }
        // "We should book [the table, or wait,] the kids have school": a sentence of its own does not fit in there.
        if front.count >= 2 || front.count == 1 && !small.contains(front.first!), !front.last.map(opening.contains)!, isSentence(next), !isSentence(said) { return false }
        // "The my phone"
        if small.contains(front.last ?? ""), to < b.count, b[to] != front.last, small.contains(b[to]) || subjects.contains(b[to]) { return false }
        guard front.isEmpty || isSentence(said) && isSentence(next), said.count >= 3 else { return true }
        // A whole thought only gives way to one that starts the same or has something of it in it.
        if cues.allSatisfy({ b[$0] == "mean" }) { return false }
        return said.contains { !Polish.isFunctionWord($0) && !fillers.contains($0) && next.contains($0) }
    }
    static let pasts: Set<String> = Set("sold chose hid bit swam sang sank shook shot spread swore tore wore heard dug forgot forgave hung lent lit beat fed fled laid lay rode sought shone shrank sprang stuck stung struck swept swung understood saw did drank went came took made got gave said told lost broke felt fell found thought knew left kept held stood sat met paid sent spent built bought brought caught taught ran rang began became grew threw drew flew wrote drove rose spoke chose froze stole won hit cut put shut cost hurt set let read led need want like love hate know think say get go come take make give keep feel look seem work help show use stop start provide contain cause slid ate drank slept woke dealt wore include require mean means".split(separator: " ").map(String.init))
    /// "The clients want", but "the client wants".
    private static let plain: Set<String> = Set("need want like love hate know think say get go come take make give keep feel look seem work help show use stop start provide contain cause require include mean talk call eat drink sleep ask tell live die happen write send leave meet bring buy sell pay".split(separator: " ").map(String.init))
    /// Whether the thing just said does something now: "the client [wants]", "the server [is]", "the hotel [lost]".
    static func doesSomething(_ after: ArraySlice<String>, many: Bool = true) -> Bool {
        for (k, w) in after.prefix(5).enumerated() {
            if ["thanks", "always"].contains(w) { continue }
            if saying.contains(w) || pasts.contains(w) && !plain.contains(w) || many && plain.contains(w) || isNot(w) || ["'s", "’s", "'ll", "’ll"].contains(where: { w.hasSuffix($0) && w.count > $0.count }) && k == 0 { return true }
            if w.count > 3, w.hasSuffix("s") && !w.hasSuffix("ss") || w.hasSuffix("ed"), !Polish.isFunctionWord(w), !Polish.isPlan(w) { return true }
            if Polish.isFunctionWord(w), !weighty.contains(w), !["also", "often", "even", "all", "both"].contains(w) { return false }
        }
        return false
    }
    /// After these the thing they lead to is still missing: "I think the app, the app crashes".
    private static let leading: Set<String> = ["think", "thought", "that", "because", "if", "and", "so", "but", "guess", "hope", "when", "while", "whether", "where", "then", "maybe", "suppose", "or", "says", "how", "why", "also", "well", "sometimes", "usually", "basically", "actually", "honestly", "apparently", "now", "today", "yesterday", "tomorrow", "just", "um", "uh", "yeah", "okay", "oh", "like", "is", "are", "was", "were"]
    /// "I spoke to the client, the client wants a discount": the next sentence begins with what the last one ended with. Nothing was said twice by mistake.
    private static func comesBack(_ words: [Word], _ b: [String], _ from: Int, _ to: Int, begin: Int) -> Bool {
        guard !(from..<to).contains(where: { isCue(b, $0, to) }) else { return false }
        // "[the client,] the client wants" and "the [client, the] client wants" leave the same words.
        var i = from, e = to
        while i > begin, e > i, b[i - 1] == b[e - 1] { i -= 1; e -= 1 }
        guard i > begin, e < b.count else { return false }
        var core = b[i..<e]; while let l = core.last, small.contains(l) || joins.contains(l) && core.count > 1 { core.removeLast() }
        guard core.count <= 4, let last = core.last, let at = b[e..<min(b.count, e + 4)].firstIndex(of: last) else { return false }
        let stop = (at..<b.count).first { ".?!,".contains(words[$0].text.last ?? " ") } ?? b.count - 1
        let front = b[begin..<i], after = b[(at + 1)..<(stop + 1)], before = front.last!
        let mark = words[i..<e].contains { ".?!…".contains($0.text.last ?? " ") }
        // "It's good. good to know": a new sentence would begin with a capital letter.
        if mark, words[e].text.first?.isLowercase ?? false { return false }
        let easy = front.allSatisfy { leading.contains($0) || fillers.contains($0) || replies.contains($0) || Polish.isPlan($0) || whens.contains($0) }
        // Over a full stop only what broke off goes: "I want to go to the. The store is closed".
        if mark { return (!easy || front.count > 2) && (!Polish.isFunctionWord(last) || closing.contains(last) || ["so", "too"].contains(last)) }
        if core.count == 1, last == "so", ["guess", "think", "hope", "know", "suppose", "believe", "say", "said"].contains(before) { return true }
        if core.count == 1, wondering.contains(last), ["now", "then", "so", "but"].contains(before), after.first.map(helpers.contains) ?? false { return true }
        guard !easy else { return false }
        // "I trusted you and you told everybody"
        if core.count == 1, closing.contains(last), b[i..<e].contains(where: joins.contains) { return true }
        // "I guess so, so what have you been doing?", "But not today, today was my day", "The question is, is it worth it?"
        if core.count == 1, helpers.contains(last), Polish.isFunctionWord(before) { return false }
        if core.count == 1, ["so", "too", "here", "there", "now", "today", "tomorrow", "tonight", "yesterday", "is", "are", "was", "were", "do", "does", "did", "can", "will", "have", "other", "time", "in", "on"].contains(last) {
            guard let n = after.first else { return false }
            return subjects.contains(n) || wondering.contains(n) || ["so", "too", "other"].contains(last) || saying.contains(n) || ["let's", "let’s", "i'm", "i’m", "it's", "it’s"].contains(n)
        }
        guard !Polish.isFunctionWord(last), !saying.contains(last), !isNot(last), !leading.contains(before) || before == "like" || before == "is" || before == "that" && front.count > 2 else { return false }
        // "In the morning the server, the server went down": that is only when.
        if places.contains(front.first!), front.count <= 3 { return false }
        // "my personal, and my personal life has …" goes on with the same thing; "We use Postgres and Postgres is slow" doesn't.
        if joins.contains(b[e - 1]), let n = after.first, !doesSomething([n]) { return false }
        return doesSomething(after, many: last.hasSuffix("s") || ["people", "kids", "children", "men", "women", "team", "police"].contains(last))
    }
    private static let kinds: [(String) -> Bool] = [{ Polish.isPlan($0) || whens.contains($0) }, { places.contains($0) }, { small.contains($0) || ["this", "that", "these", "those"].contains($0) }, { subjects.contains($0) }, { helpers.contains($0) || wondering.contains($0) }, { ["left", "right", "top", "bottom", "middle", "back", "front", "up", "down", "side"].contains($0) }]
    private static func isHow(_ w: String) -> Bool { !Polish.isFunctionWord(w) && (w.count > 4 && w.hasSuffix("er") && !["paper", "computer", "number", "server", "order", "letter", "folder", "header", "footer", "water", "dinner", "user", "customer", "summer", "winter", "october", "november", "december", "september", "corner", "center", "power", "printer", "router", "sister", "brother", "mother", "father", "daughter", "designer", "developer", "manager", "partner", "owner", "driver", "teacher", "doctor", "career", "matter", "other", "another", "newsletter", "banner", "layer", "filter", "container", "helper", "charger", "poster", "speaker", "trailer", "counter", "tower", "flower", "chapter", "master", "monster", "member", "answer", "after", "under", "over", "never", "ever"].contains(w) || w.count > 4 && w.hasSuffix("ly") && !["family", "reply", "italy", "july", "supply", "assembly", "emily", "sally", "kelly", "early"].contains(w)) }
    /// Whether the new words can stand where the old ones stood: a day for a day, a place for a place. "Make the logo bigger, I mean the one on the left" only says which.
    private static func isAlike(_ said: ArraySlice<String>, _ next: ArraySlice<String>, onlyMean: Bool, whole: Bool, front: String?) -> Bool {
        // "Send me the [address, I mean] of the restaurant"
        if let n = next.first, let f = said.first, belonging.contains(n), !belonging.contains(f), !said.contains(n) { return false }
        // "Open the settings, I mean the ones for the keyboard", "Cut the intro, I mean the part with the logo": that says which, or how much of it.
        // "at four, I mean half past four", "nine hundred, I mean a thousand"
        if let f = said.first, said.count <= 2, Polish.isNumber(f), next.prefix(3).contains(where: { Polish.isNumber($0) }), next.first.map({ ["a", "half", "quarter", "about", "around", "almost", "nearly"].contains($0) }) == true { return true }
        if onlyMean, let k = next.prefix(5).firstIndex(where: { partial.contains($0) }), !next[..<k].contains(where: { !small.contains($0) && !weighty.contains($0) && Polish.isFunctionWord($0) }), !said.contains(where: partial.contains) { return false }
        if onlyMean, next.prefix(4).dropFirst().contains(where: { ["who", "which", "where"].contains($0) }), !said.contains(where: { ["who", "which", "where"].contains($0) }) { return false }
        // "Put my name on it, I mean my full name"
        if onlyMean, said.count > 2, let l = said.last, ["it", "them"].contains(l), !next.contains(l), !next.contains(where: { helpers.contains($0) || pasts.contains($0) }) { return false }
        // "to the [left, I mean the] logo"
        var said = said, next = next
        if said.starts(with: ["you", "know"]), said.count > 2 { said = said.dropFirst(2) }
        if let l = front, small.contains(l), let n = next.first, small.contains(n), !small.contains(said.first ?? "") { next = next.dropFirst() } else if let f = said.first, let n = next.first, small.contains(f), small.contains(n), f == n || said.count == 2 { said = said.dropFirst(); next = next.dropFirst() }
        guard let f = said.first, let n = next.first else { return true }
        func kind(_ w: String) -> Int { isHow(w) ? 9 : kinds.firstIndex { $0(w) } ?? 8 }
        // "bigger", "today" at the end would be gone without anything in its place.
        let again = zip(said, next).prefix { $0 == $1 }.count
        if said.count > 1, again < 2, !whole || f != n, let l = said.last, [0, 9].contains(kind(l)), !next.prefix(8).contains(where: { kind($0) == kind(l) }) { return false }
        guard onlyMean else { return true }
        if f == n {
            let same = zip(said, next).prefix { $0 == $1 }.count, x = said.dropFirst(same).first, y = next.dropFirst(same).first
            return x == nil || y == nil || kind(x!) == kind(y!) && isNot(x!) == isNot(y!)
        }
        return kind(f) == kind(n)
    }
    private static let belonging: Set<String> = ["of", "about", "between", "above", "below", "behind", "around", "against", "during", "without"]
    /// What may follow a word that was put right: "Tell Oscar | that …", "a square | around the title".
    static let goesOn: Set<String> = places.union(belonging).union(["that", "after", "before", "during", "until", "tomorrow", "today", "tonight", "euros", "dollars", "pounds", "percent", "people", "minutes", "hours", "days", "weeks", "months", "times"])
    private static let partial: Set<String> = ["one", "ones", "part", "parts", "half", "rest", "version", "bit", "section", "piece", "kind", "type", "all", "both", "each", "first", "last", "whole", "entire", "same", "everything", "anything", "something"]
    private static func isThought(_ b: [String], _ e: Int, after front: ArraySlice<String>) -> Bool {
        if ["i", "we", "he", "she", "they", "it", "there"].contains(b[e]) || ["'s", "’s", "'re", "’re", "'m", "’m", "'ll", "’ll"].contains(where: { b[e].hasSuffix($0) }) && ["i", "we", "he", "she", "they", "it", "there", "you"].contains(b[e].prefix { $0.isLetter }) { return !["i", "it"].contains(b[e]) || b[e + 1] != "mean" }
        // "We can meet at [the office, or actually,] my place is closer"
        return ["my", "the", "our", "his", "her", "your", "their", "this", "that"].contains(b[e]) && b[(e + 1)..<min(b.count, e + 4)].contains(where: verbs.contains) && front.contains { verbs.contains($0) || asking.contains($0) || ["have", "need", "want", "let's", "i'll", "we'll"].contains($0) }
    }
    /// "I have to go, sorry, I have a meeting"
    private static func isReason(_ gone: ArraySlice<String>, _ next: ArraySlice<String>) -> Bool {
        // "We can walk, or wait, we have the bikes"
        if let n = next.first, ["i", "we"].contains(n), gone.first == n, let c = gone.firstIndex(of: "wait"), c - gone.startIndex >= 3, !gone.contains("no"), ["am", "are", "have", "need"].contains(next.dropFirst().first ?? ""), gone.dropFirst().first != next.dropFirst().first { return true }
        // "Let's go to the beach, no, it's too cold"
        let about = ["it", "it's", "it’s", "that's", "that’s", "there's", "there’s"].contains(next.first ?? "")
        guard let n = next.first, let c = gone.firstIndex(where: { about ? taking.contains($0) : $0 == "sorry" }), about || !gone.contains(where: { $0 != "sorry" && taking.contains($0) }) else { return false }
        let said = gone[..<c], same = zip(gone, next).prefix { $0 == $1 }.count
        if gone.contains("wait"), !about { return false }
        if gone.first == n, ["i", "we", "i'm", "we're", "i’m", "we’re"].contains(n) { return same < 3 && (n.count > 2 || ["am", "was", "are", "were", "have", "had", "need", "can't", "can’t"].contains(next.dropFirst().first ?? "")) }
        // "I can't talk now, sorry, I'm in a meeting", "The shop is closed, sorry, the owner is sick"
        guard said.count >= 3, next.count >= 2, let f = said.first, let l = said.last(where: { $0 != "or" && $0 != "oh" }), !Polish.isFunctionWord(l) || closing.contains(l), !places.contains(f), said.contains(where: { asking.contains($0) || verbs.contains($0) || $0.contains(where: { "'’".contains($0) }) }) else { return false }
        return same < 2 && !(same == 1 && n.contains { "'’".contains($0) }) && !said.contains { !Polish.isFunctionWord($0) && !Self.isNot($0) && next.contains($0) }
    }
    static let small: Set<String> = ["the", "a", "an", "my", "our", "your", "his", "her", "their"]
    private static let joins: Set<String> = ["and", "or", "but", "so", "then", "also", "plus"]
    /// Small words a thought can end with: "I saw him", "what it is", "come in".
    static let closing: Set<String> = ["me", "him", "her", "them", "us", "it", "you", "mine", "yours", "his", "hers", "ours", "theirs", "is", "was", "are", "were", "do", "does", "did", "can", "will", "have", "has", "not", "too", "here", "there", "now", "then", "again", "one", "off", "out", "up", "down", "back", "over", "all", "this", "that"]
    private static let describing: Set<String> = ["global", "local", "final", "main", "new", "whole", "entire", "same", "other", "next", "current", "previous", "upcoming", "following", "actual", "original", "general", "special", "different", "important", "certain", "really", "very"]
    /// A whole thought that says something the next words don't say again.
    private static func isMeant(_ gone: [String], before next: ArraySlice<String>) -> Bool {
        var g = gone; while let l = g.last, joins.contains(l) || ["um", "uh"].contains(l) { g.removeLast() }
        guard let end = g.last else { return false }
        // A word that broke off counts as said again: "the rep, the report".
        func again(_ w: String) -> Bool { next.contains { $0 == w || w.count > 2 && $0.hasPrefix(w) } }
        // "a mistake in the new, …": the thing itself was never said.
        if g.count > 1, describing.contains(end), ["the", "a", "an", "my", "our", "your"].contains(g[g.count - 2]) { return false }
        let small = Polish.isFunctionWord(end)
        if small, !closing.contains(end) { return false }                  // "I want to buy the, …" breaks off
        let lost = g.filter { !Polish.isFunctionWord($0) && !fillers.contains($0) && !again($0) }
        if small { return !lost.isEmpty && g.count > gone.count - 1 || g.count < gone.count && !next.starts(with: g) || ["me", "him", "her", "them", "us"].contains(end) && !next.contains(end) }
        return !lost.isEmpty || g.count < gone.count && !next.starts(with: g) || g.count > 1 && !next.prefix(3).contains(g[0])
    }
    private static func runsOn(_ w: Word) -> Bool { w.text.last?.isLetter == true }
    /// "Could you explain, I mean, the difference", "The engine, I mean, needs to be replaced": no pause is left behind.
    private static func leadsOn(_ out: [Word], _ words: [Word], _ e: Int) -> Bool {
        guard e < words.count, let l = out.last else { return false }
        let next = Polish.bare(words[e].text), last = Polish.bare(l.text)
        if helpers.contains(next) || lacks.contains(next) || last.hasSuffix("ly") && Kinds.isDoing(next) { return true }
        let k = Kinds.of(out.suffix(10).map(\.text)).last
        return (small.contains(next) || ["more", "less", "some"].contains(next)) && k == .verb || k == .adjective && out.count > 1 && small.contains(Polish.bare(out[out.count - 2].text)) && !Polish.isFunctionWord(next)
    }
    private static let lacks: Set<String> = ["needs", "wants", "looks", "seems", "works", "keeps", "sounds"]
    private static func without(_ words: [Word], _ goes: [Bool]) -> [Word] {
        var out: [Word] = [], i = 0
        while i < words.count {
            guard goes[i] else { out.append(words[i]); i += 1; continue }
            var e = i; while e < words.count, goes[e] { e += 1 }
            let first = out.last.map { ".?!".contains($0.text.last ?? " ") } ?? true, mark = words[e - 1].text.last ?? " "
            let filler = words[i..<e].allSatisfy { fillers.contains(Polish.bare($0.text)) }
            if !first, let l = out.last?.text.last {
                if ".?!".contains(mark), e == words.count || filler {          // "I think so, you know." keeps its full stop
                    if ",;:".contains(l) { out[out.count - 1].text.removeLast() }
                    out[out.count - 1].text.append(mark)
                } else if l == ",", mark == "," || e < words.count && Polish.bare(words[e].text) == "to", filler, leadsOn(out, words, e) || Polish.isFunctionWord(out.last!.text) || out.last!.text.contains(where: { "'’".contains($0) }) { out[out.count - 1].text.removeLast() }
            }
            if e < words.count {
                var w = words[e]
                let start = out.last.map { ".?!".contains($0.text.last ?? " ") } ?? true, b = Polish.bare(w.text)
                if start { w.text = Polish.capitalised(w.text) }
                else if !filler, ".?!-—–…".contains(mark), w.text.first?.isUppercase == true, w.text.dropFirst().allSatisfy({ !$0.isUppercase }), b != "i", !b.hasPrefix("i'"), !b.hasPrefix("i’"), EnglishWords.containsExactLowercase(b) { w.text = w.text.prefix(1).lowercased() + w.text.dropFirst() }
                out.append(w); e += 1
            }
            i = e
        }
        return out
    }
}
