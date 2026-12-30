import Foundation
import SQLite3

public struct DictionaryEntry: Codable, Equatable, Identifiable, Sendable {
    public var term: String
    public var aliases: [String]
    public var id: String { term.lowercased() }
    public init(term: String, aliases: [String] = []) { self.term = term; self.aliases = aliases }
}

public struct SnippetEntry: Codable, Equatable, Identifiable, Sendable {
    public var trigger: String
    public var expansion: String
    public var id: String { trigger.lowercased() }
    public init(trigger: String, expansion: String) { self.trigger = trigger; self.expansion = expansion }
}

public enum ShortcutMode: String, Codable, CaseIterable, Sendable { case auto, hold, toggle }
public enum ShortcutKey: String, Codable, CaseIterable, Sendable {
    case rightOption, rightCommand, rightControl, rightShift, function
    public var label: String {
        switch self {
        case .rightOption: L("Right Option ⌥")
        case .rightCommand: L("Right Command ⌘")
        case .rightControl: L("Right Control ⌃")
        case .rightShift: L("Right Shift ⇧")
        case .function: L("Globe / Fn")
        }
    }
    public var short: String {
        switch self {
        case .rightOption: L("right ⌥")
        case .rightCommand: L("right ⌘")
        case .rightControl: L("right ⌃")
        case .rightShift: L("right ⇧")
        case .function: "Fn"
        }
    }
}

public enum SpeechModel: String, Codable, CaseIterable, Sendable {
    case cohere2Nano, cohere2, unified, v3

    public var isCohere: Bool { self == .cohere2Nano || self == .cohere2 }

    public var label: String {
        switch self {
        case .cohere2Nano: "Cohere 2.0 Nano"
        case .cohere2: "Cohere 2.0"
        case .unified: "Parakeet Unified EN"
        case .v3: "Parakeet v3"
        }
    }
    public var summary: String {
        switch self {
        case .cohere2Nano: L("Best accuracy, whispers and loud cafés. 14 languages + Auto. 450 MB (~110 MB RAM).")
        case .cohere2: L("Full-size model (4.3 GB). Slow (~30 s per dictation, no live preview); use Cohere 2.0 Nano for fast dictation.")
        case .unified: L("Fastest English model (~40 ms). 590 MB (~280 MB RAM).")
        case .v3: L("25 European languages. 480 MB (~580 MB RAM).")
        }
    }
    public static let cohereLanguages: Set<String> = ["auto", "en", "fr", "de", "es", "it", "pt", "nl", "pl", "el", "ar", "ja", "zh", "vi", "ko"]
    public func supports(language: String) -> Bool {
        let base = Settings.normalizeLanguage(language)
        switch self {
        case .cohere2Nano, .cohere2: return Self.cohereLanguages.contains(base)
        case .unified: return base == "en"
        case .v3: return !["ar", "ja", "zh", "vi", "ko"].contains(base)
        }
    }
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "cohere2Nano", "ultra": self = .cohere2Nano
        case "cohere2": self = .cohere2
        case "unified": self = .unified
        case "v3": self = .v3
        default: self = .cohere2Nano
        }
    }
}

public enum Hardware: String, Codable, CaseIterable, Sendable { case auto, gpu, cpu }
public enum OverlayPosition: String, Codable, CaseIterable, Sendable { case bottom, top }

public struct Settings: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 4
    public var schemaVersion = Settings.currentSchemaVersion
    // Transcription
    public var model = SpeechModel.cohere2Nano
    public var language = "en"
    public var languages: [String] = []        // with "Automatic": only these are heard. Empty: any
    public var dictionary: [DictionaryEntry] = []
    public var snippets: [SnippetEntry] = []
    public var smartEdits = true
    public var contextAware = true
    public var autoLearn = true
    public var learnWords = true               // listens for the names and unusual words somebody says again and again
    public var notMyWords: [String] = []       // taken out of those by hand
    public var onlyMyVoice = true              // leaves out what other people say
    public var cleanup = false
    public var rawAudio = false
    // Live preview
    public var livePreview = true
    public var overlayPosition = OverlayPosition.bottom
    // Microphone
    public var microphones = [Settings.builtInMic, Settings.systemDefaultMic]
    public var keepMicReady = 120.0           // seconds the microphone stays on after a dictation (< 0 = Always)
    public var fullVolume = true               // the Mac's own microphone all the way up while it listens
    // Recordings
    public var keepRecordings = true
    public var recordingsGB = 5
    // Shortcut
    public var shortcutKey = ShortcutKey.rightOption
    public var shortcutMode = ShortcutMode.auto
    public var holdMs = 300.0
    // Recognition
    public var translate = false
    public var silenceFilter = true
    public var removeFillers = true
    public var digits = true
    public var lists = true
    public var trailingSpace = true
    public var marks = Marks.everywhere         // full stops and commas
    // Cleanup
    public var cleanupInstructions = ""        // empty = the built-in ones
    public var correctionCue = ""
    // Models
    public var unloadAfterMinutes = 0          // 0 = never: Cohere 2.0 Nano holds ~110 MB, and starting it again can take long on a full disk
    public var streaming = true
    public var hardware = Hardware.auto
    // App
    public var appLanguage = AppLanguage.auto  // menus and messages
    public var openAtLogin = true
    public var updatesItself = true            // only a copy from the releases can
    public var historyLimit = 200
    public var imported = false
    public var importedWispr = false

    public struct WisprImportResult: Equatable, Sendable {
        public enum Status: Equatable, Sendable { case ok, notInstalled, unreadable }
        public var status: Status
        public var wordsAdded: Int = 0
        public var snippetsAdded: Int = 0
        public var wordsSkippedLimit: Int = 0
        public var snippetsSkippedLimit: Int = 0
        public var snippetsSkippedTooLong: Int = 0
        public init(status: Status, wordsAdded: Int = 0, snippetsAdded: Int = 0, wordsSkippedLimit: Int = 0, snippetsSkippedLimit: Int = 0, snippetsSkippedTooLong: Int = 0) {
            self.status = status; self.wordsAdded = wordsAdded; self.snippetsAdded = snippetsAdded
            self.wordsSkippedLimit = wordsSkippedLimit; self.snippetsSkippedLimit = snippetsSkippedLimit; self.snippetsSkippedTooLong = snippetsSkippedTooLong
        }
    }
    /// The Mac's own microphone comes first: it is on at once. Earbuds need up to a second, lose the first word, and
    /// drop to telephone quality for music and voice while they listen.
    public static let builtInMic = "builtin"
    public static let systemDefaultMic = "default"
    public init() {}
    public var recordingsBytes: Int { recordingsGB * 1_000_000_000 }

    /// The languages to choose between, when there is a choice. Only Cohere 2.0 models can be told.
    public var among: [String] { language == "auto" && model.isCohere ? languages : [] }
    /// Ticked or taken off in Settings. Whoever ticks one wants it used, so "Automatic" is chosen with it. Chinese is written in one way.
    public mutating func speak(_ l: String, _ on: Bool) {
        languages.removeAll { $0 == l || (on && l.hasPrefix("zh") && $0.hasPrefix("zh")) }
        if on { languages.append(l); language = "auto" }
    }
    static func cleanLanguages(_ raw: [String]) -> [String] {
        var out: [String] = []
        for l in raw.map(cleanLanguage) where l != "auto" && SpeechModel.cohere2Nano.supports(language: l) && !out.contains(where: { $0 == l || ($0.hasPrefix("zh") && l.hasPrefix("zh")) }) { out.append(l) }
        return out
    }

    public static func normalizeLanguage(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == "auto" { return "auto" }
        return String(trimmed.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? Substring(trimmed))
    }

    /// The same with one difference kept: "zh-hant" (also from "zh-TW" and "zh-HK") writes the characters of Taiwan and Hong Kong.
    public static func cleanLanguage(_ raw: String) -> String {
        AppLanguage.isTraditional(raw.trimmingCharacters(in: .whitespacesAndNewlines)) ? "zh-hant" : normalizeLanguage(raw)
    }
    /// For somebody who opens the app for the first time: what the Mac speaks is most likely what they speak.
    public static func firstLanguage(mac: [String] = Locale.preferredLanguages) -> String {
        let l = mac.first.map(cleanLanguage) ?? "en"
        return SpeechModel.cohere2Nano.supports(language: l) ? l : "en"
    }

    // A settings file from an older version keeps working: anything missing gets its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        func get<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? fallback }
        schemaVersion = get(.schemaVersion, 1)
        model = get(.model, d.model)
        language = Self.cleanLanguage(get(.language, d.language)); languages = Self.cleanLanguages(get(.languages, d.languages)); appLanguage = get(.appLanguage, d.appLanguage)
        learnWords = get(.learnWords, d.learnWords); notMyWords = get(.notMyWords, d.notMyWords)
        dictionary = get(.dictionary, d.dictionary)
        snippets = get(.snippets, d.snippets)
        smartEdits = get(.smartEdits, d.smartEdits)
        contextAware = get(.contextAware, d.contextAware)
        autoLearn = get(.autoLearn, d.autoLearn); onlyMyVoice = get(.onlyMyVoice, d.onlyMyVoice)
        cleanup = get(.cleanup, d.cleanup); rawAudio = get(.rawAudio, d.rawAudio)
        livePreview = get(.livePreview, d.livePreview); overlayPosition = get(.overlayPosition, d.overlayPosition)
        microphones = get(.microphones, d.microphones); keepMicReady = get(.keepMicReady, d.keepMicReady)
        shortcutKey = get(.shortcutKey, d.shortcutKey); shortcutMode = get(.shortcutMode, d.shortcutMode); holdMs = get(.holdMs, d.holdMs)
        translate = get(.translate, d.translate); silenceFilter = get(.silenceFilter, d.silenceFilter)
        removeFillers = get(.removeFillers, d.removeFillers); trailingSpace = get(.trailingSpace, d.trailingSpace); marks = get(.marks, d.marks)
        digits = get(.digits, d.digits); lists = get(.lists, d.lists)
        cleanupInstructions = get(.cleanupInstructions, d.cleanupInstructions); correctionCue = get(.correctionCue, d.correctionCue)
        unloadAfterMinutes = get(.unloadAfterMinutes, d.unloadAfterMinutes); streaming = get(.streaming, d.streaming)
        hardware = get(.hardware, d.hardware); openAtLogin = get(.openAtLogin, d.openAtLogin); updatesItself = get(.updatesItself, d.updatesItself)
        historyLimit = get(.historyLimit, d.historyLimit); imported = get(.imported, d.imported)
        importedWispr = get(.importedWispr, d.importedWispr)
        fullVolume = get(.fullVolume, d.fullVolume); keepRecordings = get(.keepRecordings, d.keepRecordings); recordingsGB = get(.recordingsGB, d.recordingsGB)
    }

    public static let folder: URL = {
        let base = ProcessInfo.processInfo.environment["WHISPER_ULTRA_HOME"].map { URL(fileURLWithPath: $0) }
            ?? Places.home.appendingPathComponent("Library/Application Support/Whisper Ultra")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        if ProcessInfo.processInfo.environment["WHISPER_ULTRA_HOME"] == nil { takeOver(from: base.deletingLastPathComponent().appendingPathComponent("Murmur"), to: base) }
        return base
    }()
    /// Settings, history and recordings from the time this app was called Murmur, copied once. The old folder stays as it is.
    @discardableResult public static func takeOver(from old: URL, to new: URL) -> [String] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: old.appendingPathComponent("settings.json").path), !fm.fileExists(atPath: new.appendingPathComponent("settings.json").path) else { return [] }
        // The settings come last: if anything stops this half way, the next start does the rest.
        return ["Voice", "Recordings", "history.json", "settings.json"].filter { name in
            let from = old.appendingPathComponent(name), to = new.appendingPathComponent(name)
            guard fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) else { return false }
            do { try fm.copyItem(at: from, to: to); return true } catch { Log.write("start: could not take over \(name) (\(error))"); return false }
        }
    }
    static var file: URL { folder.appendingPathComponent("settings.json") }

    public static func load() -> Settings {
        guard let data = try? Data(contentsOf: file) else { var s = Settings(); s.language = firstLanguage(); return s }
        do { return try JSONDecoder().decode(Settings.self, from: data) } catch {
            Log.write("settings: file unreadable, kept a copy and started fresh (\(error))")
            try? FileManager.default.copyItem(at: file, to: folder.appendingPathComponent("settings.unreadable.json"))
            return Settings()
        }
    }
    @discardableResult public func save() -> Bool {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try e.encode(self).write(to: Self.file, options: .atomic); return true } catch {
            Log.write("settings: could not save (\(error))"); return false
        }
    }

    /// Splits what was typed into words: "王小明，陳怡君", "Kubernetes, Ann Lee". Commas of every keyboard count, and between Chinese names a space does too.
    public static func typedWords(_ typed: String) -> [String] {
        let edges = CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: "。"))
        return typed.split { ",，、﹐､;；".contains($0) || $0.isNewline }.flatMap { p -> [String] in
            let parts = p.split(whereSeparator: \.isWhitespace)
            return parts.count > 1 && parts.allSatisfy({ $0.count > 1 && $0.allSatisfy(Chinese.isHan) }) ? parts.map(String.init) : [String(p)]
        }.map { $0.trimmingCharacters(in: edges) }.filter { !$0.isEmpty }
    }

    /// Adds typed words to the dictionary. Hands back the ones that did not go in: too long for one word, or past the limit of 100.
    public mutating func addTyped(_ typed: String) -> (tooLong: [String], noRoom: [String]) {
        var tooLong: [String] = [], noRoom: [String] = []
        for w in Self.typedWords(typed) where !dictionary.contains(where: { $0.id == w.lowercased() }) {
            if w.count > 50 { tooLong.append(w) } else if dictionary.count >= 100 { noRoom.append(w) } else { dictionary.append(.init(term: w)) }
        }
        return (tooLong, noRoom)
    }

    @discardableResult public mutating func mergeDictionary(_ entries: [DictionaryEntry]) -> Int {
        mergeDictionaryDetailed(entries).added
    }

    public mutating func mergeDictionaryDetailed(_ entries: [DictionaryEntry]) -> (added: Int, skippedLimit: Int) {
        var added = 0, skippedLimit = 0
        for w in entries {
            let term = w.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, term.count <= 50 else { continue }
            let cleanAliases = w.aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0.caseInsensitiveCompare(term) != .orderedSame }
            if let i = dictionary.firstIndex(where: { $0.id == term.lowercased() }) {
                var existing = dictionary[i].aliases
                for a in cleanAliases where !existing.contains(where: { $0.caseInsensitiveCompare(a) == .orderedSame }) {
                    if existing.count < 8 { existing.append(a) }
                }
                dictionary[i].aliases = existing
                // "Catsly" says more than "catsly".
                if term != term.lowercased() && dictionary[i].term == dictionary[i].term.lowercased() { dictionary[i].term = term }
            } else if dictionary.count < 100 {
                dictionary.append(.init(term: term, aliases: Array(cleanAliases.prefix(8))))
                added += 1
            } else {
                skippedLimit += 1
            }
        }
        return (added, skippedLimit)
    }

    @discardableResult public mutating func mergeSnippets(_ entries: [SnippetEntry]) -> Int {
        mergeSnippetsDetailed(entries).added
    }

    public mutating func mergeSnippetsDetailed(_ entries: [SnippetEntry]) -> (added: Int, skippedLimit: Int, skippedTooLong: Int) {
        var added = 0, skippedLimit = 0, skippedTooLong = 0
        for s in entries {
            let trig = s.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
            let exp = s.expansion.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trig.isEmpty, !exp.isEmpty else { continue }
            if trig.count > 80 || exp.count > 500 { skippedTooLong += 1; continue }
            if !snippets.contains(where: { $0.id == trig.lowercased() }) {
                if snippets.count < 100 {
                    snippets.append(.init(trigger: trig, expansion: exp))
                    added += 1
                } else {
                    skippedLimit += 1
                }
            }
        }
        return (added, skippedLimit, skippedTooLong)
    }

    /// Takes over words, snippets, and choices from Handy, T3 Code, and Wispr Flow. Read-only; changes nothing there.
    @discardableResult public mutating func importFromOtherApps(home: URL = Places.home) -> Int {
        importFromOtherAppsDetailed(home: home).wordsAdded
    }

    /// Takes over words, snippets, and choices from Handy, T3 Code, and Wispr Flow, returning added and skipped counts.
    public mutating func importFromOtherAppsDetailed(home: URL = Places.home) -> WisprImportResult {
        var words: [DictionaryEntry] = []
        let handy = home.appendingPathComponent("Library/Application Support/com.pais.handy/settings_store.json")
        if let root = (try? JSONSerialization.jsonObject(with: Data(contentsOf: handy))) as? [String: Any] {
            let s = root["settings"] as? [String: Any] ?? root
            words += (s["custom_words"] as? [String] ?? []).map { DictionaryEntry(term: $0) }
            if let v = s["filler_word_removal_enabled"] as? Bool { removeFillers = v }
            if let v = s["append_trailing_space"] as? Bool { trailingSpace = v }
            if let v = s["hold_threshold_ms"] as? Double { holdMs = v }
            if let v = s["autostart_enabled"] as? Bool { openAtLogin = v }
            if let v = s["model_unload_timeout"] as? String, let m = ["never": 0, "min5": 5, "min15": 15, "hour1": 60][v] { unloadAfterMinutes = m }
            if (s["overlay_position"] as? String) == "top" { overlayPosition = .top }
        }
        let t3 = home.appendingPathComponent(".t3/userdata/client-settings.json")
        if let root = (try? JSONSerialization.jsonObject(with: Data(contentsOf: t3))) as? [String: Any] {
            let s = root["settings"] as? [String: Any] ?? root
            for w in s["speechCustomWords"] as? [[String: Any]] ?? [] {
                if let t = w["term"] as? String { words.append(.init(term: t, aliases: w["aliases"] as? [String] ?? [])) }
            }
            if let v = s["speechRemoveFillerWords"] as? Bool { removeFillers = v }
            if let v = s["speechCorrectionWord"] as? String { correctionCue = v }
            if let v = s["speechSilenceFiltering"] as? Bool { silenceFilter = v }
            if let v = s["speechTranslateToEnglish"] as? Bool { translate = v }
            if let v = s["speechLanguage"] as? String, !v.isEmpty { language = Self.cleanLanguage(v) }
            if let v = (s["voiceShortcutMode"] as? String).flatMap(ShortcutMode.init) { shortcutMode = v }
        }
        let base = mergeDictionaryDetailed(words)
        let wispr = importFromWisprFlow(home: home)
        imported = true
        return WisprImportResult(
            status: .ok,
            wordsAdded: base.added + wispr.wordsAdded,
            snippetsAdded: wispr.snippetsAdded,
            wordsSkippedLimit: base.skippedLimit + wispr.wordsSkippedLimit,
            snippetsSkippedLimit: wispr.snippetsSkippedLimit,
            snippetsSkippedTooLong: wispr.snippetsSkippedTooLong
        )
    }

    /// Reads Wispr Flow's SQLite Dictionary table (read-only) to import non-deleted custom terms, auto-learned aliases, and voice snippets.
    @discardableResult public mutating func importFromWisprFlow(home: URL = Places.home) -> WisprImportResult {
        let dbURL = home.appendingPathComponent("Library/Application Support/Wispr Flow/flow.sqlite")
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            importedWispr = true
            return WisprImportResult(status: .notInstalled)
        }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return WisprImportResult(status: .unreadable)
        }
        defer { sqlite3_close(db) }

        let sql = "SELECT phrase, replacement, isSnippet, observedSource FROM Dictionary WHERE COALESCE(isDeleted, 0) = 0;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return WisprImportResult(status: .unreadable) }
        defer { sqlite3_finalize(stmt) }
        importedWispr = true

        func col(_ i: Int32) -> String {
            guard let ptr = sqlite3_column_text(stmt, i) else { return "" }
            return String(cString: ptr).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var dictEntries: [DictionaryEntry] = []
        var snippetEntries: [SnippetEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let phrase = col(0), replacement = col(1)
            let isSnippet = sqlite3_column_int(stmt, 2) != 0
            let observed = col(3)
            guard !phrase.isEmpty else { continue }
            if isSnippet || (!replacement.isEmpty && replacement.caseInsensitiveCompare(phrase) != .orderedSame) {
                guard !replacement.isEmpty else { continue }
                snippetEntries.append(SnippetEntry(trigger: phrase, expansion: replacement))
            } else {
                var aliases: [String] = []
                if !observed.isEmpty, observed.caseInsensitiveCompare(phrase) != .orderedSame {
                    // Never hijack a single common English word (e.g. "Back" -> "tinyBack") as an unconditional alias.
                    let isSingleWord = !observed.contains(where: \.isWhitespace)
                    if !isSingleWord || !EnglishWords.contains(observed) {
                        aliases.append(observed)
                    }
                }
                dictEntries.append(DictionaryEntry(term: phrase, aliases: aliases))
            }
        }
        let d = mergeDictionaryDetailed(dictEntries)
        let sn = mergeSnippetsDetailed(snippetEntries)
        return WisprImportResult(
            status: .ok,
            wordsAdded: d.added,
            snippetsAdded: sn.added,
            wordsSkippedLimit: d.skippedLimit,
            snippetsSkippedLimit: sn.skippedLimit,
            snippetsSkippedTooLong: sn.skippedTooLong
        )
    }

    /// Migrates an older settings file seamlessly when upgrading.
    public mutating func migrateIfNeeded(home: URL = Places.home) -> Bool {
        migrateIfNeededDetailed(home: home).changed
    }

    public mutating func migrateIfNeededDetailed(home: URL = Places.home) -> (changed: Bool, wispr: WisprImportResult?) {
        var changed = false
        var wisprResult: WisprImportResult?
        let norm = Self.cleanLanguage(language)
        if norm != language { language = norm; changed = true }
        if schemaVersion < Self.currentSchemaVersion {
            // Each step only for files from before it: a model that was chosen since then stays chosen.
            if schemaVersion < 2, SpeechModel.cohere2Nano.supports(language: language) { model = .cohere2Nano }
            if schemaVersion < 3, historyLimit == 20 { historyLimit = 200 }
            if schemaVersion < 4, unloadAfterMinutes == 60 { unloadAfterMinutes = 0 }
            schemaVersion = Self.currentSchemaVersion
            changed = true
        }
        if !importedWispr {
            wisprResult = importFromWisprFlow(home: home)
            changed = true
        }
        return (changed, wisprResult)
    }
}

public struct HistoryItem: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID(); public var date = Date(); public var text: String; public var seconds: Double; public var ms: Double
    public var note: String?          // why it was not typed
    public var heard: String?         // what was said, when the text is not that: something was taken back, tidied or translated
    public var meant: String?         // typed by hand under it: what it should have been
    public var learned: [Learning.Learned]?   // what that put into the dictionary; nil = not looked at yet
    public var voice: Bool?           // the recording is kept
    public var fromEdit: Bool?        // `meant` was not typed in the history: the text was changed where it was pasted
    public var others: Double?        // so many seconds were left out, because they did not sound like the owner
    public var said: Date?            // when it began: a recording found later belongs to exactly this one
    public var guest: Bool?          // dictated while "Only my voice" was off: maybe not by the owner, so nothing is learned from it
    public init(text: String, seconds: Double, ms: Double, note: String? = nil, heard: String? = nil) {
        self.text = text; self.seconds = seconds; self.ms = ms; self.note = note; self.heard = heard == text ? nil : heard
    }
}
public enum History {
    static var file: URL { Settings.folder.appendingPathComponent("history.json") }
    public static func load() -> [HistoryItem] {
        guard let d = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([HistoryItem].self, from: d)) ?? []
    }
    private static let queue = DispatchQueue(label: "whisper-ultra.history", qos: .utility)
    /// In the background, one after the other, so that an older list never overwrites a newer one.
    /// `then`, still in the background: whether it is on the disk.
    public static func save(_ items: [HistoryItem], then: (@Sendable (Bool) -> Void)? = nil) { queue.async { let ok = write(items); then?(ok) } }
    public static func flush() { queue.sync {} }
    private static func write(_ items: [HistoryItem]) -> Bool {
        do {
            try JSONEncoder().encode(items).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return true
        } catch { Log.write("history: could not save (\(error))"); return false }
    }
}
