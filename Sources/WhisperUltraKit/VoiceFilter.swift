import Foundation

/// A few seconds of the owner's own voice, for `Isolator` to follow: the clearest ones heard so far, spoken and whispered.
/// They stay in a file on this Mac that only its owner can read.
public struct VoiceKeys: Codable, Equatable, Sendable {
    public struct Piece: Codable, Equatable, Sendable {
        public var sound: Data, score: Float, from: UUID, whispered: Bool        // 16 bit, 16 kHz
        var samples: [Float] { sound.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } } }
    }
    public private(set) var pieces: [Piece] = []
    /// The recordings that were already there have been looked through.
    public var caughtUp = false
    public init() {}
    static let most = 3
    public var isReady: Bool { !pieces.isEmpty }

    /// Is there a clearer stretch of the voice in it than the ones that are kept? `sound` holds only the owner, in a quiet place.
    public mutating func offer(_ sound: [Float], likeness: Float, whispered: Bool, from id: UUID) -> Bool {
        guard sound.count >= Isolator.keyLength + 8000, !pieces.contains(where: { $0.from == id }) else { return false }
        let levels = Loudness.steps(sound).filter { $0 > 1e-3 }.sorted(), best = Isolator.loudest(sound), peak = best.reduce(0) { max($0, abs($1)) }
        guard levels.count > 100, peak > 1e-3 else { return false }
        let floor = levels[levels.count / 10], own = Loudness.steps(best).sorted()
        // Loud and clear against the room, spoken without long breaks, and surely this voice.
        let score = 20 * log10(own[own.count * 8 / 10] / floor) + 10 * log10(own[own.count * 3 / 10] / floor) + 20 * likeness
        let same = pieces.filter { $0.whispered == whispered }
        if same.count >= Self.most {
            guard let worst = same.min(by: { $0.score < $1.score }), worst.score < score else { return false }
            pieces.removeAll { $0 == worst }
        }
        let data = best.map { Int16(max(-1, min(1, $0 / peak * 0.9)) * 32767) }.withUnsafeBytes { Data($0) }
        // What is kept slowly loses its lead, so the voice of today gets in.
        for i in pieces.indices where pieces[i].whispered == whispered { pieces[i].score -= 0.2 }
        pieces.append(Piece(sound: data, score: score, from: id, whispered: whispered))
        return true
    }
    /// Three seconds to follow: spoken and whispered next to each other when both are known, because nobody says which comes next.
    public var voice: [Float] {
        func best(_ w: Bool) -> [Float]? { pieces.filter { $0.whispered == w }.max { $0.score < $1.score }?.samples }
        guard let loud = best(false), let soft = best(true) else { return best(false) ?? best(true) ?? [] }
        func half(_ x: [Float]) -> [Float] { let n = Isolator.keyLength / 2, a = (x.count - n) / 2; return Array(x[a..<(a + n)]) }
        return half(loud) + half(soft)
    }
}

/// Puts the text model's sound together. The filter alone takes small pieces of the voice with it, and the model reads better with the
/// original on top. So the original is there while the owner speaks, and what the filter thinks of as music is nearly gone while they don't.
public struct Blend {
    /// The owner surely speaks where their voice alone is at most this much softer (dB) than everything together. From there the stretch
    /// goes on in both directions over soft syllables, and over short breaks: a hole in the middle of a sentence costs more than a bit of song.
    static let speaks: Float = -20, goesOn: Float = -45, rest = 75
    /// What is left of the filtered sound while they don't speak (dB).
    static let pauses: Float = -20
    static let step = 320, ahead = 12, kept = 60 * 16_000
    private var filtered: [Float] = [], base = 0, made = 0, open: [Float] = []
    /// How loud the filtered and the original sound are in every 20 ms.
    public private(set) var voice: [Float] = [], all: [Float] = []
    public init() {}

    /// Takes the filtered sound that is new, and gives back what is ready and where it begins: up to about a quarter of a second ago,
    /// or all of it at the end. It begins earlier than the last time ended when it turns out that the owner was already speaking there.
    public mutating func add(_ new: [Float], last: Bool = false, original x: (Int, Int) -> [Float]) -> (from: Int, sound: [Float]) {
        let old = voice.count * Self.step
        filtered += new
        let count = base + filtered.count, to = count / Self.step * Self.step
        if to > old { voice += Loudness.steps(Array(filtered[(old - base)..<(to - base)])); all += Loudness.steps(x(old, to)) }
        let end = last ? count : max(made, (voice.count - Self.ahead) * Self.step)
        guard end > made, !voice.isEmpty else { return (made, []) }
        let now = gate(), changed = open.indices.first { now[$0] != open[$0] } ?? open.count
        let from = max(base, min(made, (changed - 1) * Self.step)), sound = x(from, end), low = pow(10, Self.pauses / 20)
        let out = (from..<end).map { i -> Float in
            let at = Float(i) / Float(Self.step) - 0.5, k = Int(at.rounded(.down)), f = at - Float(k)
            let o = now[min(max(k, 0), now.count - 1)] * (1 - f) + now[min(k + 1, now.count - 1)] * f
            return filtered[i - base] * (o + (1 - o) * low) + (i - from < sound.count ? sound[i - from] * o : 0)
        }
        made = end; open = Array(now.prefix(end / Self.step + 1))
        if filtered.count > 2 * Self.kept { let drop = filtered.count - Self.kept; filtered.removeFirst(drop); base += drop }
        return (from, out)
    }
    /// For every 20 ms: 1 where the owner speaks, 0 where they don't, with 0.15 s around it and soft edges.
    private func gate() -> [Float] {
        let r = voice.indices.map(share(at:)), n = r.count
        var on = [Bool](repeating: false, count: n), i = 0, before = -1
        while i < n {
            guard r[i] > Self.goesOn else { i += 1; continue }
            var j = i, sure = false
            while j < n, r[j] > Self.goesOn { sure = sure || r[j] > Self.speaks; j += 1 }
            if sure { for k in (before >= 0 && i - before <= Self.rest ? before : i)..<j { on[k] = true }; before = j }
            i = j
        }
        // How many are on in front of each one, to look around it quickly.
        var sum = [0]; for o in on { sum.append(sum.last! + (o ? 1 : 0)) }
        let wide = (0..<n).map { sum[min(n, $0 + 8)] > sum[max(0, $0 - 7)] ? Float(1) : 0 }
        return (0..<n).map { k in (k - 2...k + 2).reduce(Float(0)) { $0 + wide[min(max($1, 0), n - 1)] } / 5 }
    }
    /// The owner's part of everything around this moment, dB.
    private func share(at k: Int) -> Float {
        let r = max(0, k - 2)..<min(voice.count, k + 3)
        return 20 * log10((voice[r].reduce(0, +) + 1e-7) / (all[r].reduce(0, +) + 1e-6))
    }
    /// How much of the sound in the loudest moments is the owner, dB. Far below zero: they were not heard at all.
    public var share: Float {
        func top(_ s: [Float]) -> Float { let s = s.sorted(); return s.isEmpty ? 1e-7 : max(1e-7, s[s.count * 95 / 100]) }
        return 20 * log10(top(voice) / top(all))
    }
    /// Seconds in which the owner surely speaks.
    public var spoken: Double { Double(voice.indices.filter { share(at: $0) > Self.speaks }.count) / 50 }
}

/// Picks the owner's voice out of loud music and other people while they dictate. In a quiet place it does nothing and costs nothing.
public final class VoiceFilter: @unchecked Sendable {
    public static let file = Settings.folder.appendingPathComponent("voice-keys.json")
    let thread = SpeechThread(name: "whisper-ultra.filter")
    // Only on `thread`:
    private var model: Isolator?, key: Isolator.Key?, keys = VoiceKeys(), read = false, broken = false, wasLoud = false, saidLacking = false, quiet = 0
    /// It cannot be used any more until the next start. Said once.
    public var failed: (() -> Void)?
    /// It is loud, and there is no sample of the voice to follow yet. Said once.
    public var lacking: (() -> Void)?
    /// Is there a sample of the voice?
    var sampled: ((Bool) -> Void)?

    public init() {}

    private func readKeys() {
        guard !read else { return }
        read = true
        if let d = try? Data(contentsOf: Self.file), let k = try? JSONDecoder().decode(VoiceKeys.self, from: d) { keys = k }
        sampled?(keys.isReady)
    }
    private func save() {
        sampled?(keys.isReady)
        do {
            try JSONEncoder().encode(keys).write(to: Self.file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file.path)
        } catch { Log.write("filter: could not save the voice (\(error))") }
    }
    func offer(_ sound: [Float], likeness: Float, whispered: Bool, from id: UUID) {
        thread.run { [self] in
            readKeys()
            guard keys.offer(sound, likeness: likeness, whispered: whispered, from: id) else { return }
            key = nil; save(); Log.write("filter: a clearer sample of the voice\(whispered ? ", whispered" : "")")
        }
    }
    func needsRecordings() -> Bool { (try? thread.sync { [self] in readKeys(); return !keys.caughtUp }) ?? false }
    func caughtUp() { thread.run { [self] in keys.caughtUp = true; save() } }
    func startOver() { thread.run { [self] in read = true; keys = VoiceKeys(); keys.caughtUp = true; key = nil; save() } }
    public func unload() { thread.run { [self] in model = nil; key = nil } }
    /// Only for the checks.
    public func use(_ k: VoiceKeys) { thread.run { [self] in read = true; keys = k; key = nil } }

    private func ready() -> (Isolator, Isolator.Key)? {
        guard !broken, Isolator.isDownloaded else { return nil }
        readKeys()
        guard keys.isReady else {
            if !saidLacking { saidLacking = true; Log.write("filter: loud here, but no sample of the voice yet"); lacking?() }
            return nil
        }
        do {
            let t = nowMs(), new = model == nil
            let m = try model ?? Isolator(); model = m
            let k = try key ?? m.key(keys.voice); key = k
            if new { Log.write(String(format: "filter: ready in %.0f ms, memory %.0f MB", nowMs() - t, Memory.footprintMB())) }
            return (m, k)
        } catch { fail(error); return nil }
    }
    /// macOS prepares the model for this Mac once, which can take many seconds: better now than in the first dictation in a café.
    public static func warmUp() {
        guard Isolator.isDownloaded else { return }
        let t = nowMs()
        do {
            let m = try Isolator(), hum = (0..<Isolator.keyLength).map { sin(Float($0) * 0.05) * 0.1 }
            _ = try Isolator.Stream(m, try m.key(hum)).push(hum)
            Log.write(String(format: "filter: prepared in %.0f ms", nowMs() - t))
        } catch { Log.write("filter: \(error)") }
    }
    /// Back in a quiet place for a few dictations: its memory is given back.
    private func wasQuiet() {
        quiet += 1
        guard quiet >= 3 else { return }
        wasLoud = false
        if model != nil { model = nil; key = nil; Log.write(String(format: "filter: quiet here again, unloaded, memory %.0f MB", Memory.footprintMB())) }
    }
    private func fail(_ error: Error) { Log.write("filter: \(error)"); model = nil; key = nil; broken = true; failed?() }

    /// How loud the room is, dB, from 20 ms steps: what is still there while nobody speaks. Silence between the words counts, only that
    /// from before the microphone began doesn't.
    static func room(_ steps: [Float]) -> Float? {
        let s = steps.drop { $0 < 1e-5 }.sorted()
        return s.count >= 20 ? 20 * log10(max(s[s.count / 10], 1e-6)) : nil
    }
    public static let loud: Float = -34, quietAgain: Float = -37
    /// Was it so loud there that what was heard could be a song? Then nothing new about the owner's voice may be learned from it.
    /// 30 of 30 café recordings are, 0 of 27 quiet ones.
    static func isLoud(_ sound: [Float], above limit: Float = loud) -> Bool { room(Loudness.steps(sound)).map { $0 >= limit } ?? false }
    /// The owner is so much softer (dB) than everything else that what was read can't be theirs, unless it is a clear sentence and
    /// they are not even fainter than `gone`.
    static let tooFaint: Float = -17, gone: Float = -25
    /// Is what was read not the owner's? Then it is a song or somebody else.
    public static func isDrowned(share: Float, spoken: Double, words: Int, sure: Float) -> Bool {
        words == 0 || spoken < 0.2 || share < gone || (share < tooFaint && !(words >= 5 && sure >= 0.8))
    }
    /// Below this share of the sound (dB) the words have to be surer on average to be typed;
    /// ramps smoothly from `sure` (0.73) at `soft` (-5 dB) up to `verySure` (0.90) at `verySoft` (-14 dB) to prevent hallucinated auto-typing.
    public static let soft: Float = -5, sure: Float = 0.73, verySoft: Float = -14, verySure: Float = 0.90
    public static func neededSure(for share: Float) -> Float {
        guard share < soft else { return 0 }
        let t = min(1, max(0, (soft - share) / (soft - verySoft)))
        return sure + t * (verySure - sure)
    }
    public static func isTooUnsure(share: Float, sure: Float) -> Bool {
        share < soft && sure < neededSure(for: share)
    }

    /// One dictation.
    public final class Run: @unchecked Sendable {
        /// The owner's voice, for the text model. It is a little behind the recording.
        public let clean = SoundBuffer()
        private let own: VoiceFilter, sound: SoundBuffer, state = NSCondition()
        private var steps: [Float] = [], measured = 0, looked = 0
        private var _loud = false, told = false, waiting = 0, asked = 0, done = 0, lastly = 0.0, useless = false
        private var stream: Isolator.Stream?, blend = Blend(), taken = 0                    // only on the thread
        private var _share: Float = 0, _spoken = 0.0
        init(_ own: VoiceFilter, _ sound: SoundBuffer) { self.own = own; self.sound = sound }

        /// It is loud here and the filter works, so `clean` is the one to read.
        public var isOn: Bool { state.withLock { _loud && !useless } }
        /// Milliseconds the end took.
        var took: Double { state.withLock { lastly } }
        private func measure(_ end: Int, last: Bool = false) {
            let n = (end - measured) / 320
            guard n > 0 else { return }
            steps += Loudness.steps(sound.copy(measured, measured + n * 320, whole: true)); measured += n * 320
            // In a long recording a few steps more change nothing, and sorting an hour of them takes a while.
            guard last || steps.count - looked > steps.count / 100 else { return }
            looked = steps.count
            if let r = VoiceFilter.room(steps) { _loud = _loud ? r > VoiceFilter.quietAgain : r > VoiceFilter.loud }
        }
        /// Goes on filtering while the recording runs.
        func follow(to end: Int) {
            state.lock(); defer { state.unlock() }
            guard !useless else { return }
            measure(end)
            guard _loud, waiting == 0, end - asked >= (asked == 0 ? 0 : Isolator.gives) else { return }
            ask(end, last: false)
        }
        /// Everything up to `end`, also the part that is not a whole step yet. False when there is nothing to filter, or nobody needs it any more.
        func finish(to end: Int, within seconds: Double = 2.5, aborted: () -> Bool = { false }) -> Bool {
            state.lock(); defer { state.unlock() }
            guard !useless else { return false }
            measure(end, last: true)
            guard _loud else {
                if !told, asked == 0, steps.count >= 25 { told = true; own.thread.run { [self] in own.wasQuiet() } }
                return false
            }
            if done < end { ask(end, last: true) }
            let until = Date(timeIntervalSinceNow: seconds)
            while waiting > 0, !useless {
                if aborted() { return false }
                if !state.wait(until: min(until, Date(timeIntervalSinceNow: 0.03))), Date() >= until { Log.write("filter: not done in time, going on without it"); useless = true }
            }
            return !useless
        }
        private func ask(_ end: Int, last: Bool) {
            asked = end; waiting += 1
            own.thread.run { [self] in
                let t = nowMs(); own.wasLoud = true; own.quiet = 0
                var good = state.withLock { !useless }
                if good {
                    if let (m, k) = own.ready() {
                        let s = stream ?? Isolator.Stream(m, k); stream = s
                        do {
                            let y = try s.push(sound.copy(taken, end, whole: true)); taken = end
                            func original(_ a: Int, _ b: Int) -> [Float] { sound.copy(a, b, whole: true) }
                            let z = blend.add(y, original: original)
                            if !z.sound.isEmpty { clean.replace(from: z.from, z.sound) }
                            if last {
                                var b = blend; let z = b.add(try s.rest(), last: true, original: original)
                                if !z.sound.isEmpty { clean.replace(from: z.from, z.sound) }
                                state.withLock { _share = b.share; _spoken = b.spoken }
                            }
                        } catch { own.fail(error); good = false }
                    } else { good = false }
                }
                state.lock(); if !good { useless = true } else if last { done = max(done, end); lastly = nowMs() - t }; waiting -= 1; state.broadcast(); state.unlock()
            }
        }
        /// How much of the sound was the owner (dB), and for how many seconds they spoke. Known at the end.
        var share: Float { state.withLock { _share } }
        var spoken: Double { state.withLock { _spoken } }
    }
    func run(_ sound: SoundBuffer) -> Run {
        // It takes a second to load. Where it was loud a while ago, it probably still is.
        thread.run { [self] in if wasLoud, model == nil { _ = ready() } }
        return Run(self, sound)
    }
}
