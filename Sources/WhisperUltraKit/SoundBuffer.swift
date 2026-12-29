import Accelerate
import Foundation

/// The recording so far: 16 kHz, one channel. Written by the microphone thread, read by the speech thread.
/// Kept in pieces of 4 s: one long array would have to be copied each time it grows, and a keyboard has no room for two.
public final class SoundBuffer: @unchecked Sendable {
    private var lock = os_unfair_lock_s()
    private static let size = 1 << 16
    private var pieces: [[Float]] = [], total = 0        // all full but the last one
    private var silenced: [Range<Int>] = []

    public init() {}
    private func locked<T>(_ body: () -> T) -> T { os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }; return body() }

    private func add(_ x: UnsafeBufferPointer<Float>) {
        var i = 0
        while i < x.count {
            if total == pieces.count * Self.size { var p = [Float](); p.reserveCapacity(Self.size); pieces.append(p) }
            let n = min(x.count - i, pieces.count * Self.size - total)
            pieces[pieces.count - 1].append(contentsOf: UnsafeBufferPointer(rebasing: x[i..<(i + n)]))
            total += n; i += n
        }
    }
    public func append(_ x: UnsafeBufferPointer<Float>) { locked { add(x) } }
    public func append(_ x: [Float]) { x.withUnsafeBufferPointer { p in locked { add(p) } } }
    /// Everything from there on is written anew.
    public func replace(from: Int, _ x: [Float]) {
        x.withUnsafeBufferPointer { p in
            locked {
                let from = min(max(0, from), total), full = (from + Self.size - 1) / Self.size
                pieces.removeLast(pieces.count - full)
                if let last = pieces.indices.last { pieces[last].removeLast(pieces[last].count - (from - last * Self.size)) }
                total = from
                add(p)
            }
        }
    }
    public var count: Int { locked { total } }
    /// Without the stretches in `muted`, unless the `whole` sound is asked for.
    public func copy(_ from: Int, _ to: Int, whole: Bool = false) -> [Float] {
        locked {
            let a = max(0, from), b = min(to, total)
            guard a < b else { return [] }
            var x = [Float](unsafeUninitializedCapacity: b - a) { out, n in
                while n < b - a {
                    let at = a + n, start = at % Self.size, k = min(b - at, Self.size - start)
                    pieces[at / Self.size].withUnsafeBufferPointer { (out.baseAddress! + n).initialize(from: $0.baseAddress! + start, count: k) }
                    n += k
                }
            }
            if !whole { for m in silenced { Self.silence(&x, m.lowerBound - a, m.upperBound - a) } }
            return x
        }
    }
    /// Loudness of every 20 ms up to `end`. Two seconds at a time: a copy of the whole recording for every preview would pile up in memory.
    public func steps(to end: Int) -> [Float] {
        stride(from: 0, to: min(end, count), by: 32_000).flatMap { Loudness.steps(copy($0, min($0 + 32_000, end))) }
    }
    /// How many samples of `a` and `b` are not in both.
    static func apart(_ a: [Range<Int>], _ b: [Range<Int>]) -> Int {
        let both = a.reduce(0) { sum, r in sum + b.reduce(0) { $0 + r.clamped(to: $1).count } }
        return (a + b).reduce(0) { $0 + $1.count } - 2 * both
    }
    /// Stretches where only somebody else speaks. The recording itself keeps them.
    public var muted: [Range<Int>] {
        get { locked { silenced } }
        set { locked { silenced = newValue } }
    }
    /// Fades out and in over 8 ms, so that no click is left behind.
    private static func silence(_ x: inout [Float], _ from: Int, _ to: Int) {
        let a = max(0, from), b = min(x.count, to), fade = 128
        guard a < b else { return }
        for i in a..<b {
            let edge = min(i - from, to - 1 - i)
            x[i] *= edge < fade ? 1 - Float(edge) / Float(fade) : 0
        }
    }
}

/// Removes rumble below 80 Hz (table bumps, air conditioning). It never touches the voice.
public struct RumbleFilter {
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
    public init() {}
    public mutating func run(_ p: UnsafeMutablePointer<Float>, _ n: Int) {
        let b0: Float = 0.97803048, b1: Float = -1.95606096, a1: Float = -1.95557824, a2: Float = 0.95654368
        for i in 0..<n {
            let x0 = p[i], y = b0 * x0 + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x0; y2 = y1; y1 = y
            p[i] = y
        }
    }
}

public enum Loudness {
    public static func rms(_ p: UnsafePointer<Float>, _ n: Int) -> Float {
        var v: Float = 0; if n > 0 { vDSP_rmsqv(p, 1, &v, vDSP_Length(n)) }; return v
    }
    /// Lifts a whisper to normal speaking loudness using 90th-percentile 20 ms speech energy and a smooth soft limiter
    /// above 0.75, so a single café clink or tap never starves a faint whisper of gain and nothing hard-clips.
    /// Noise removers are left out on purpose: they delete the soft consonants a whisper is made of.
    /// `gaps`: other people's words were silenced in it, and that silence says nothing about how loud the voice is.
    public static func normalise(_ x: inout [Float], gaps: Bool = false) {
        guard !x.isEmpty else { return }
        let step = 320
        let wholeRMS = rms(x, x.count)
        let refLevel: Float
        if x.count >= step * 5 {
            var levels: [Float] = []
            levels.reserveCapacity(x.count / step)
            x.withUnsafeBufferPointer { p in
                guard let base = p.baseAddress else { return }
                var i = 0
                while i + step <= x.count {
                    levels.append(rms(base + i, step))
                    i += step
                }
            }
            if gaps { let heard = levels.filter { $0 > 0 }; if heard.count >= 5 { levels = heard } }
            levels.sort()
            let median = levels[levels.count / 2]
            let p90All = levels[levels.count * 90 / 100]
            // Only use active-frame RMS when the whole clip's 90th percentile is near silence (sparse Toggle
            // recordings in a quiet room). In a noisy café (p90All >= 0.005), p90All already tracks the voice/floor
            // cleanly and ignores 100 ms+ clatter/laugh transients so faint -37 dB whispers never lose gain.
            if p90All < 0.005 {
                let active = levels.filter { $0 > max(median * 2.5, 1e-5) }
                if active.count >= 10 {
                    let p85Active = active[active.count * 85 / 100]
                    refLevel = max(p90All, p85Active)
                } else {
                    refLevel = p90All > 1e-8 ? p90All : wholeRMS
                }
            } else {
                refLevel = p90All
            }
        } else {
            refLevel = wholeRMS
        }
        guard refLevel > 1e-8 else { return }
        var g = min(0.10 / refLevel, 1000)
        x.withUnsafeMutableBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            vDSP_vsmul(base, 1, &g, base, 1, vDSP_Length(buf.count))
            var peak: Float = 0
            vDSP_maxmgv(base, 1, &peak, vDSP_Length(buf.count))
            guard peak > 0.75 else { return }
            for i in 0..<buf.count {
                let v = base[i]
                let av = abs(v)
                if av > 0.75 {
                    base[i] = (v >= 0 ? 1 : -1) * (0.75 + 0.20 * tanh((av - 0.75) / 0.20))
                }
            }
        }
    }
    /// Loudness of every 20 ms.
    public static func steps(_ x: [Float]) -> [Float] {
        x.withUnsafeBufferPointer { p in stride(from: 0, to: max(0, x.count - 319), by: 320).map { rms(p.baseAddress! + $0, 320) } }
    }
}
