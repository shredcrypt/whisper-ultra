import Foundation

/// Where full stops and commas are typed. Nobody ends a chat message with a full stop.
public enum Marks: String, Codable, CaseIterable, Sendable { case everywhere, notInChats, nowhere }

public extension Settings {
    /// The text as it is typed into this app.
    func written(_ text: String, in app: String?) -> String {
        switch marks {
        case .everywhere: return text
        case .notInChats: guard let app, Marks.chats.contains(app) else { return text }
        case .nowhere: break
        }
        return Marks.leaveOut(text, but: snippets.map(\.expansion))
    }
}

public extension Marks {
    /// Signal, WhatsApp, Telegram (both of them), Messages, Discord, LINE, WeChat, Viber.
    static let chats: Set<String> = ["org.whispersystems.signal-desktop", "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram", "com.tdesktop.Telegram",
                                     "com.apple.MobileSMS", "com.hnc.Discord", "jp.naver.line.mac", "com.tencent.xinWeChat", "com.viber.osx"]

    /// Without full stops and commas. What is part of a word, a number or an address stays (3.5, 1,000, example.com, U.S.), and so do the
    /// numbers of a list, "…", and a mark between two numbers: "in 2026, 30 people" would be another number without it.
    /// `but`: voice snippets, which somebody wrote exactly like this.
    static func leaveOut(_ text: String, but own: [String] = []) -> String {
        let c = Array(text), kept = own.contains { $0.contains(where: isMark) } ? places(of: own, in: text) : []
        var out: [Character] = [], i = 0
        out.reserveCapacity(c.count)
        while i < c.count {
            defer { i += 1 }
            guard isMark(c[i]), !kept.contains(i) else {
                // "yes , no": one space is enough.
                if c[i] == " ", i > 0, isMark(c[i - 1]), !kept.contains(i - 1), out.last == " " { continue }
                out.append(c[i]); continue
            }
            var n = i + 1
            while n < c.count, "\"'”’)]»」』）".contains(c[n]) { n += 1 }          // “Okay.” she said
            let wide = "。，、".contains(c[i]), ends = n == c.count || c[n].isWhitespace
            guard wide || ends, !isPartOfWord(c, i), !isBetweenNumbers(c, i, n) else { out.append(c[i]); continue }
            // "6 p.m." is 6 pm in a chat.
            if c[i] == ".", out.count >= 3, out[out.count - 2] == ".", "mM".contains(out[out.count - 1]), "aApP".contains(out[out.count - 3]),
               out.count == 3 || !out[out.count - 4].isLetter { out.remove(at: out.count - 2) }
            // Chinese and Japanese have no spaces: a mark between two words becomes one.
            if wide, !ends, n == i + 1, out.last.map(\.isWhitespace) == false { out.append(" ") }
        }
        return out.contains { !$0.isWhitespace } ? String(out) : text
    }

    private static func isMark(_ c: Character) -> Bool { ".,。，、،".contains(c) }
    private static func isPartOfWord(_ c: [Character], _ i: Int) -> Bool {
        guard c[i] == "." else { return false }
        if i > 0 && c[i - 1] == "." || i + 1 < c.count && c[i + 1] == "." { return true }                 // "wait..."
        var a = i
        while a > 0, !c[a - 1].isWhitespace { a -= 1 }
        let w = c[a..<i]
        // "1." at the start of a line.
        if !w.isEmpty, w.count < 4, w.allSatisfy(\.isNumber), i + 1 < c.count, c[i + 1] == " " {
            var l = a
            while l > 0, c[l - 1] == " " { l -= 1 }
            if l == 0 || c[l - 1].isNewline { return true }
        }
        // "U.S.", "e.g.", but not "a.m."
        let p = String(w.drop { !$0.isLetter }).split(separator: ".", omittingEmptySubsequences: false)
        return p.count > 1 && p.allSatisfy { $0.count == 1 && $0.first!.isLetter } && !["a.m", "p.m"].contains(p.joined(separator: ".").lowercased())
    }
    private static func isBetweenNumbers(_ c: [Character], _ i: Int, _ next: Int) -> Bool {
        guard i > 0, c[i - 1].isNumber else { return false }
        var n = next
        while n < c.count, c[n] == " " { n += 1 }
        return n < c.count && (c[n].isNumber || "$€£¥".contains(c[n]) && n + 1 < c.count && c[n + 1].isNumber)
    }
    /// The letters, counted from the start, that came from one of these.
    private static func places(of own: [String], in text: String) -> Set<Int> {
        var out = Set<Int>()
        for o in own where o.contains(where: isMark) {
            var from = text.startIndex
            while let r = text.range(of: o, options: .caseInsensitive, range: from..<text.endIndex), !r.isEmpty {
                let a = text.distance(from: text.startIndex, to: r.lowerBound)
                out.formUnion(a..<a + text.distance(from: r.lowerBound, to: r.upperBound))
                from = r.upperBound
            }
        }
        return out
    }
}
