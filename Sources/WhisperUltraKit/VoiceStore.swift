import AVFoundation
import Foundation

/// What was heard in one recording, and what was really meant. Lies next to the sound as a small text file.
public struct VoiceNote: Codable, Equatable, Sendable {
    public var id: UUID, date: Date, seconds: Double
    public var text: String                       // what Whisper Ultra wrote
    public var raw: [LiveTranscript.Word]         // what the model heard, before names, numbers and corrections were put in
    public var meant: String?                     // typed by hand under the text in the history
    public var full: String?                      // the whole sentence as it should have been; differs from `meant` when only a part was typed
    public var language: String, model: String
    public var guest: Bool?                       // anybody could dictate: it says nothing about the owner's voice
    public var others: Double?                    // seconds that somebody else spoke
    public init(id: UUID, date: Date, seconds: Double, text: String, raw: [LiveTranscript.Word], meant: String? = nil, full: String? = nil, language: String, model: String) {
        self.id = id; self.date = date; self.seconds = seconds; self.text = text; self.raw = raw
        self.meant = meant; self.full = full; self.language = language; self.model = model
    }
    public var heardWords: [LiveTranscript.Word] {
        raw.isEmpty ? text.split(whereSeparator: \.isWhitespace).map { .init(text: String($0), start: 0, end: 0, confidence: 1) } : raw
    }
}

/// Every dictation as sound (FLAC, loses nothing the model uses, about 1 MB a minute), on this Mac only.
/// All work happens on one background queue, after the text was typed, so it never makes a dictation wait.
public final class VoiceStore: @unchecked Sendable {
    /// `count` has every sound in it, `raw` says how many of them are "Raw audio" files.
    public struct Usage: Equatable, Sendable { public var count = 0, corrected = 0, bytes = 0, raw = 0; public init() {} }
    public enum Outcome: Equatable, Sendable { case saved, failed(String) }

    public let folder: URL
    /// What "Raw audio" pastes, as WAV. Same protection, same limit, same delete buttons.
    public let rawFolder: URL
    public let queue = DispatchQueue(label: "whisper-ultra.voice", qos: .utility)
    private struct Entry { var stem: String, date: Date, bytes: Int, corrected: Bool, sound: Bool }
    private var index: [UUID: Entry]?
    /// Can be replaced by the checks.
    public var freeBytes: (URL) -> Int = { url in
        (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage.map { Int($0) } ?? .max
    }
    public static let shortest = 0.3, leastFree = 2_000_000_000

    public init(folder: URL = Settings.folder.appendingPathComponent("Voice")) { self.folder = folder; rawFolder = folder.deletingLastPathComponent().appendingPathComponent("Recordings") }

    // MARK: Files

    private static let stampFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; return f
    }()
    private func url(_ stem: String, _ ext: String) -> URL { folder.appendingPathComponent(stem + "." + ext) }
    private func size(_ u: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? Int) ?? 0 }
    private func prepare(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }
    /// Read once from the folder, so recordings that were removed in the Finder are simply gone.
    private func entries() -> [UUID: Entry] {
        if let index { return index }
        var all: [UUID: Entry] = [:]
        for u in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where u.pathExtension == "json" {
            guard let n = read(u) else { continue }
            let stem = u.deletingPathExtension().lastPathComponent, s = size(url(stem, "flac"))
            all[n.id] = Entry(stem: stem, date: n.date, bytes: s + size(u), corrected: n.meant != nil, sound: s > 0)
        }
        index = all
        return all
    }
    private func read(_ u: URL) -> VoiceNote? { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(VoiceNote.self, from: $0) } }
    private func write(_ n: VoiceNote, _ stem: String) throws {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .prettyPrinted]
        let u = url(stem, "json")
        try e.encode(n).write(to: u, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path)
    }
    private func encode(_ x: [Float], to u: URL, as kind: AudioFormatID = kAudioFormatFLAC) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(x.count)) else { throw CocoaError(.fileWriteUnknown) }
        b.frameLength = AVAudioFrameCount(x.count)
        x.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        do {
            let f = try AVAudioFile(forWriting: u, settings: [AVFormatIDKey: kind, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
            try f.write(from: b)
        }   // closed here: only then is the file complete
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path)
    }

    // MARK: Saving

    /// Keeps one recording. `done` comes on the store's queue. The oldest ones without a correction make room.
    public func keep(_ note: VoiceNote, sound: @escaping () -> [Float], limit: Int, done: @escaping (Outcome) -> Void) {
        queue.async { [self] in
            guard freeBytes(folder.deletingLastPathComponent()) > Self.leastFree else {
                Log.write("recordings: not saved, less than 2 GB free")
                done(.failed(later("This recording was not saved, because the Mac has less than 2 GB of free space."))); return
            }
            let stem = Self.stampFormat.string(from: note.date) + " " + note.id.uuidString.prefix(8)
            do {
                try prepare(folder)
                var all = entries()
                let x = sound()
                guard !x.isEmpty else { throw CocoaError(.fileWriteUnknown) }
                try encode(x, to: url(stem, "flac"))
                try write(note, stem)
                all[note.id] = Entry(stem: stem, date: note.date, bytes: size(url(stem, "flac")) + size(url(stem, "json")), corrected: note.meant != nil, sound: true)
                index = all
                makeRoom(limit)
                if index?[note.id] == nil {
                    Log.write("recordings: full, every older one has a correction")
                    done(.failed(later("The space for recordings is full of ones you corrected, so this one was not saved. Give it more space in Settings."))); return
                }
                done(.saved)
            } catch {
                Log.write("recordings: could not save (\(error))")
                try? FileManager.default.removeItem(at: url(stem, "flac")); try? FileManager.default.removeItem(at: url(stem, "json"))
                done(.failed(later("This recording could not be saved. Check that the Mac has free space.")))
            }
        }
    }
    private func makeRoom(_ limit: Int, sparing: URL? = nil) {
        guard limit > 0 else { return }
        let all = entries(), raws = rawFiles()
        var total = all.values.reduce(0) { $0 + $1.bytes } + raws.reduce(0) { $0 + $1.bytes }, gone = 0
        guard total > limit else { return }
        var old: [(date: Date, bytes: Int, remove: () -> Void)] = all.filter { !$0.value.corrected }.map { id, e in (e.date, e.bytes, { self.remove(id) }) }
        old += raws.filter { $0.url.lastPathComponent != sparing?.lastPathComponent }.map { r in (r.date, r.bytes, { try? FileManager.default.removeItem(at: r.url) }) }
        for o in old.sorted(by: { $0.date < $1.date }) {
            if total <= limit { break }
            o.remove(); total -= o.bytes; gone += 1
        }
        if gone > 0 { Log.write("recordings: removed the \(gone) oldest without a correction to stay under \(limit / 1_000_000_000) GB") }
    }
    public func trim(to limit: Int) {
        queue.async { [self] in
            // Older versions left these readable for other users of the Mac.
            let raws = rawFiles()
            if !raws.isEmpty { try? prepare(rawFolder) }
            for r in raws { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: r.url.path) }
            makeRoom(limit)
        }
    }

    // MARK: Raw audio

    /// Only files that Whisper Ultra named itself.
    private func rawFiles() -> [(url: URL, date: Date, bytes: Int)] {
        ((try? FileManager.default.contentsOfDirectory(at: rawFolder, includingPropertiesForKeys: nil)) ?? []).compactMap { u in
            guard u.lastPathComponent.range(of: #"^Recording \d{4}-\d\d-\d\d \d\d\.\d\d\.\d\d( \(\d+\))?\.wav$"#, options: .regularExpression) != nil else { return nil }
            let a = try? FileManager.default.attributesOfItem(atPath: u.path)
            return (u, a?[.modificationDate] as? Date ?? .distantPast, a?[.size] as? Int ?? 0)
        }
    }
    /// Writes a sound file that can be pasted. `done` comes on the store's queue.
    public func saveRaw(_ x: [Float], limit: Int, done: @escaping (Result<URL, Error>) -> Void) {
        queue.async { [self] in
            let stem = "Recording \(Self.stampFormat.string(from: Date()))"
            var u = rawFolder.appendingPathComponent(stem + ".wav"), copy = 2
            while FileManager.default.fileExists(atPath: u.path) { u = rawFolder.appendingPathComponent("\(stem) (\(copy)).wav"); copy += 1 }
            do {
                try prepare(rawFolder)
                try encode(x, to: u, as: kAudioFormatLinearPCM)
                makeRoom(limit, sparing: u)
                done(.success(u))
            } catch { try? FileManager.default.removeItem(at: u); done(.failure(error)) }
        }
    }
    private func remove(_ id: UUID) {
        guard let e = index?[id] else { return }
        for ext in ["flac", "json"] { try? FileManager.default.removeItem(at: url(e.stem, ext)) }
        index?[id] = nil
    }

    // MARK: Corrections (call these on `queue`)

    /// Puts down what was meant. A text without a recording gets a note of its own, because the words alone teach something too.
    @discardableResult public func correct(_ fallback: VoiceNote, meant: String?, full: String?) -> VoiceNote? {
        dispatchPrecondition(condition: .onQueue(queue))
        var all = entries()
        let stem = all[fallback.id]?.stem ?? Self.stampFormat.string(from: fallback.date) + " " + fallback.id.uuidString.prefix(8)
        var n = all[fallback.id].flatMap { read(url($0.stem, "json")) } ?? fallback
        n.meant = meant; n.full = full
        if meant == nil, all[fallback.id]?.sound != true { remove(fallback.id); return n }
        do {
            try prepare(folder); try write(n, stem)
            let s = size(url(stem, "flac"))
            all[n.id] = Entry(stem: stem, date: n.date, bytes: s + size(url(stem, "json")), corrected: meant != nil, sound: s > 0)
            index = all
            return n
        } catch { Log.write("recordings: could not save a correction (\(error))"); return nil }
    }
    public func change(_ id: UUID, _ f: (inout VoiceNote) -> Void) {
        guard var n = note(id), let stem = index?[id]?.stem else { return }
        f(&n)
        do { try write(n, stem) } catch { Log.write("recordings: could not change a note (\(error))") }
    }
    public func note(_ id: UUID) -> VoiceNote? {
        dispatchPrecondition(condition: .onQueue(queue))
        return entries()[id].flatMap { read(url($0.stem, "json")) }
    }
    /// The newest ones, at most `count`.
    public func notes(_ count: Int = 1000) -> [VoiceNote] {
        dispatchPrecondition(condition: .onQueue(queue))
        return entries().values.sorted { $0.date > $1.date }.prefix(count).compactMap { read(url($0.stem, "json")) }
    }
    public func soundURL(for id: UUID) -> URL? {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let e = entries()[id] else { return nil }
        let u = url(e.stem, "flac")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    public func fileURL(for id: UUID) -> URL? {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let e = entries()[id] else { return nil }
        for ext in ["flac", "json"] {
            let u = url(e.stem, ext)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }
    public func sound(_ id: UUID) -> [Float]? {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let e = entries()[id], let f = try? AVAudioFile(forReading: url(e.stem, "flac")), f.length > 0,
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil else { return nil }
        return Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
    }

    // MARK: Looking and clearing

    public func delete(_ ids: [UUID], done: @escaping () -> Void = {}) { queue.async { [self] in _ = entries(); ids.forEach(remove); done() } }
    /// Only Whisper Ultra's own files go: anything else somebody put into the folder stays.
    public func deleteAll(done: @escaping () -> Void = {}) { queue.async { [self] in entries().keys.forEach(remove); rawFiles().forEach { try? FileManager.default.removeItem(at: $0.url) }; done() } }
    public func usage(_ done: @escaping (Usage) -> Void) {
        queue.async { [self] in
            var u = Usage()
            for e in entries().values { u.bytes += e.bytes; if e.sound { u.count += 1 }; if e.corrected { u.corrected += 1 } }
            for r in rawFiles() { u.bytes += r.bytes; u.count += 1; u.raw += 1 }
            done(u)
        }
    }

    /// A WAV in memory, for playing: no copy of the voice is left lying around.
    public static func wav(_ x: [Float]) -> Data {
        var d = Data(capacity: 44 + x.count * 2)
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + x.count * 2)); d.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(16_000)); put(UInt32(32_000)); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: Array("data".utf8)); put(UInt32(x.count * 2))
        for v in x { put(Int16(max(-1, min(1, v)) * 32_767)) }
        return d
    }
}
