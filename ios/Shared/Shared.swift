import Foundation
import WhisperUltraKit

/// What the app and its keyboard tell each other, in the folder they share.
enum Shared {
    static let folder: URL = {
        let u = Places.home.appendingPathComponent("Library/Application Support/Whisper Ultra", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    private static let store = UserDefaults(suiteName: Places.group)

    /// The keyboard opened with Full Access: only then can it write here.
    static var keyboardSeen: Bool { get { store?.bool(forKey: "keyboardSeen") ?? false } set { store?.set(newValue, forKey: "keyboardSeen") } }
    /// A dictation has worked once.
    static var worked: Bool { get { store?.bool(forKey: "worked") ?? false } set { store?.set(newValue, forKey: "worked") } }
    /// The panel was put away before it could give the keyboard back, so it may come up again by itself.
    static var leftOpen: Bool { get { store?.bool(forKey: "leftOpen") ?? false } set { store?.set(newValue, forKey: "leftOpen") } }
    /// Full stops and commas are typed. A keyboard is not told which app it is in, so it is one choice for all of them.
    /// Until it is made here, the Mac's counts: whoever wants none in chats wants none on a phone.
    static var marks: Bool { get { marks(Settings.load()) } set { store?.set(newValue, forKey: "marks") } }
    private static func marks(_ s: Settings) -> Bool { store?.object(forKey: "marks") as? Bool ?? (s.marks == .everywhere) }
    /// How often in a row the model would not start.
    static var modelFailures: Int { get { store?.integer(forKey: "modelFailures") ?? 0 } set { store?.set(newValue, forKey: "modelFailures") } }
    /// From this many on its files are taken to be damaged. One dictation tries twice.
    static let damaged = 4

    /// When the app stops working. A free Apple account allows 7 days at a time. The Mac writes down the new date when it has renewed it.
    static var worksUntil: Date? {
        let renewed = (try? String(contentsOf: folder.appendingPathComponent("works-until"), encoding: .utf8)).flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return [installedUntil, renewed.map { Date(timeIntervalSince1970: $0) }].compactMap { $0 }.max()
    }
    private static let installedUntil: Date? = {
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u),
              let a = d.range(of: Data("<plist".utf8)), let b = d.range(of: Data("</plist>".utf8)), a.lowerBound < b.upperBound,
              let p = try? PropertyListSerialization.propertyList(from: d[a.lowerBound..<b.upperBound], format: nil) as? [String: Any] else { return nil }
        return p["ExpirationDate"] as? Date
    }()

    /// The settings of the Mac (language, words, replacements) with what differs on a phone.
    static func settings() -> Settings {
        var s = Settings.load()
        s.model = .cohere2Nano
        s.hardware = .auto
        s.shortcutMode = .toggle
        s.keepMicReady = 4              // only when nothing could be typed and the panel is still on the screen, so that "tap to say it again" starts at once
        s.keepRecordings = false
        s.onlyMyVoice = false           // needs more memory than a keyboard gets
        s.streaming = true
        s.cleanup = false
        s.rawAudio = false
        s.marks = marks(s) ? .everywhere : .nowhere
        return s
    }
}

/// The copies of the model that iOS prepares for the app and for the keyboard. After every installation it makes a new one and leaves the old one behind.
enum Prepared {
    private static var folder: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(Bundle.main.bundleIdentifier ?? "-").appendingPathComponent("com.apple.e5rt.e5bundlecache")
    }
    /// For the app, which only gets the model and never runs it.
    static func removeAll() {
        guard let folder, FileManager.default.fileExists(atPath: folder.path) else { return }
        do { try FileManager.default.removeItem(at: folder); Log.write("app: removed its prepared copies of the model") } catch { Log.write("app: the prepared copies stay (\(error))") }
    }
    /// For the keyboard, once its model runs: of copies that are equally big to the byte only the newest is in use.
    /// A half copy is what stays when iOS ends the keyboard while it prepares one.
    static func removeOld(in folder: URL? = folder) {
        let fm = FileManager.default, keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        func inside(_ u: URL) -> [URL] { (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: keys)) ?? [] }
        func changed(_ u: URL) -> Date { (try? u.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantFuture }
        guard let folder else { return }
        var old = [URL](), bytes = 0
        for system in inside(folder) {
            var newest = [Int: (URL, Date)]()
            for copy in inside(system) {
                let half = inside(copy).filter { $0.lastPathComponent.contains(".tmp.") }
                old += half.filter { changed($0).timeIntervalSinceNow < -3600 }
                guard half.isEmpty else { continue }
                var size = 0, date = changed(copy)
                for case let f as URL in fm.enumerator(at: copy, includingPropertiesForKeys: keys) ?? .init() {
                    if let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true { size += v.fileSize ?? 0; date = max(date, v.contentModificationDate ?? date) }
                }
                guard size > 1_000_000 else { continue }        // two different small parts can be equally big
                if let (other, at) = newest[size] {
                    old.append(at < date ? other : copy); bytes += size
                    if at < date { newest[size] = (copy, date) }
                } else { newest[size] = (copy, date) }
            }
        }
        for u in old { try? fm.removeItem(at: u) }
        if !old.isEmpty { Log.write("keyboard: removed \(old.count) old copies of the model, \(bytes / 1_000_000) MB") }
    }
}

/// The last dictations, so that nothing said is ever lost. They stay on this iPhone.
struct Said: Codable, Identifiable, Equatable {
    var id = UUID(), date = Date(), text: String
    var typed: Bool                     // false: it could not be put into the text field
    var unsure: Bool?                   // the model was not sure of it
    var isUnsure: Bool { unsure == true }
    var heard: String?                  // every word of it, when the clean-up left some out
    var oneLine: String?                // the same without line breaks, when it holds a list
    var cleared: Bool?                  // all of it was taken back out loud: kept, but not offered again

    init(_ r: Dictation.Result, typed: Bool, unsure: Bool? = nil, cleared: Bool? = nil, date: Date = Date()) {
        self.date = r.said ?? date; text = r.text; self.typed = typed; self.unsure = unsure; heard = r.heard; oneLine = r.oneLine; self.cleared = cleared
        // The same one again, once its sound could be read as a whole, takes the place of this one.
        if let d = r.said { id = Self.id(d) }
    }
    static func id(_ said: Date) -> UUID {
        var b = UUID(uuidString: "00000000-0000-4000-8000-000000000000")!.uuid, ms = UInt64((said.timeIntervalSince1970 * 1000).rounded()).bigEndian
        withUnsafeMutableBytes(of: &b) { b in withUnsafeBytes(of: &ms) { b.baseAddress!.copyMemory(from: $0.baseAddress!, byteCount: 8) } }
        return UUID(uuid: b)
    }

    static let most = 30
    private static let list = KeptList<Said>(Shared.folder.appendingPathComponent("said.json"), most: most, date: \.date, again: { old, new in new.typed = new.typed || old.typed })
    /// What was said while the speech model did not work, until it does.
    static let sounds = KeptSounds(Shared.folder.appendingPathComponent("Kept sound", isDirectory: true))
    /// Something could not be written: it is gone when iOS ends the keyboard.
    static var isFull: Bool { list.isFull }
    static func all() -> [Said] { list.all() }
    /// False when it could not be written.
    @discardableResult static func add(_ s: Said) -> Bool { list.add(s) }
    /// Also deletes the sound it was read from, once the text is safe.
    @discardableResult static func keep(_ r: Dictation.Result, typed: Bool, unsure: Bool? = nil, cleared: Bool? = nil) -> Bool {
        let safe = add(Said(r, typed: typed, unsure: unsure, cleared: cleared))
        if r.soundIsKept, let d = r.said { if safe { sounds.delete(d) } else { sounds.release(d) } }
        return safe
    }
    static func markTyped(_ id: UUID, _ on: Bool = true) { list.update(id) { $0.typed = on } }
    static func clear() { list.clear(); for s in sounds.all() { sounds.delete(s) } }
}
