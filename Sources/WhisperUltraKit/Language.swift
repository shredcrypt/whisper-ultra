import Foundation
import Observation
import Synchronization

/// The language of the menus, settings and messages. What is dictated has a language of its own (`Settings.language`).
public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case auto, en, zhHant = "zh-hant"

    /// Automatic follows the Mac: the first of its languages that this app has.
    public func isChinese(mac: [String] = Locale.preferredLanguages) -> Bool {
        switch self {
        case .en: false
        case .zhHant: true
        case .auto: mac.first { $0.lowercased().hasPrefix("en") || Self.isTraditional($0) }.map(Self.isTraditional) ?? false
        }
    }
    /// "zh-Hant-TW", "zh-TW", "zh_HK", "yue-Hant" and so on.
    public static func isTraditional(_ code: String) -> Bool {
        let p = code.lowercased().split { $0 == "-" || $0 == "_" }.map(String.init)
        guard let f = p.first, f == "zh" || f == "yue", !p.contains("hans") else { return false }
        return p.contains("hant") || p.contains("tw") || p.contains("hk") || p.contains("mo") || (f == "yue" && !p.contains("cn"))
    }
    /// Every view that shows a text looks here, so an open window changes its language at once.
    private final class Shown: Observable, Sendable {
        let registrar = ObservationRegistrar(), value = Atomic<Bool>(false)
        var chinese: Bool {
            get { registrar.access(self, keyPath: \.chinese); return value.load(ordering: .relaxed) }
            set { registrar.withMutation(of: self, keyPath: \.chinese) { value.store(newValue, ordering: .relaxed) } }
        }
    }
    private static let shown = Shown()
    /// Set once at the start and whenever the choice changes. The checks and the install script stay with English.
    public static var showsChinese: Bool {
        get { shown.chinese }
        set { shown.chinese = newValue }
    }
    /// For dates, sizes and names of days.
    public static var locale: Locale { showsChinese ? Locale(identifier: "zh-Hant-TW") : .current }
}

/// The text in the app's language. English is both the key and the text itself; {1}, {2} … are filled in.
public func L(_ english: String, _ parts: Any...) -> String {
    fill(AppLanguage.showsChinese ? TraditionalChinese.texts[english] ?? english : english, parts.map { "\($0)" })
}
/// For texts that are kept in English and translated when they are shown, such as a reason for a failure. The check finds them by this name.
@inlinable public func later(_ english: String) -> String { english }
/// Between two sentences.
public var sentenceGap: String { AppLanguage.showsChinese ? "" : " " }

private func fill(_ text: String, _ parts: [String]) -> String {
    guard !parts.isEmpty, text.contains("{") else { return text }
    var out = "", rest = Substring(text)
    while let at = rest.firstIndex(of: "{") {
        let next = rest.index(after: at)
        // What was put in is never looked at again, whatever somebody dictated.
        if next < rest.endIndex, let n = rest[next].wholeNumberValue, n >= 1, n <= parts.count, let end = rest.index(next, offsetBy: 1, limitedBy: rest.endIndex), end < rest.endIndex, rest[end] == "}" {
            out += rest[..<at] + parts[n - 1]; rest = rest[rest.index(after: end)...]
        } else { out += rest[...at]; rest = rest[next...] }
    }
    return out + rest
}

/// Notes in the history are stored in English, so that they can still be read after the language was changed.
public func shownNote(_ stored: String) -> String {
    stored.components(separatedBy: " · ").map { p in
        if let m = p.wholeMatch(of: #/Left out (\d+) s of another voice/#) { return L("Left out {1} s of another voice", m.1) }
        return L(p)
    }.joined(separator: " · ")
}
