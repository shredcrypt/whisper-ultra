import Foundation

/// A short list in a file that the iPhone app and its keyboard both change. Newest first.
/// What cannot be written, because there is no space left, stays in memory and is written with the next change.
public final class KeptList<Item: Codable & Identifiable>: @unchecked Sendable {
    public let file: URL
    private let most: Int, date: (Item) -> Date, again: (Item, inout Item) -> Void
    private let lock = NSLock()
    private var unwritten: [Item] = [], unchanged: [(id: Item.ID, change: (inout Item) -> Void)] = []

    /// `again`: the same one is added once more. It gets the old one and can carry over what still holds.
    public init(_ file: URL, most: Int, date: @escaping (Item) -> Date, again: @escaping (Item, inout Item) -> Void = { _, _ in }) {
        self.file = file; self.most = most; self.date = date; self.again = again
    }

    /// Something is only in memory, because it could not be written.
    public var isFull: Bool { lock.withLock { !unwritten.isEmpty } }
    public func all() -> [Item] { lock.withLock { merged(unwritten, into: changed((try? stored()) ?? [])) } }
    /// False when it could not be written.
    @discardableResult public func add(_ x: Item) -> Bool {
        lock.withLock {
            unwritten = merged([x], into: unwritten)
            return change { $0 }
        }
    }
    @discardableResult public func update(_ id: Item.ID, _ f: @escaping (inout Item) -> Void) -> Bool {
        lock.withLock {
            for i in unwritten.indices where unwritten[i].id == id { f(&unwritten[i]) }
            unchanged.append((id, f))
            return change { $0 }
        }
    }
    @discardableResult public func clear() -> Bool {
        lock.withLock {
            unwritten = []; unchanged = []
            let done = change { _ in [] }
            try? FileManager.default.removeItem(at: aside)
            return done
        }
    }
    private var aside: URL { file.deletingPathExtension().appendingPathExtension("unreadable.json") }

    /// By their dates: a recording that could only be read later goes where it belongs.
    private func merged(_ new: [Item], into old: [Item]) -> [Item] {
        var l = old
        for var x in new.reversed() {
            if let i = l.firstIndex(where: { $0.id == x.id }) { again(l[i], &x); l.remove(at: i) }
            l.insert(x, at: l.firstIndex { date($0) <= date(x) } ?? l.count)
        }
        return Array(l.prefix(most))
    }
    /// With the changes that could not be written yet.
    private func changed(_ l: [Item]) -> [Item] {
        unchanged.isEmpty ? l : l.map { x in var x = x; for u in unchanged where u.id == x.id { u.change(&x) }; return x }
    }
    /// An empty list when there is no file yet. Throws when there is one that cannot be read now, or not at all.
    private func stored() throws -> [Item] {
        do { return try JSONDecoder().decode([Item].self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return [] }
    }
    private func change(_ f: ([Item]) -> [Item]) -> Bool {
        between {
            var l: [Item] = []
            do { l = try stored() } catch {
                // Whatever is in there is not written over.
                let fm = FileManager.default
                Log.write("last dictations: the file could not be read (\((error as NSError).domain) \((error as NSError).code)), putting it aside")
                try? fm.removeItem(at: aside)
                do { try fm.moveItem(at: file, to: aside) } catch { return false }
            }
            do {
                try JSONEncoder().encode(merged(unwritten, into: f(changed(l)))).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                // "Only on this iPhone" also means: in no backup. The file is a new one each time.
                var u = file, v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v)
                unwritten = []; unchanged = []
                return true
            } catch {
                Log.write("last dictations: could not be written (\((error as NSError).domain) \((error as NSError).code))")
                return false
            }
        }
    }
    /// The app and the keyboard take turns. Nobody waits longer than a moment: a change that crosses another one is better than none.
    private func between<T>(_ body: () -> T) -> T {
        let d = open(file.appendingPathExtension("lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard d >= 0 else { return body() }
        defer { close(d) }                               // also lets go of the lock
        for _ in 0..<20 { if flock(d, LOCK_EX | LOCK_NB) == 0 { break }; usleep(2_000) }
        return body()
    }
}

/// The sound of what is not text yet: while the speech model does not work, or in the middle of a long dictation, in case the app is ended.
/// Each is deleted as soon as its text is safe, together they stay small (300 MB are more than two hours), and none gets older than a few days.
public final class KeptSounds: @unchecked Sendable {
    public static let days = 3.0, tries = 3
    public let folder: URL
    private let most: Int, room: Int                    // so many, and so many bytes, besides what is still being said
    private let lock = NSLock(), files = NSLock()       // `files`: one at a time writes, moves or deletes
    private var lastKept = -Double.infinity
    private var busy: Set<Int> = [], over: Set<Int> = [], mine: Set<Int> = []      // `mine`: written by this one
    public init(_ folder: URL, most: Int = 60, room: Int = 300_000_000) { self.folder = folder; self.most = most; self.room = room }

    /// One was kept in the last few seconds.
    public var justKept: Bool { lock.withLock { nowMs() - lastKept < 5000 } }
    private static func ms(_ d: Date) -> Int { Int((d.timeIntervalSince1970 * 1000).rounded()) }

    public struct One: Equatable, Sendable {
        public let url: URL, date: Date, tried: Int
        /// The name holds when it was said, in ms, and how often reading it was begun.
        init?(_ u: URL) {
            let p = u.deletingPathExtension().lastPathComponent.split(separator: "-")
            guard u.pathExtension == "sound", p.count == 2, let ms = Double(p[0]), let n = Int(p[1]) else { return nil }
            url = u; date = Date(timeIntervalSince1970: ms / 1000); tried = n
        }
        static func name(_ d: Date, _ tried: Int) -> String { "\(KeptSounds.ms(d))-\(tried).sound" }
        var ms: Int { KeptSounds.ms(date) }
        /// Reading it was given up.
        public var isGivenUp: Bool { tried >= KeptSounds.tries }
    }
    /// Newest first. Deletes what is too old or too much. One that is still being said takes no place away from the others.
    public func all() -> [One] {
        let fm = FileManager.default, busy = lock.withLock { busy }
        var l: [One] = [], going: [One] = []
        func isGoing(_ o: One) -> Bool {
            if busy.contains(o.ms) { return true }
            // Written to a moment ago: maybe by the keyboard, while the app looks.
            return o.tried == 0 && !lock.withLock({ mine.contains(o.ms) }) && ((try? fm.attributesOfItem(atPath: o.url.path))?[.modificationDate] as? Date).map { abs($0.timeIntervalSinceNow) < 15 } == true
        }
        for u in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            if let o = One(u), abs(o.date.timeIntervalSinceNow) < Self.days * 86_400 { if isGoing(o) { going.append(o) } else { l.append(o) } }
            else if u.pathExtension == "sound" { try? fm.removeItem(at: u) }
            // Left behind when iOS ended the keyboard while it was writing.
            else if u.pathExtension == "half", let d = (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date, abs(d.timeIntervalSinceNow) > 600 { try? fm.removeItem(at: u) }
        }
        l.sort { $0.date > $1.date }
        // The newest one always stays, however long it is.
        var left = room, n = 0
        for o in l { left -= Self.count(o) * 2; if n > 0, n >= most || left < 0 { break }; n += 1 }
        for o in l.dropFirst(n) { try? fm.removeItem(at: o.url) }
        return (going + l.prefix(n)).sorted { $0.date > $1.date }
    }

    /// Two bytes a sample, a second at a time: there is no room in memory for a second copy.
    /// The same date again: it goes on, and only what is new is written. `busy`: somebody is still at it, so nobody else reads it
    /// before `release`. If iOS ends the keyboard until then, the next one reads it.
    @discardableResult public func keep(_ s: SoundBuffer, date: Date = Date(), busy: Bool = false) -> Bool {
        files.lock(); defer { files.unlock() }
        let n = s.count, fm = FileManager.default
        guard n >= 8000, lock.withLock({ over.contains(Self.ms(date)) ? false : { if busy { self.busy.insert(Self.ms(date)) }; mine.insert(Self.ms(date)); return true }() }) else { return false }
        // Not named as a recording before it is whole.
        let u = folder.appendingPathComponent(One.name(date, 0)), half = u.appendingPathExtension("half")
        func write(_ h: FileHandle, from: Int) throws {
            for i in stride(from: from, to: n, by: 16_000) {
                let x = s.copy(i, min(n, i + 16_000), whole: true).map { Int16(max(-1, min(1, $0)) * 32_767) }
                try x.withUnsafeBytes { try h.write(contentsOf: Data($0)) }
            }
        }
        if busy, let there = One(u).map(Self.count), there > 0, there <= n, let h = try? FileHandle(forWritingTo: u) {
            defer { try? h.close() }
            // Whatever does get in is a part of it, up to there.
            do { try h.truncate(atOffset: UInt64(there * 2)); try h.seekToEnd(); try write(h, from: there); return true }
            catch { Log.write("kept: could not go on (\((error as NSError).domain) \((error as NSError).code))"); return false }
        }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for old in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where old.pathExtension == "half" { try? fm.removeItem(at: old) }
            var dir = folder, v = URLResourceValues(); v.isExcludedFromBackup = true; try? dir.setResourceValues(v)
            #if os(macOS)
            // A Mac protects the whole disk, and refuses the other kind while the screen is locked: just when a dictation is cut off.
            try Data().write(to: half)
            #else
            try Data().write(to: half, options: .completeFileProtectionUnlessOpen)
            #endif
            let h = try FileHandle(forWritingTo: half)
            defer { try? h.close() }
            try write(h, from: 0)
            try h.synchronize()
            guard rename(half.path, u.path) == 0 else { throw CocoaError(.fileWriteUnknown) }       // also over a shorter one
            lock.withLock { lastKept = nowMs() }
            Log.write(String(format: "kept: %.1f s of sound until there is a text", Double(n) / 16_000))
            _ = all()
            return true
        } catch {
            try? fm.removeItem(at: half)
            // Nothing of it is there, so nobody may be told that it is kept.
            if !fm.fileExists(atPath: u.path) { lock.withLock { self.busy.remove(Self.ms(date)); mine.remove(Self.ms(date)) } }
            Log.write("kept: the sound could not be written (\((error as NSError).domain) \((error as NSError).code))")
            return false
        }
    }
    /// The next one to read, marked as begun: one that ends the keyboard each time must not do so for ever.
    /// The shortest first, then the oldest: half an hour of talking takes a while to read, and starts over whenever somebody dictates meanwhile.
    public func begin() -> One? {
        files.lock(); defer { files.unlock() }
        let busy = lock.withLock { busy }
        guard let o = all().reversed().filter({ !$0.isGivenUp && !busy.contains($0.ms) }).map({ ($0, Self.count($0)) }).min(by: { $0.1 < $1.1 })?.0 else { return nil }
        return mark(o, o.tried + 1)
    }
    /// Whoever was at it could not turn it into text: now it waits for somebody who can.
    public func release(_ date: Date) {
        lock.withLock { if busy.remove(Self.ms(date)) != nil { lastKept = nowMs() } }
    }
    /// Its text is safe.
    public func delete(_ date: Date) {
        files.lock(); defer { files.unlock() }
        let ms = Self.ms(date)
        lock.withLock { over.insert(ms); busy.remove(ms) }
        for o in all() where o.ms == ms { try? FileManager.default.removeItem(at: o.url) }
    }
    /// Somebody asks for another try.
    public func tryAgain(_ o: One) { files.lock(); defer { files.unlock() }; _ = mark(o, 0) }
    /// Stopped for a new dictation, which is not its fault.
    public func putBack(_ o: One) { files.lock(); defer { files.unlock() }; _ = mark(o, max(0, o.tried - 1)) }
    private func mark(_ o: One, _ tried: Int) -> One? {          // with `files` locked
        let u = folder.appendingPathComponent(One.name(o.date, tried))
        do { try FileManager.default.moveItem(at: o.url, to: u); return One(u) } catch { return nil }
    }
    public func delete(_ o: One) { files.lock(); defer { files.unlock() }; try? FileManager.default.removeItem(at: o.url) }

    /// Samples in a file.
    public static func count(_ o: One) -> Int { ((try? FileManager.default.attributesOfItem(atPath: o.url.path))?[.size] as? Int ?? 0) / 2 }
    public static func read(_ o: One, _ from: Int, _ to: Int) throws -> SoundBuffer {
        let h = try FileHandle(forReadingFrom: o.url), b = SoundBuffer()
        defer { try? h.close() }
        try h.seek(toOffset: UInt64(from * 2))
        var at = from
        while at < to, let d = try h.read(upToCount: min(16_000, to - at) * 2), d.count > 1 {
            b.append(d.withUnsafeBytes { p in (0..<(d.count / 2)).map { Float(p.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) / 32_767 } })
            at += d.count / 2
        }
        return b
    }
    /// Where to end a part of a long one: at the quietest moment in its last 10 s, so that no word is cut in two.
    public static func cut(_ b: SoundBuffer) -> Int {
        let from = max(0, b.count - 160_000), l = Loudness.steps(b.copy(from, b.count)), k = 10
        guard l.count > 2 * k else { return b.count }
        var best = l.count - k, least = Float.infinity
        for i in 0...(l.count - k) { let s = l[i..<(i + k)].reduce(0, +); if s < least { least = s; best = i } }
        return from + (best + k / 2) * 320
    }
}
