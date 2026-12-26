import Foundation

/// What the owner's voice sounds like: short lists of numbers taken from their own dictations, never the sound itself.
/// It gets better with every dictation it is sure about, and keeps loud speech and whispers apart, because they sound different.
public struct VoiceProfile: Codable, Equatable, Sendable {
    public struct Sample: Codable, Equatable, Sendable {
        public var voice: [Float], seconds: Double, voiced: Float, from: UUID
        public var confirmed: Bool?                         // the owner said it was them, although it did not sound like them
        public init(voice: [Float], seconds: Double, voiced: Float, from: UUID) { self.voice = voice; self.seconds = seconds; self.voiced = voiced; self.from = from }
        var whispered: Bool { voiced < 0.35 }
    }
    public private(set) var samples: [Sample] = []           // surely the owner, oldest first
    public private(set) var waiting: [Sample] = []           // before the voice is known: one from each dictation
    public private(set) var dictations = 0                   // how many it has learned from
    /// The recordings from before this existed were listened to.
    public var caughtUp = false

    public static let enoughSeconds = 20.0, enoughDictations = 3, most = 40, mostConfirmed = 12
    /// So alike it is surely the same person. Other people reach 0.35 at the very most.
    public static let sure: Float = 0.45

    private var means: [[Float]] = []
    private enum CodingKeys: String, CodingKey { case samples, waiting, dictations, caughtUp }
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        samples = try c.decode([Sample].self, forKey: .samples).filter { $0.voice.count == VoiceEar.size }
        waiting = try c.decode([Sample].self, forKey: .waiting).filter { $0.voice.count == VoiceEar.size }
        dictations = try c.decode(Int.self, forKey: .dictations)
        caughtUp = try c.decode(Bool.self, forKey: .caughtUp)
        settle()
    }

    public var isKnown: Bool { !samples.isEmpty }
    /// 0…1 while the voice is not known yet.
    public var progress: Double {
        if isKnown { return 1 }
        let best = largest(), s = best.reduce(0) { $0 + $1.seconds }
        return min(0.99, min(s / Self.enoughSeconds, Double(best.count) / Double(Self.enoughDictations)))
    }

    /// How much a voice sounds like the owner: about 0.05 for a stranger, 0.6 for the owner.
    public func likeness(_ v: [Float]) -> Float { means.map { VoiceEar.alike($0, v) }.max() ?? 0 }

    /// Learns from one dictation: `heard` is everybody in it. `confirmed`: the owner said that something left out was them.
    /// `loud`: with music or a crowd around, which could be what was heard. Returns true when something changed.
    public mutating func learn(_ heard: [Sample], confirmed: Bool = false, loud: Bool = false) -> Bool {
        // The singer must not become the owner: there it teaches only what surely sounds like them already.
        if loud, confirmed || !isKnown { return false }
        // The owner wants their words back, but which of several voices is theirs, nobody said.
        if confirmed, heard.count != 1 { return false }
        let good = heard.filter { $0.voice.count == VoiceEar.size && $0.seconds >= (confirmed ? 1 : 2) }
        guard !good.isEmpty else { return false }
        if isKnown {
            let own = good.filter {
                if confirmed { return true }
                let l = likeness($0.voice)
                // A whisper is far from the normal voice until a few were heard. Nobody else can whisper into this microphone from afar.
                guard heard.count == 1 else { return false }      // somebody else's words could be among it
                return l >= Self.sure || (!loud && $0.whispered && $0.seconds >= 3 && l >= 0.22)
            }
            guard !own.isEmpty else { return false }
            samples += own.map { var s = $0; if confirmed, likeness(s.voice) < Self.sure { s.confirmed = true }; return s }
            dictations += 1
        } else {
            guard let main = good.max(by: { $0.seconds < $1.seconds }) else { return false }
            waiting.append(main)
            if waiting.count > 60 { waiting.removeFirst(waiting.count - 60) }
            let best = largest()
            if best.count >= Self.enoughDictations, best.reduce(0, { $0 + $1.seconds }) >= Self.enoughSeconds {
                samples = best; dictations = best.count; waiting = []
            }
        }
        settle()
        return true
    }
    /// The voice heard most: everything that sounds like one of the samples.
    private func largest() -> [Sample] {
        var best: [Sample] = [], most = 0.0
        for w in waiting {
            let same = waiting.filter { VoiceEar.alike($0.voice, w.voice) >= 0.4 }, s = same.reduce(0) { $0 + $1.seconds }
            if s > most { most = s; best = same }
        }
        return best
    }
    private mutating func settle() {
        // The oldest ones make room, so the profile follows the voice as it changes.
        func trim(_ most: Int, _ kind: (Sample) -> Bool) {
            var extra = samples.filter(kind).count - most
            samples.removeAll { s in guard extra > 0, kind(s) else { return false }; extra -= 1; return true }
        }
        trim(Self.mostConfirmed) { $0.confirmed == true }
        for whispered in [true, false] { trim(Self.most) { $0.confirmed != true && $0.whispered == whispered } }
        func mean(_ s: [Sample]) -> [Float]? {
            guard !s.isEmpty else { return nil }
            var m = [Float](repeating: 0, count: VoiceEar.size)
            for x in s { let w = Float(min(x.seconds, 10)); for i in m.indices { m[i] += x.voice[i] * w } }
            return VoiceEar.unit(m)
        }
        let usual = samples.filter { $0.confirmed != true }, loud = usual.filter { !$0.whispered }, soft = usual.filter(\.whispered)
        means = [mean(usual), loud.count >= 2 ? mean(loud) : nil, soft.count >= 2 ? mean(soft) : nil].compactMap { $0 }
        // A cold, or another microphone: it counts by itself, or the usual voice would drown it out.
        means += samples.filter { $0.confirmed == true }.map(\.voice)
    }
    public static func == (a: Self, b: Self) -> Bool { a.samples == b.samples && a.waiting == b.waiting && a.dictations == b.dictations && a.caughtUp == b.caughtUp }
}

/// Follows who speaks during one dictation, and finds the stretches that are surely somebody else.
/// When in doubt the words stay: losing the owner's own words is worse than a stranger's word too many.
public final class WhoSpeaks {
    struct Voice {
        var sum = [Float](repeating: 0, count: VoiceEar.size), seconds = 0.0, voiced = 0.0
        var mean: [Float] { VoiceEar.unit(sum) }
        var tone: Float { seconds > 0 ? Float(voiced / seconds) : 0 }
    }
    static let cell = 320                                   // 20 ms
    private(set) var voices: [Voice] = []
    private var cells: [UInt32] = []                        // who speaks in each 20 ms, one bit for each voice
    private var alone: [Bool] = []                          // already counted for a voice
    private struct Judged { let cells: Range<Int>, likeness: Float, voiced: Float }
    private var judged: [Judged] = []                       // stretches that were judged by themselves
    private var spared: [Range<Int>] = []                   // of these: the owner after all
    private(set) var caught: [Range<Int>] = []              // or somebody else after all
    public private(set) var readTo = 0
    private var levels: [Float] = []                        // how loud each 20 ms is, dB; digital silence is left out
    private var leveled = 0
    /// Next to a motor or in a loud place even the owner sounds little like themselves (0.26–0.36, strangers 0.11 at most). So the less the
    /// voice stands out from the noise, the less alike somebody has to sound before they are left out.
    private(set) var limit: Float = 1
    public static func limit(standsOut dB: Float) -> Float { dB >= 15 ? 1 : dB <= 13 ? 0.15 : 0.15 + (dB - 13) / 2 * 0.21 }
    let profile: VoiceProfile
    public init(_ profile: VoiceProfile) { self.profile = profile }

    /// Listens to the last 10 s before `end`. `last`: nothing more will be said.
    public func look(_ sound: SoundBuffer, to end: Int, ear: VoiceEar, last: Bool = false) throws {
        let count = end / Self.cell, first = max(0, count - VoiceEar.window / Self.cell)
        guard count > 0, end > readTo else {
            // All of it was heard already, but a stretch that seemed to go on may still wait to be judged.
            if last, !cells.isEmpty { try listenAgain(sound, readTo, ear, last: true) }
            return
        }
        func places(_ p: VoiceEar.Person) -> [Bool] {
            (first..<count).map { c in p.frames[min(VoiceEar.frames - 1, Int((Double((c - first) * Self.cell) + 160) / VoiceEar.frame))] }
        }
        // Somebody who was heard for a while, and has said next to nothing new, needs no second listening.
        let found = try ear.people(in: sound.copy(first * Self.cell, end, whole: true), known: { [self] p in
            let mine = places(p)
            guard let v = sameMoments(mine, first), voices[v].seconds >= 2 else { return false }
            return mine.indices.filter { mine[$0] && !(first + $0 < alone.count && alone[first + $0]) }.count < 20
        })
        if cells.count < count { cells += [UInt32](repeating: 0, count: count - cells.count); alone += [Bool](repeating: false, count: count - alone.count) }
        // Near its left edge a look knows too little of what came before; there an earlier one was better.
        let from = first == 0 ? 0 : min(first + 75, count)
        var new = [UInt32](repeating: 0, count: count - first), counted = new.map { _ in false }
        for p in found {
            let mine = places(p)
            guard let who = match(p, mine, first) else { continue }
            var fresh = 0
            for i in mine.indices where mine[i] {
                new[i] |= 1 << UInt32(who)
                if !alone[first + i] { counted[i] = true; fresh += 1 }
            }
            guard !p.voice.isEmpty else { continue }
            // Only what no earlier look has counted adds to how sure we are.
            let s = min(p.alone, Double(fresh) * 0.02)
            if s > 0.1 || voices[who].seconds == 0 {
                let w = max(s, 0.1)
                for i in voices[who].sum.indices { voices[who].sum[i] += p.voice[i] * Float(w) }
                voices[who].seconds += w; voices[who].voiced += Double(p.voiced) * w
            }
        }
        for i in counted.indices where counted[i] { alone[first + i] = true }
        for c in from..<count { cells[c] = new[c - first] }
        readTo = end
        measure(sound, count)
        try listenAgain(sound, end, ear, last: last)
    }
    private func measure(_ sound: SoundBuffer, _ count: Int) {
        guard count > leveled else { return }
        let x = sound.copy(leveled * Self.cell, count * Self.cell, whole: true); leveled = count
        x.withUnsafeBufferPointer { p in
            for i in 0..<(x.count / Self.cell) { let r = Loudness.rms(p.baseAddress! + i * Self.cell, Self.cell); if r > 1e-5 { levels.append(20 * log10(r)) } }
        }
        guard levels.count >= 25 else { return }
        let s = levels.sorted()
        limit = Self.limit(standsOut: s[s.count * 9 / 10] - s[s.count / 10])
    }
    /// Two people can pass for one voice. So every stretch is also judged by itself: one that would be left out stays when it sounds
    /// like the owner, and one that passed for the owner goes when it surely doesn't. Unless it is the `last` look, a stretch that is
    /// still going on has to wait.
    private func listenAgain(_ sound: SoundBuffer, _ end: Int, _ ear: VoiceEar, last: Bool) throws {
        spared = []; caught = []
        guard profile.isKnown else { return }
        let bad = strangers()
        func other(_ c: Int) -> Bool { cells[c] & ~bad == 0 }
        var c = 0
        while c < cells.count {
            guard cells[c] != 0 else { c += 1; continue }
            let kind = other(c)
            var stop = c + 1, i = c + 1
            while i < cells.count, i - stop < 10 { if cells[i] != 0 { if other(i) != kind { break }; stop = i + 1 }; i += 1 }
            let over = last || i < cells.count || cells.count - stop >= 10
            var a = c
            while a < stop {
                let b = stop - a < 190 ? stop : a + 125, piece = a..<b
                a = b
                guard piece.count >= (kind ? 30 : 75), over || b < stop || kind else { continue }
                let j: Judged
                if let k = judged.first(where: { abs($0.cells.lowerBound - piece.lowerBound) <= 12 && abs($0.cells.upperBound - piece.upperBound) <= 12 }) { j = k } else {
                    let v = try ear.voice(in: sound.copy(piece.lowerBound * Self.cell, min(end, piece.upperBound * Self.cell), whole: true))
                    j = Judged(cells: piece, likeness: profile.likeness(v.numbers), voiced: v.voiced); judged.append(j)
                }
                if kind { if j.likeness >= min(0.2, limit) { spared.append(piece) } }
                else if j.voiced >= 0.6, !whispers(piece), j.likeness < min(limit, piece.count < 100 ? 0.08 : piece.count < 150 ? 0.15 : 0.2) { caught.append(piece) }
            }
            c = stop
        }
    }
    /// Whoever speaks here mostly whispers, or is lost in the noise: too little to say it is not the owner.
    private func whispers(_ piece: Range<Int>) -> Bool {
        let all = piece.reduce(UInt32(0)) { $0 | cells[$1] }
        return voices.indices.contains { all & (1 << UInt32($0)) != 0 && voices[$0].seconds > 0 && voices[$0].tone < 0.6 }
    }
    private func sameMoments(_ mine: [Bool], _ first: Int) -> Int? {
        var shared = [Int](repeating: 0, count: voices.count), all = 0
        for i in mine.indices where mine[i] && first + i < cells.count && cells[first + i] != 0 {
            all += 1
            for v in voices.indices where cells[first + i] & (1 << UInt32(v)) != 0 { shared[v] += 1 }
        }
        guard let v = shared.indices.max(by: { shared[$0] < shared[$1] }), shared[v] * 2 > all, shared[v] >= 15 else { return nil }
        return v
    }
    /// The same person as in an earlier look: they speak at the same moments, or sound the same.
    private func match(_ p: VoiceEar.Person, _ mine: [Bool], _ first: Int) -> Int? {
        if let v = sameMoments(mine, first), p.voice.isEmpty || voices[v].seconds < 1 || VoiceEar.alike(voices[v].mean, p.voice) > 0.3 { return v }
        if !p.voice.isEmpty, let v = voices.indices.max(by: { VoiceEar.alike(voices[$0].mean, p.voice) < VoiceEar.alike(voices[$1].mean, p.voice) }),
           VoiceEar.alike(voices[v].mean, p.voice) > 0.5 { return v }
        guard voices.count < 32 else { return nil }
        voices.append(Voice())
        return voices.count - 1
    }

    /// The more was heard of a voice, the surer a low likeness means somebody else.
    public static func isOther(_ likeness: Float, seconds: Double, voiced: Float, limit: Float = 1) -> Bool {
        guard likeness < limit else { return false }
        // A whisper, or a voice lost in noise, could be the owner.
        guard voiced >= 0.6 else { return voiced >= 0.5 && seconds >= 4 && likeness < 0.15 }
        switch seconds {
        case ..<1.2: return false
        case ..<1.5: return likeness < 0.10
        case ..<2: return likeness < 0.18
        case ..<3: return likeness < 0.26
        default: return likeness < 0.36
        }
    }
    func strangers() -> UInt32 {
        guard profile.isKnown else { return 0 }
        var out: UInt32 = 0
        for (i, v) in voices.enumerated() where v.seconds > 0 && Self.isOther(profile.likeness(v.mean), seconds: v.seconds, voiced: v.tone, limit: limit) { out |= 1 << UInt32(i) }
        // Too short to judge by itself, but it sounds like somebody who was already found to be a stranger.
        for (i, v) in voices.enumerated() where out & (1 << UInt32(i)) == 0 && v.seconds > 0.4 && v.seconds < 3 && profile.likeness(v.mean) < min(0.3, limit) {
            let near = voices.indices.filter { out & (1 << UInt32($0)) != 0 }.map { VoiceEar.alike(voices[$0].mean, v.mean) }.max() ?? 0
            if near > 0.45 { out |= 1 << UInt32(i) }
        }
        return out
    }

    public struct Verdict: Equatable, Sendable {
        public var others: [Range<Int>] = []                // samples to leave out
        public var otherSeconds = 0.0, ownSeconds = 0.0     // speech of strangers, and of everybody else
        /// Nothing but strangers.
        public var onlyOthers: Bool { otherSeconds >= 1 && ownSeconds < 0.3 }
        public init() {}
        init(ownSeconds: Double) { self.ownSeconds = ownSeconds }
    }
    /// So much sound still belongs to somebody who was speaking when the last look ended.
    static let tail = 6400
    public func verdict(to end: Int) -> Verdict {
        let bad = strangers()
        guard bad != 0 || !caught.isEmpty else { return Verdict(ownSeconds: Double(cells.filter { $0 != 0 }.count) * 0.02) }
        var out = Verdict(), k = 0
        // 1 = a stranger, 2 = the owner or not sure, 0 = nobody
        var kind = cells.map { $0 == 0 ? 0 : ($0 & ~bad == 0 ? 1 : 2) }
        for s in spared { for c in s where kind[c] == 1 { kind[c] = 2 } }
        for s in caught { for c in s where kind[c] == 2 { kind[c] = 1 } }
        out.otherSeconds = Double(kind.filter { $0 == 1 }.count) * 0.02
        out.ownSeconds = Double(kind.filter { $0 == 2 }.count) * 0.02
        while k < kind.count {
            guard kind[k] == 1 else { k += 1; continue }
            var a = k, b = k
            // Short gaps between two stretches of strangers belong to them too.
            var i = k
            while i < kind.count, kind[i] != 2, i - b <= 40 { if kind[i] == 1 { b = i }; i += 1 }
            k = b + 1
            guard b - a >= 10 else { continue }
            var pad = 0
            while pad < 8, a > 0, kind[a - 1] == 0 { a -= 1; pad += 1 }
            pad = 0
            while pad < 8, b + 1 < kind.count, kind[b + 1] == 0 { b += 1; pad += 1 }
            let stop = b + 1 >= kind.count ? end + Self.tail : (b + 1) * Self.cell
            out.others.append((a * Self.cell)..<max(stop, a * Self.cell + 1))
        }
        return out
    }
    /// Everybody in this dictation, for `VoiceProfile.learn`.
    public func samples(from id: UUID) -> [VoiceProfile.Sample] {
        voices.filter { $0.seconds > 0.4 }.map { .init(voice: $0.mean, seconds: $0.seconds, voiced: $0.tone, from: id) }
    }
    public var line: String { stride(from: 0, to: cells.count, by: 10).map { cells[$0] == 0 ? "." : String(cells[$0], radix: 32) }.joined() }
    /// For the checks and the log.
    public var stretches: [(from: Double, to: Double, likeness: Float, voiced: Float)] { judged.map { (Double($0.cells.lowerBound) * 0.02, Double($0.cells.upperBound) * 0.02, $0.likeness, $0.voiced) } }
    public var about: String { voices.map { String(format: "%.2f/%.1fs/%.2f", profile.likeness($0.mean), $0.seconds, $0.tone) }.joined(separator: " ") }
}
