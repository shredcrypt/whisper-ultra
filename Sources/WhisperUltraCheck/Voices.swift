import Foundation
import WhisperUltraKit

// Measuring "Only my voice" with your own recordings. A scene is a sound file, when the owner and when others speak in it (seconds),
// and which of the owner's recordings it was made from, so that one is not used to know the voice.
struct Scene: Codable { let kind: String, path: String, own: [[Double]], other: [[Double]], src: String }
/// own <scenes.json> <list of the owner's recordings> <out.json>: plays scenes past the listener as the app would, and counts what it leaves out.
func ownCheck(_ scenes: String, _ list: String, _ out: String) throws {
    let ear = try VoiceEar(units: .cpuOnly)
    func listen(_ x: [Float], _ p: VoiceProfile) throws -> (WhoSpeaks, WhoSpeaks.Verdict, [WhoSpeaks.Verdict]) {
        let b = SoundBuffer(); b.append(x)
        let w = WhoSpeaks(p); var steps: [WhoSpeaks.Verdict] = []
        for end in stride(from: 24_000, to: x.count, by: 24_000) { try w.look(b, to: end, ear: ear); steps.append(w.verdict(to: end)) }
        try w.look(b, to: x.count, ear: ear, last: true)
        return (w, w.verdict(to: x.count), steps)
    }
    var known: [(String, [VoiceProfile.Sample])] = []
    let kept = URL(fileURLWithPath: list + ".voices")
    if let d = try? Data(contentsOf: kept), let k = try? JSONDecoder().decode([String: [VoiceProfile.Sample]].self, from: d) { known = k.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
    else { for p in try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n") { known.append((String(p), try listen(load(String(p)), VoiceProfile()).0.samples(from: UUID()))) }; try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: known)).write(to: kept) }
    func profile(without: String) -> VoiceProfile { var p = VoiceProfile(); for k in known where k.0 != without { _ = p.learn(k.1) }; return p }
    let all = profile(without: "")
    if scenes.hasSuffix("sc0.jsn") { print("profile:", all.samples.count, "samples,", all.samples.filter { $0.voiced < 0.35 }.count, "whispered, known:", all.isKnown) }
    var rows: [[String: Any]] = []
    for s in try JSONDecoder().decode([Scene].self, from: Data(contentsOf: URL(fileURLWithPath: scenes))) {
        let (w, v, steps) = try listen(load(s.path), s.src.isEmpty ? all : profile(without: s.src))
        func lost(_ spans: [[Double]], _ v: WhoSpeaks.Verdict) -> Double {
            spans.reduce(0) { sum, a in sum + v.others.reduce(0) { $0 + max(0, min(a[1], Double($1.upperBound) / 16000) - max(a[0], Double($1.lowerBound) / 16000)) } }
        }
        rows.append(["kind": s.kind, "path": s.path, "own": s.own.reduce(0) { $0 + $1[1] - $1[0] }, "ownLost": lost(s.own, v), "ownLostLive": steps.map { lost(s.own, $0) }.max() ?? 0,
                     "spansOwn": s.own, "spansOther": s.other, "other": s.other.reduce(0) { $0 + $1[1] - $1[0] }, "otherOut": lost(s.other, v), "only": v.onlyOthers, "about": w.about, "stretches": w.stretches.map { [$0.from, $0.to, Double($0.likeness), Double($0.voiced)] }])
    }
    try JSONSerialization.data(withJSONObject: rows).write(to: URL(fileURLWithPath: out))
}
/// own-live <scenes.json> <list of the owner's recordings> [off]: the same scenes through the whole dictation, at the speed of a real microphone.
func ownLive(_ scenes: String, _ list: String, _ off: Bool) throws {
    var profile = VoiceProfile()
    for (_, v) in try JSONDecoder().decode([String: [VoiceProfile.Sample]].self, from: Data(contentsOf: URL(fileURLWithPath: list + ".voices"))).sorted(by: { $0.key < $1.key }) { _ = profile.learn(v) }
    profile.caughtUp = true
    try JSONEncoder().encode(profile).write(to: OwnVoice.file)
    let engine = SpeechEngine(), mic = Player(), own = OwnVoice()
    var s = Settings(); s.keepMicReady = 0; s.onlyMyVoice = !off
    let d = Dictation(engine: engine, mic: mic, settings: s, voice: own), ready = DispatchSemaphore(value: 0)
    engine.onState = { if $0 == .ready { ready.signal() } }
    engine.prepare(s); ready.wait()
    if !off { own.set(true) { ready.signal() }; ready.wait() }
    func whole(_ x: [Float]) -> String { let w = DispatchSemaphore(value: 0); nonisolated(unsafe) var t = ""; d.readWhole(x) { t = $0 ?? "?"; w.signal() }; w.wait(); return t }
    func bag(_ t: String) -> [String] { t.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    func missing(_ a: [String], in b: [String]) -> Int { var left = Dictionary(b.map { ($0, 1) }, uniquingKeysWith: +), n = 0; for w in a { if let c = left[w], c > 0 { left[w] = c - 1 } else { n += 1 } }; return n }
    var rows: [[String: Any]] = []
    for sc in try JSONDecoder().decode([Scene].self, from: Data(contentsOf: URL(fileURLWithPath: scenes))) {
        let x = load(sc.path), alone = sc.src.isEmpty ? "" : whole(load(sc.src)), all = whole(x)
        let done = DispatchSemaphore(value: 0); nonisolated(unsafe) var got = "", how = "", ms = 0.0, others = 0.0
        d.onEvent = { e, _ in
            switch e {
            case .finished(let r): got = r.text; how = "typed"; ms = r.readyAt - r.releasedAt; others = r.others; done.signal()
            case .drowned(let r): how = "drowned: " + (r?.text ?? ""); done.signal()
            case .stranger(let r): how = "stranger"; ms = r.readyAt - r.releasedAt; others = r.others; done.signal()
            case .unsure(let r): how = "unsure: " + r.text; done.signal()
            case .nothingHeard: how = "nothing"; done.signal()
            case .problem(let p): how = p; done.signal()
            default: break
            }
        }
        mic.sound = x; d.keyDown(nowMs()); usleep(UInt32(Double(x.count) / 16_000 * 1e6)); d.keyUp(nowMs()); done.wait()
        let a = bag(alone), g = bag(got), o = bag(all)
        rows.append(["kind": sc.kind, "path": sc.path, "how": how, "ms": ms, "others": others, "words": a.count, "lost": missing(a, in: g), "extra": missing(g, in: a), "extraWithout": missing(o, in: a), "alone": alone, "got": got, "all": all])
        usleep(100_000)
    }
    try JSONSerialization.data(withJSONObject: rows, options: .prettyPrinted).write(to: URL(fileURLWithPath: scenes + (off ? ".off" : ".live")))
    print(String(format: "memory %.0f MB", Memory.footprintMB()))
}
/// loud <manifest> <list of the owner's recordings> <out.json>: recordings in a loud place through the whole dictation, at the speed of a real microphone.
/// The list has its voices next to it (see `own`). The filter's key is made from it the way the app does it.
func loudLive(_ manifest: String, _ list: String, _ out: String) throws {
    var profile = VoiceProfile()
    let voices = try JSONDecoder().decode([String: [VoiceProfile.Sample]].self, from: Data(contentsOf: URL(fileURLWithPath: list + ".voices"))).sorted { $0.key < $1.key }
    for (_, v) in voices { _ = profile.learn(v) }
    try JSONEncoder().encode(profile).write(to: OwnVoice.file)
    let engine = SpeechEngine(), mic = Player(), own = OwnVoice()
    var s = Settings(); s.keepMicReady = 0
    let d = Dictation(engine: engine, mic: mic, settings: s, voice: own), ready = DispatchSemaphore(value: 0)
    engine.onState = { if $0 == .ready { ready.signal() } }
    engine.prepare(s); ready.wait()
    own.set(true) { own.catchUp({ voices.map { _ in UUID() } }, sound: { [n = Counter()] _ in let i = n.next(); return i < voices.count ? load(voices[i].key) : nil }); ready.signal() }; ready.wait()
    while own.inspect({ !$0.caughtUp }) { usleep(100_000) }
    struct Row: Codable { let cond: String, path: String, ref: String, hyp: String, how: String, ms: Double, dur: Double, live: Int }
    var rows: [Row] = []
    for it in try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: manifest))) {
        let x = load(it.path), done = DispatchSemaphore(value: 0); nonisolated(unsafe) var got = "", how = "", ms = 0.0, live = 0
        d.onEvent = { e, _ in
            switch e {
            case .finished(let r): got = r.text; how = "typed"; ms = r.readyAt - r.releasedAt; done.signal()
            case .stranger(let r): how = "stranger: " + r.text; done.signal()
            case .drowned(let r): how = "drowned: " + (r?.text ?? ""); done.signal()
            case .unsure(let r): how = "unsure: " + r.text; done.signal()
            case .nothingHeard: how = "nothing"; done.signal()
            case .problem(let p): how = p; done.signal()
            case .words: live += 1
            default: break
            }
        }
        mic.sound = x; d.keyDown(nowMs()); usleep(UInt32(Double(x.count) / 16_000 * 1e6)); d.keyUp(nowMs()); done.wait()
        rows.append(Row(cond: it.cond, path: it.path, ref: it.ref, hyp: got, how: how, ms: ms, dur: it.dur, live: live))
        print(String(format: "%@ %.1f s, %@ after %.0f ms, %d previews: %@", it.cond, it.dur, how, ms, live, got))
        usleep(100_000)
    }
    try JSONEncoder().encode(rows).write(to: URL(fileURLWithPath: out))
    print(String(format: "memory %.0f MB", Memory.footprintMB()))
}
final class Counter: @unchecked Sendable { private var n = -1; func next() -> Int { n += 1; return n } }
