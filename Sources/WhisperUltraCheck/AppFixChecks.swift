import Foundation
import Synchronization
import WhisperUltraKit

/// A microphone that takes a moment to start, like a real one, and counts.
private final class SlowSource: SoundSource, @unchecked Sendable {
    var onSound: ((UnsafeBufferPointer<Float>, Double) -> Void)?
    let starts = Atomic<Int>(0), on = Atomic<Bool>(false), control = DispatchQueue(label: "check.mic")
    func start(_ wanted: [String], done: @escaping (Result<Double, Error>) -> Void) {
        starts.add(1, ordering: .relaxed)
        nonisolated(unsafe) let done = done
        control.async { [self] in usleep(50_000); on.store(true, ordering: .relaxed); done(.success(50)) }
    }
    func stop() { control.async { [self] in on.store(false, ordering: .relaxed) } }
    func say(_ seconds: Double, loud: Float = 0.1) {
        for _ in 0..<Int(seconds * 100) { let x = (0..<160).map { _ in Float.random(in: -loud...loud) }; x.withUnsafeBufferPointer { onSound?($0, nowMs()) } }
    }
}

/// The sound in pieces, what is kept on the iPhone, and when a recording may begin.
func appFixChecks() -> Int {
    var bad = 0
    func expect(_ ok: Bool, _ what: String, _ more: String = "") { if !ok { bad += 1; print("WRONG  \(what) \(more)") } }
    let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("wu-check-\(UUID().uuidString)", isDirectory: true)
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }

    longLiveChecks { expect($0, $1, $2) }
    // Learning from what somebody changed: a smiley or a dash has no letters to compare.
    for (was, now) in [("Thanks", "Thank you 😊"), ("Thanks", "😊"), ("One and two", "One & two"), ("One two", "One — two"), ("😊", "+"), ("😊", "Thanks"), ("Thanks", "")] {
        let e = Learning.edit(was, now)
        _ = Learning.undoes(e, .init(term: "Thanks", aliases: ["😊"], isNew: false), was, now)
        expect(!Learning.edit(was, now).swaps.contains { $0.meant.contains("😊") }, "learning: a smiley is no word", now)
    }

    // SoundBuffer: the same as one long array, whatever is read.
    let piece = 1 << 16, b = SoundBuffer()
    var plain: [Float] = []
    func same(_ from: Int, _ to: Int) -> Bool {
        let a = max(0, from), e = min(to, plain.count)
        return b.copy(from, to) == (a < e ? Array(plain[a..<e]) : [])
    }
    for n in [1, 159, 160, piece - 320, 1, piece, 3 * piece + 7, 0, 480] {
        let x = (0..<n).map { _ in Float.random(in: -1...1) }
        b.append(x); plain += x
        expect(b.count == plain.count, "sound: count", "\(b.count) \(plain.count)")
    }
    for border in stride(from: 0, through: plain.count, by: piece) {
        for (x, y) in [(-1, 1), (-1, 0), (0, 1), (-400, 400), (-piece, piece), (0, piece), (1, 2 * piece)] { expect(same(border + x, border + y), "sound: read across a border", "\(border) \(x) \(y)") }
    }
    for _ in 0..<200 { let a = Int.random(in: -10...(plain.count + 10)), e = a + Int.random(in: -10...(2 * piece)); expect(same(a, e), "sound: read", "\(a) \(e)") }
    expect(same(0, plain.count) && same(0, .max), "sound: all of it")
    expect(b.steps(to: plain.count) == stride(from: 0, to: plain.count, by: 32_000).flatMap { Loudness.steps(Array(plain[$0..<min($0 + 32_000, plain.count)])) }, "sound: loudness")
    b.muted = [(piece - 1000)..<(piece + 1000)]
    let quiet = b.copy(piece - 2000, piece + 2000)
    expect(quiet[1200..<2800].allSatisfy { $0 == 0 } && Array(quiet[..<1000]) == Array(plain[(piece - 2000)..<(piece - 1000)]), "sound: silenced across a border")
    expect(b.copy(piece - 2000, piece + 2000, whole: true) == Array(plain[(piece - 2000)..<(piece + 2000)]), "sound: the recording keeps it")
    b.muted = []
    for at in [plain.count - 5, 4 * piece + 1, 4 * piece, 4 * piece - 1, 2 * piece, 10, 0, 99] {
        let x = (0..<Int.random(in: 0...(piece + 9))).map { _ in Float.random(in: -1...1) }, from = min(at, plain.count)
        b.replace(from: at, x); plain.replaceSubrange(from..., with: x)
        expect(b.count == plain.count && same(0, plain.count), "sound: written anew from \(at)", "\(b.count) \(plain.count)")
        b.append(x); plain += x; expect(same(0, plain.count), "sound: and it goes on after \(at)")
    }
    // 10 minutes, written like a microphone does and read like the previews do.
    func time(_ f: () -> Void) -> Double { let t = nowMs(); f(); return nowMs() - t }
    let block = [Float](repeating: 0.1, count: 160), long = SoundBuffer()
    var one: [Float] = [], sum = 0
    let write = time { for _ in 0..<60_000 { long.append(block) } }, writeOne = time { for _ in 0..<60_000 { one.append(contentsOf: block) } }
    let read = time { for i in 0..<300 { sum += long.copy(i * 20_000, i * 20_000 + 480_000).count } }, readOne = time { for i in 0..<300 { sum += Array(one[(i * 20_000)..<min(one.count, i * 20_000 + 480_000)]).count } }
    print(String(format: "sound: 10 min written in %.0f ms (one array %.0f), 300 × 30 s read in %.0f ms (one array %.0f)", write, writeOne, read, readOne))
    expect(write < writeOne + 300 && read < readOne * 3 + 200, "sound: slower than before", "\(sum)")

    // The last dictations.
    struct Item: Codable, Identifiable, Equatable { var id = UUID(), date: Date, text: String }
    func item(_ text: String, _ at: Double) -> Item { Item(date: Date(timeIntervalSince1970: at), text: text) }
    func list(_ u: URL, most: Int = 3) -> KeptList<Item> { KeptList(u, most: most) { $0.date } }
    let file = dir.appendingPathComponent("said.json"), l = list(file)
    expect(l.all().isEmpty && !l.isFull, "list: empty at first")
    let second = item("second", 20)
    expect(l.add(item("first", 10)) && l.add(second) && l.add(item("fourth", 40)) && l.add(item("third", 30)), "list: written")
    expect(list(file).all().map(\.text) == ["fourth", "third", "second"], "list: newest first, only the last few", "\(l.all().map(\.text))")
    expect(l.update(second.id) { $0.text = "changed" } && list(file).all().last?.text == "changed", "list: changed")
    try? Data("[{ broken".utf8).write(to: file)
    expect(l.add(item("after", 50)) && list(file).all().map(\.text) == ["after"], "list: a damaged file does not stop it", "\(l.all().map(\.text))")
    let aside = dir.appendingPathComponent("said.unreadable.json")
    expect((try? String(contentsOf: aside, encoding: .utf8)) == "[{ broken", "list: and is not written over")
    expect(l.clear() && list(file).all().isEmpty && !fm.fileExists(atPath: aside.path), "list: delete really deletes everything")
    // A folder that is missing stands for a full iPhone: nothing can be written.
    let later = dir.appendingPathComponent("full", isDirectory: true), f = list(later.appendingPathComponent("said.json"))
    expect(!f.add(item("kept", 10)) && f.isFull && f.all().map(\.text) == ["kept"], "list: no space left, it stays in memory")
    try? fm.createDirectory(at: later, withIntermediateDirectories: true)
    expect(f.add(item("next", 20)) && !f.isFull && list(f.file).all().map(\.text) == ["next", "kept"], "list: written as soon as there is space", "\(f.all().map(\.text))")
    // The app and the keyboard at the same time.
    let both = dir.appendingPathComponent("both.json"), sides = [list(both, most: 100), list(both, most: 100)]
    DispatchQueue.concurrentPerform(iterations: 2) { i in for k in 0..<10 { sides[i].add(item("\(i) \(k)", Double(k))); usleep(2_000) } }
    expect(list(both, most: 100).all().count == 20, "list: two at once lose nothing", "\(list(both, most: 100).all().count)")

    // Recordings the model could not read.
    let kept = KeptSounds(dir.appendingPathComponent("Kept sound", isDirectory: true), most: 3), sound = SoundBuffer()
    let wave = (0..<(piece + 5000)).map { Float(sin(Double($0) * 0.05)) * 0.5 }
    sound.append(wave); sound.muted = [0..<4000]
    func close(_ a: [Float], _ e: ArraySlice<Float>) -> Bool { a.count == e.count && zip(a, e).allSatisfy { abs($0 - $1) < 1e-4 } }
    expect(kept.all().isEmpty && kept.begin() == nil && !kept.justKept, "kept: none at first")
    let short = SoundBuffer(); short.append([Float](repeating: 0.1, count: 7999)); expect(!kept.keep(short) && kept.all().isEmpty, "kept: not when nothing can have been said")
    expect(kept.keep(sound, date: Date(timeIntervalSinceNow: -50)) && kept.justKept, "kept: written")
    if let o = kept.all().first {
        expect(KeptSounds.count(o) == wave.count, "kept: all of it", "\(KeptSounds.count(o))")
        expect((try? KeptSounds.read(o, 0, wave.count)).map { close($0.copy(0, .max), wave[...]) } == true, "kept: the same sound, also what was silenced")
        expect((try? KeptSounds.read(o, 15_990, 40_001)).map { close($0.copy(0, .max), wave[15_990..<40_001]) } == true, "kept: a part of it")
    } else { expect(false, "kept: it is there") }
    let part = SoundBuffer(); part.append([Float](wave[..<8000]))
    kept.keep(part, date: Date(timeIntervalSinceNow: -4 * 86_400)); expect(kept.all().count == 1, "kept: not for longer than a few days")
    for s in [40.0, 30, 20] { kept.keep(part, date: Date(timeIntervalSinceNow: -s)) }
    let names = (try? fm.contentsOfDirectory(atPath: kept.folder.path)) ?? []
    expect(kept.all().count == 3 && names.count == 3 && kept.all().allSatisfy { KeptSounds.count($0) == 8000 }, "kept: at most a few, the oldest goes", "\(names)")
    if let o = kept.begin() {
        expect(o.tried == 1 && kept.all().last?.url.lastPathComponent == o.url.lastPathComponent, "kept: the oldest first, marked as begun")
        kept.putBack(o); expect(kept.all().last?.tried == 0, "kept: stopped for a new dictation, which does not count")
    } else { expect(false, "kept: one to read") }
    for _ in 0..<9 { expect(kept.begin() != nil, "kept: three tries each") }
    expect(kept.begin() == nil && kept.all().count == 3, "kept: then it is left alone")
    for o in kept.all() { kept.delete(o) }
    let half = kept.folder.appendingPathComponent("1-0.sound.half"); fm.createFile(atPath: half.path, contents: Data([1, 2]))
    _ = kept.all(); expect(fm.fileExists(atPath: half.path), "kept: one being written is left alone")
    try? fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -700)], ofItemAtPath: half.path)
    _ = kept.all(); expect(((try? fm.contentsOfDirectory(atPath: kept.folder.path)) ?? ["?"]).isEmpty, "kept: one that was never finished goes")
    let pause = SoundBuffer(); pause.append((0..<320_000).map { (240_000..<248_000).contains($0) ? 0 : Float.random(in: -0.2...0.2) })
    let cut = KeptSounds.cut(pause); expect((240_000..<248_000).contains(cut), "kept: a long one is cut in a pause", "\(cut)")

    // A day without the model: everything is still there, up to a size.
    let day = KeptSounds(dir.appendingPathComponent("Day", isDirectory: true)); for i in 1...12 { day.keep(part, date: Date(timeIntervalSinceNow: -Double(i) * 60)) }
    expect(day.all().count == 12, "kept: a dozen, not only the last few", "\(day.all().count)")
    for o in day.all() { try? fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: o.url.path) }
    let tight = KeptSounds(day.folder, room: 5 * 16_000); expect(tight.all().count == 5 && KeptSounds(day.folder, room: 1).all().count == 1, "kept: the newest that fit, and always the last one", "\(tight.all().count)")
    // No room on the disk: it isn't there, so it isn't said to be there.
    let shut = dir.appendingPathComponent("Shut", isDirectory: true); try? fm.createDirectory(at: shut, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
    let mixed = KeptSounds(dir.appendingPathComponent("Mixed", isDirectory: true)), lasting = SoundBuffer(); lasting.append([Float](repeating: 0.1, count: 64_000))
    mixed.keep(lasting, date: Date(timeIntervalSinceNow: -600)); mixed.keep(part, date: Date(timeIntervalSinceNow: -60))
    expect(mixed.begin().map(KeptSounds.count) == part.count, "kept: a short one does not wait for a long one")
    let none = KeptSounds(shut), when = Date(); expect(!none.keep(part, date: when, busy: true), "kept: not where nothing can be written"); none.release(when)
    expect(!none.justKept, "kept: and nobody says that it was")
    try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shut.path); expect(none.keep(part, date: when, busy: true), "kept: once there is room again it is"); none.release(when); expect(none.justKept, "kept: and then it is said")

    // Written while somebody still talks, because the model is not in memory yet.
    let date = Date(timeIntervalSinceNow: -5), grows = SoundBuffer(); grows.append([Float](wave[..<9000]))
    expect(kept.keep(grows, date: date, busy: true) && kept.all().count == 1 && kept.begin() == nil, "kept: nobody else reads one that is still going on")
    expect(KeptSounds(kept.folder).begin() != nil, "kept: but the next keyboard does, when iOS ended this one"); for o in kept.all() { kept.putBack(o) }
    grows.append([Float](wave[..<9000]))
    expect(kept.keep(grows, date: date, busy: true) && kept.all().map(KeptSounds.count) == [18_000], "kept: the longer one takes its place", "\(kept.all().map(KeptSounds.count))")
    if let o = kept.all().first {
        func number() -> Int? { (try? fm.attributesOfItem(atPath: o.url.path))?[.systemFileNumber] as? Int }
        let file = number(), from = grows.count; grows.append([Float](wave[..<20_000]))
        expect(kept.keep(grows, date: date, busy: true) && number() == file, "kept: a long one is only added to")
        expect((try? KeptSounds.read(o, 0, grows.count)).map { close($0.copy(0, .max), grows.copy(0, .max)[...]) } == true, "kept: and it is still all of it")
        // Ended in the middle of writing: the part that got in is sound, and the next piece goes behind it.
        if let h = try? FileHandle(forWritingTo: o.url) { try? h.truncate(atOffset: UInt64(from * 2 + 1)); try? h.close() }
        expect(kept.keep(grows, date: date, busy: true) && (try? KeptSounds.read(o, 0, grows.count)).map { close($0.copy(0, .max), grows.copy(0, .max)[...]) } == true, "kept: half a sample is written again")
    }
    let others = [9.0, 8, 7].map { Date(timeIntervalSinceNow: -$0 * 60) }; for d in others { kept.keep(part, date: d) }
    expect(kept.all().count == 4, "kept: one still being said takes no place away", "\(kept.all().count)"); for d in others { kept.delete(d) }
    kept.release(date); if let o = kept.begin() { expect(o.tried == 1, "kept: given free, it is read"); _ = kept.putBack(o) } else { expect(false, "kept: given free") }
    kept.delete(date); expect(kept.all().isEmpty && !kept.keep(grows, date: date) && kept.all().isEmpty, "kept: once its text is safe it goes, and does not come back")
    kept.keep(grows, date: Date(timeIntervalSinceNow: -3)); for _ in 0..<3 { _ = kept.begin() }
    expect(kept.all().first?.isGivenUp == true, "kept: given up"); if let o = kept.all().first { kept.tryAgain(o) }
    expect(kept.begin()?.tried == 1, "kept: tried again when somebody asks"); for o in kept.all() { kept.delete(o) }

    // The same one twice, and a change that cannot be written.
    let whole = KeptList<Item>(dir.appendingPathComponent("whole.json"), most: 9, date: \.date, again: { old, new in new.text += " (was \(old.text))" })
    let x = item("half", 5); var y = x; y.text = "all"; whole.add(x); whole.add(item("later", 9)); whole.add(y)
    expect(whole.all().map(\.text) == ["later", "all (was half)"], "list: the whole text takes the place of the half one", "\(whole.all().map(\.text))")
    let gone = dir.appendingPathComponent("gone", isDirectory: true), g = list(gone.appendingPathComponent("said.json")), z = item("typed", 5)
    try? fm.createDirectory(at: gone, withIntermediateDirectories: true); g.add(z)
    try? fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: gone.path)
    expect(!g.update(z.id) { $0.text = "typed already" } && g.all().map(\.text) == ["typed already"], "list: a change without space is not forgotten", "\(g.all().map(\.text))")
    try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: gone.path)
    g.add(item("next", 6)); expect(list(g.file).all().map(\.text) == ["next", "typed already"], "list: and is written later", "\(list(g.file).all().map(\.text))")

    // A dictation while the model is not there: its sound is safe before anything else happens.
    var phone = Settings(); phone.smartEdits = false; phone.lists = false; phone.onlyMyVoice = false; phone.shortcutMode = .toggle; phone.keepMicReady = 20; phone.keepRecordings = false
    if let none = [SpeechModel.v3, .unified, .cohere2Nano].first(where: { !SpeechEngine.isDownloaded($0) }) { phone.model = none }
    let quick = SlowSource(), away = Dictation(engine: SpeechEngine(), mic: quick, settings: phone), saved = KeptSounds(dir.appendingPathComponent("Saved", isDirectory: true))
    let ends = Mutex<[String]>([]), noModel = !SpeechEngine.isDownloaded(phone.model)
    away.keepSound = saved
    away.onEvent = { e, _ in switch e { case .problem: ends.withLock { $0.append("problem, \(saved.all().count) kept") }; case .finished: ends.withLock { $0.append("text") }; default: break } }
    away.engineIsBusy(for: 0.6)                                 // as when iOS prepares the model for the first time
    away.keyDown(nowMs()); let up = nowMs() + 3000; while nowMs() < up, !quick.on.load(ordering: .relaxed) { usleep(5_000) }
    quick.say(1); away.finishNow(); usleep(200_000)
    expect(saved.all().map(KeptSounds.count) == [16_000] && ends.withLock { $0.isEmpty } && saved.begin() == nil, "put away while the model starts: the sound is safe at once", "\(saved.all()) \(ends.withLock { $0 })")
    usleep(900_000)
    if noModel { expect(ends.withLock { $0 } == ["problem, 1 kept"] && saved.begin() != nil, "and when it does not start, the next one reads it", "\(ends.withLock { $0 })") }

    // Hardly anything at first, then more: it is safe a moment later, not only at the next look three seconds on.
    do {
        let s = SlowSource(), d = Dictation(engine: SpeechEngine(), mic: s, settings: phone), slow = KeptSounds(dir.appendingPathComponent("Slow", isDirectory: true)); d.keepSound = slow
        d.engineIsBusy(for: 5.5)                                // the model is still on its way
        d.keyDown(nowMs()); let up = nowMs() + 3000; while nowMs() < up, !s.on.load(ordering: .relaxed) { usleep(5_000) }
        s.say(1); usleep(3_300_000); expect(slow.all().isEmpty, "too little to keep yet"); for _ in 0..<7 { s.say(0.3); usleep(100_000) }; d.keptNow()
        expect(slow.all().map(KeptSounds.count).first ?? 0 > 32_000, "kept as soon as there is enough", "\(slow.all())"); d.cancel()
    }

    // Taken back by hand: nothing of it stays. Told to quit in the middle: it does.
    for quits in [false, true] {
        let s = SlowSource(), d = Dictation(engine: SpeechEngine(), mic: s, settings: phone), left = KeptSounds(dir.appendingPathComponent("Left \(quits)", isDirectory: true)); d.keepSound = left
        d.engineIsBusy(for: 0.5)
        d.keyDown(nowMs()); let up = nowMs() + 3000; while nowMs() < up, !s.on.load(ordering: .relaxed) { usleep(5_000) }
        s.say(3); usleep(50_000)
        if quits { d.keepUnfinished(); d.keptNow(); expect(left.all().map(KeptSounds.count) == [48_000], "quitting in the middle: all of it is safe", "\(left.all())") }
        else { d.keepUnfinished(); d.keptNow(); d.cancel(); d.keptNow(); usleep(50_000); d.keptNow(); expect(left.all().isEmpty, "cancelled: its sound goes, too", "\(left.all())") }
        d.cancel()
    }
    // "Always ready": off while nobody is there, on again afterwards.
    do {
        var set = phone; set.keepMicReady = -1; let s = SlowSource(), d = Dictation(engine: SpeechEngine(), mic: s, settings: set)
        func on(_ e: Bool, _ what: String) { let up = nowMs() + 3000; while nowMs() < up, s.on.load(ordering: .relaxed) != e { usleep(5_000) }; usleep(150_000); expect(s.on.load(ordering: .relaxed) == e, what) }
        d.keepWarmIfNeeded(); on(true, "always ready: on")
        d.finishNow(); on(false, "always ready: off when the screen is locked"); usleep(1_300_000); on(false, "and it stays off")
        d.keepWarmIfNeeded(); on(false, "always ready: also when the microphones change meanwhile")
        d.back(); on(true, "always ready: on again when somebody is back")
        d.finishNow()
    }

    // Memory, and the model's files.
    expect(SpeechEngine.hasRoom(for: 435_000_000, free: nil) && SpeechEngine.hasRoom(for: 435_000_000, free: 700_000_000) && !SpeechEngine.hasRoom(for: 435_000_000, free: 500_000_000) && !SpeechEngine.hasRoom(for: 0, free: 500_000_000), "model: a fresh copy only where both fit")
    expect(!SpeechEngine.hasRoom(for: 100_000_000, free: 8_000_000_000, model: .cohere2) && SpeechEngine.hasRoom(for: 100_000_000, free: 8_500_000_000, model: .cohere2), "model: cohere2 disk room check accounts for 4.3 GB fresh copy + ANE cache/swap headroom")
    expect(SpeechEngine.heavy(for: .cohere2) > SpeechEngine.heavy(for: .cohere2Nano) && SpeechEngine.heavy(for: .cohere2) < 4300 && SpeechEngine.folder(.cohere2) != SpeechEngine.folder(.cohere2Nano), "model: cohere2 has its own folder and catches disk-full RAM fallback")
    expect(!SpeechEngine.supportsStreaming(for: .cohere2) && SpeechEngine.supportsStreaming(for: .cohere2Nano) && SpeechEngine.supportsStreaming(for: .v3), "model: full cohere2 disables live streaming previews to avoid queueing 30s passes")
    expect(SpeechEngine.streamingInterval(for: .cohere2) == nil && SpeechEngine.streamingInterval(for: .cohere2Nano) == 340 && SpeechEngine.streamingInterval(for: .v3) == 260, "model: streaming intervals per model")
    expect(!SpeechEngine.shouldAttemptANE(retryANE: false, isResting: true) && SpeechEngine.shouldAttemptANE(retryANE: true, isResting: true) && SpeechEngine.shouldAttemptANE(retryANE: false, isResting: false), "model: cohere2 respects ANE rest window unless explicitly retrying")
    do {
        let suiteName = "whisper-ultra-ane-check-\(UUID().uuidString)"
        let aneStore = UserDefaults(suiteName: suiteName)!
        defer { aneStore.removePersistentDomain(forName: suiteName) }
        NeuralEngine.proven(.cohere2Nano, in: aneStore)
        NeuralEngine.beginAttempt(for: .cohere2, in: aneStore)
        expect(NeuralEngine.isResting(for: .cohere2, in: aneStore) && !NeuralEngine.isResting(for: .cohere2Nano, in: aneStore) && NeuralEngine.isProven(.cohere2Nano, in: aneStore), "model: cohere2 ANE rest/attempt does not downgrade cohere2Nano")
        NeuralEngine.proven(.cohere2, in: aneStore)
        expect(!NeuralEngine.isResting(for: .cohere2, in: aneStore) && NeuralEngine.isProven(.cohere2, in: aneStore), "model: cohere2 ANE proven clears its own rest marker")
    }
    let c2Dir = dir.appendingPathComponent("Cohere2Check", isDirectory: true)
    try? fm.createDirectory(at: c2Dir, withIntermediateDirectories: true)
    expect(!SpeechEngine.isModelComplete(at: c2Dir, model: .cohere2), "model: empty cohere2 folder is not treated as downloaded")
    for b in ["cohere_encoder_v3.mlmodelc", "cohere_decoder_cache_external_v5.mlmodelc", "cohere_cross_kv.mlmodelc"] {
        try? fm.createDirectory(at: c2Dir.appendingPathComponent(b, isDirectory: true), withIntermediateDirectories: true)
        fm.createFile(atPath: c2Dir.appendingPathComponent(b).appendingPathComponent("other.tmp").path, contents: Data([1]))
    }
    fm.createFile(atPath: c2Dir.appendingPathComponent("vocab.json").path, contents: Data())
    expect(!SpeechEngine.isModelComplete(at: c2Dir, model: .cohere2), "model: bundles missing coremldata.bin and 0-byte vocab.json fail cohere2 completeness check")
    for b in ["cohere_encoder_v3.mlmodelc", "cohere_decoder_cache_external_v5.mlmodelc", "cohere_cross_kv.mlmodelc"] {
        fm.createFile(atPath: c2Dir.appendingPathComponent(b).appendingPathComponent("coremldata.bin").path, contents: Data([1]))
    }
    fm.createFile(atPath: c2Dir.appendingPathComponent("vocab.json").path, contents: Data("{}".utf8))
    let encWeights = c2Dir.appendingPathComponent("cohere_encoder_v3.mlmodelc/weights", isDirectory: true)
    try? fm.createDirectory(at: encWeights, withIntermediateDirectories: true)
    fm.createFile(atPath: encWeights.appendingPathComponent("weight.bin").path, contents: Data())
    expect(!SpeechEngine.isModelComplete(at: c2Dir, model: .cohere2), "model: 0-byte weight.bin inside weights directory fails cohere2 completeness check")
    fm.createFile(atPath: encWeights.appendingPathComponent("weight.bin").path, contents: Data([1]))
    expect(SpeechEngine.isModelComplete(at: c2Dir, model: .cohere2), "model: non-empty coremldata.bin, weight.bin, and vocab.json pass cohere2 completeness check")
    do {
        var cs = Settings(); cs.model = .cohere2; cs.language = "auto"; cs.languages = ["en", "zh"]
        let encoded = try JSONEncoder().encode(cs), decoded = try JSONDecoder().decode(Settings.self, from: encoded)
        expect(decoded.model == .cohere2 && decoded.model.isCohere && decoded.model.supports(language: "en") && decoded.model.supports(language: "zh-Hant") && decoded.among == ["en", "zh"], "model: cohere2 settings round-trip and language support")
    } catch { expect(false, "model: cohere2 settings round-trip", "\(error)") }
    let rest = dir.appendingPathComponent("Fresh", isDirectory: true); try? fm.createDirectory(at: rest, withIntermediateDirectories: true); fm.createFile(atPath: rest.appendingPathComponent("a.partial").path, contents: Data([1]))
    SpeechEngine.removeFresh(rest); expect(fm.fileExists(atPath: rest.path), "model: a download that is still going on stays")
    for p in ["a.partial", ""] { try? fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -7200)], ofItemAtPath: rest.appendingPathComponent(p).path) }
    SpeechEngine.removeFresh(rest); expect(!fm.fileExists(atPath: rest.path), "model: one that never finished goes")
    expect(Dictation.isFull(seconds: 300, left: 20 << 20) && !Dictation.isFull(seconds: 300, left: 40 << 20) && !Dictation.isFull(seconds: 30, left: 20 << 20) && !Dictation.isFull(seconds: 300, left: 0), "memory: when a long one ends")
    let mark = dir.appendingPathComponent("copied"); expect(!SpeechEngine.isHalfCopied(mark), "model: nobody copied it")
    try? "no\n".write(to: mark, atomically: true, encoding: .utf8); expect(SpeechEngine.isHalfCopied(mark), "model: half copied")
    try? "yes\n".write(to: mark, atomically: true, encoding: .utf8); expect(!SpeechEngine.isHalfCopied(mark), "model: all copied")
    let old = dir.appendingPathComponent("m/old", isDirectory: true)
    for (i, text) in ["one", "two"].enumerated() {
        let new = dir.appendingPathComponent("new", isDirectory: true)
        try? fm.createDirectory(at: new, withIntermediateDirectories: true); try? text.write(to: new.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        do { try SpeechEngine.put(new, inPlaceOf: old) } catch { expect(false, "model: put in place", "\(error)") }
        expect((try? String(contentsOf: old.appendingPathComponent("a"), encoding: .utf8)) == text && !fm.fileExists(atPath: new.path), i == 0 ? "model: the first one" : "model: a fresh one in place of the old")
    }

    // When a recording may begin, and that it really ends. No speech model: only the sound is asked for.
    var set = Settings(); set.rawAudio = true; set.smartEdits = false; set.lists = false; set.onlyMyVoice = false; set.shortcutMode = .toggle; set.keepMicReady = 20
    let mic = SlowSource(), d = Dictation(engine: SpeechEngine(), mic: mic, settings: set)
    let texts = Mutex<[Dictation.Result]>([])
    d.onEvent = { e, _ in if case .finished(let r) = e { texts.withLock { $0.append(r) } } }
    func until(_ ok: () -> Bool) -> Bool { let end = nowMs() + 3000; while nowMs() < end { if ok() { return true }; usleep(5_000) }; return ok() }
    func starts() -> Int { mic.starts.load(ordering: .relaxed) }
    func isOn() -> Bool { mic.on.load(ordering: .relaxed) }
    d.stop(nowMs()); usleep(50_000); expect(starts() == 0, "stop: never begins a recording")
    d.keyDown(nowMs()); expect(until { isOn() } && starts() == 1, "key: begins one")
    mic.say(0.5); d.stop(nowMs()); d.stop(nowMs())
    expect(until { texts.withLock { $0.count } == 1 } && starts() == 1, "stop: ends it, and a second tap does nothing", "\(starts())")
    // A double tap is one tap, at the start and at the end.
    do {
        let mic = SlowSource(), d = Dictation(engine: SpeechEngine(), mic: mic, settings: { var s = set; s.shortcutMode = .auto; return s }())
        let n = Atomic<Int>(0); d.onEvent = { e, _ in if case .started = e { n.add(1, ordering: .relaxed) } }
        func tap(_ t: Double) { d.keyDown(t); d.keyUp(t + 80) }
        func count() -> Int { n.load(ordering: .relaxed) }
        var t = nowMs(); tap(t); tap(t + 220); usleep(600_000)
        expect(count() == 1 && mic.on.load(ordering: .relaxed), "double tap: begins one, and it goes on", "\(count())")
        mic.say(0.5); t = nowMs(); tap(t); tap(t + 220); usleep(400_000); mic.say(0.1, loud: 1e-4); usleep(300_000)     // a microphone goes on after the last word
        expect(count() == 1 && !d.isActive.load(ordering: .relaxed), "double tap: ends it, and no new one begins", "\(count())")
        t = nowMs(); tap(t); usleep(500_000); mic.say(0.5); t = nowMs(); tap(t); d.keyDown(t + 220); usleep(400_000); mic.say(0.1, loud: 1e-4); usleep(50_000)
        expect(count() == 3 && d.isActive.load(ordering: .relaxed), "tapped to end and held right after: a new one", "\(count())"); d.cancel(); d.keyUp(nowMs()); usleep(100_000)
    }
    d.keyDown(nowMs()); expect(until { starts() == 2 }, "key: the next one"); mic.say(0.5); d.microphoneLost("Check")
    d.keyDown(nowMs() + 100); expect(until { texts.withLock { $0.count } == 2 }, "microphone lost: what was said is used"); usleep(50_000)
    expect(starts() == 2, "microphone lost: the press meant to end it begins none", "\(starts())")
    d.keyDown(nowMs() + 1000); expect(until { starts() == 3 }, "microphone lost: a later press does")
    _ = until { isOn() }; mic.say(0.5); let locked = nowMs(); d.finishNow(locked)
    expect(until { texts.withLock { $0.count } == 3 } && texts.withLock { $0.last?.releasedAt } == locked, "screen locked: what was said is used")
    expect(until { !isOn() }, "screen locked: the microphone goes off at once")
    // Locked while the microphone is still being turned on.
    d.keyDown(nowMs() - 200); _ = until { starts() == 4 }; d.finishNow(); usleep(200_000)
    expect(!isOn() && !d.isActive.load(ordering: .relaxed), "screen locked: also one that was only just starting")
    return bad
}

/// The live text of a long dictation is worked out piece by piece.
func longLiveChecks(_ expect: (Bool, String, String) -> Void) {
    func own() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }      // its own work: other checks run at the same time
    let pol = Polish(settings: .init()), line = "Um, so the the plan is ready. We meet on Tuesday, no, Thursday at noon. Bring the slides, uh, and the notes.".split(separator: " ")
    var all: [LiveTranscript.Word] = [], live = LongLive(), slow = 0.0, usual = 0.0, right = true, other = "", i = 0
    while all.count < 2000 {
        for w in line { all.append(.init(text: String(w), start: Double(i), end: Double(i) + 0.4, confidence: 1)); i += 1 }
        let t = own(), s = live.shown(all, pol); if all.count > 400 { slow = max(slow, own() - t) } else { usual = max(usual, own() - t) }
        if all.count % 220 < line.count, right, Polish.text(s) != Polish.text(pol.run(all)) {
            right = false
            let k = zip(s, pol.run(all)).enumerated().first { $0.element.0.text != $0.element.1.text }?.offset ?? 0
            other = "\(all.count): " + Polish.text(Array(s[max(0, k - 8)..<min(s.count, k + 10)])) + " | " + Polish.text(Array(pol.run(all).dropFirst(max(0, k - 8)).prefix(18)))
        }
    }
    expect(right, "live text: the same in a long dictation", other); expect(slow < usual * 4 + 100, "live text: a long one does not get slower", String(format: "%.0f ms", slow))
    all[3].text = "budget"; expect(Polish.text(live.shown(all, pol)) == Polish.text(pol.run(all)), "live text: a change at the beginning is seen", "")
    // Every slip in a long dictation is put right, the last like the first.
    let said = Polish.text(pol.run(all.enumerated().map { .init(text: $1.text, start: Double($0), end: Double($0) + 0.4, confidence: 1) }))
    expect(!said.contains("Tuesday") && !said.contains(" uh") && !said.contains("the the"), "a long dictation: something was left in", String(said.suffix(200)))
}
