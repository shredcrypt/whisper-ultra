import Accelerate
import CoreML
import Foundation

/// Hears who speaks when, and what a voice sounds like as 256 numbers. Two small models: pyannote segmentation (who speaks when,
/// in 10 s) and WeSpeaker (one voice as numbers). Used from one thread at a time.
public final class VoiceEar: @unchecked Sendable {
    public static let window = 160_000, frames = 589, frame = 160_000.0 / 589, size = 256
    /// One person within one window.
    public struct Person: Sendable {
        public var frames: [Bool]          // when they speak, also over somebody else
        public var alone: Double           // seconds they speak with nobody else
        public var voice: [Float]          // empty when there is too little to go by
        public var voiced: Float           // how much of it has a tone; a whisper has next to none
    }
    private let who: MLModel, voice: MLModel
    private let whoIn: MLMultiArray, voiceIn: MLMultiArray, mask: MLMultiArray

    nonisolated(unsafe) public static var folder = SpeechEngine.modelsBase.appendingPathComponent("whisper-ultra-voice", isDirectory: true)     // the checks use a broken one
    static let whoFile = "pyannote_segmentation.mlmodelc", voiceFile = "wespeaker_v2.mlmodelc"
    static let parts = ["coremldata.bin", "metadata.json", "model.mil", "weights/weight.bin", "analytics/coremldata.bin"]
    /// One fixed state of the files, so they never change under the numbers that were kept.
    static let source = "https://huggingface.co/FluidInference/speaker-diarization-coreml/resolve/7eab74f3463c736418d0eb10296261ae581146c9/"

    public static var isDownloaded: Bool {
        [whoFile, voiceFile].allSatisfy { f in parts.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent(f + "/" + $0).path) } }
    }

    /// About 13 MB, once. Everything goes into a new folder first, so half a download never counts.
    public static func download() async throws {
        let fm = FileManager.default, new = folder.appendingPathExtension("part")
        try? fm.removeItem(at: new)
        for f in [whoFile, voiceFile] {
            for p in parts {
                let (file, answer) = try await URLSession.shared.download(from: URL(string: source + f + "/" + p)!)
                guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let to = new.appendingPathComponent(f + "/" + p)
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: file, to: to)
            }
        }
        try? fm.removeItem(at: folder)
        try fm.moveItem(at: new, to: folder)
    }

    public init(units: MLComputeUnits = .cpuOnly) throws {
        let c = MLModelConfiguration(); c.computeUnits = units
        who = try MLModel(contentsOf: Self.folder.appendingPathComponent(Self.whoFile), configuration: c)
        voice = try MLModel(contentsOf: Self.folder.appendingPathComponent(Self.voiceFile), configuration: c)
        whoIn = try MLMultiArray(shape: [1, 1, Self.window as NSNumber], dataType: .float32)
        voiceIn = try MLMultiArray(shape: [3, Self.window as NSNumber], dataType: .float32)
        mask = try MLMultiArray(shape: [3, Self.frames as NSNumber], dataType: .float32)
        vDSP_vclr(voiceIn.dataPointer.assumingMemoryBound(to: Float.self), 1, vDSP_Length(3 * Self.window))
        let m = mask.dataPointer.assumingMemoryBound(to: Float.self)
        vDSP_vclr(m, 1, vDSP_Length(3 * Self.frames))
        for i in 0..<Self.frames { m[i] = 1 }
    }

    /// Everybody who speaks in `sound` (10 s at most), at most three. `known` says when a voice need not be listened to again.
    public func people(in sound: [Float], least: Double = 0.4, known: (Person) -> Bool = { _ in false }) throws -> [Person] {
        var x = Array(sound.prefix(Self.window))
        guard x.count >= 1600 else { return [] }
        Loudness.normalise(&x)
        let p = whoIn.dataPointer.assumingMemoryBound(to: Float.self)
        vDSP_vclr(p, 1, vDSP_Length(Self.window))
        x.withUnsafeBufferPointer { p.update(from: $0.baseAddress!, count: x.count) }
        let out = try who.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": MLFeatureValue(multiArray: whoIn)]))
        guard let seg = out.featureValue(for: "segments")?.multiArrayValue else { return [] }
        // Seven cases for each 17 ms: nobody, 1, 2, 3, 1+2, 1+3, 2+3.
        let sets: [[Int]] = [[], [0], [1], [2], [0, 1], [0, 2], [1, 2]]
        let used = min(Self.frames, Int(Double(x.count) / Self.frame))
        var on = [[Bool]](repeating: [Bool](repeating: false, count: Self.frames), count: 3), alone = on
        let step = seg.strides.map(\.intValue)
        seg.withUnsafeBufferPointer(ofType: Float.self) { s in
            for f in 0..<used {
                var best = 0, top = -Float.infinity
                for k in 0..<7 { let v = s[f * step[1] + k * step[2]]; if v > top { top = v; best = k } }
                for one in sets[best] { on[one][f] = true; alone[one][f] = sets[best].count == 1 }
            }
        }
        var found: [Person] = [], sounds: [[Float]] = []
        for one in 0..<3 where on[one].contains(true) {
            var own: [Float] = []
            for f in 0..<used where alone[one][f] {
                own += x[Int(Double(f) * Self.frame)..<min(x.count, Int(Double(f + 1) * Self.frame))]
            }
            found.append(Person(frames: on[one], alone: Double(own.count) / 16_000, voice: [], voiced: 0)); sounds.append(own)
        }
        for i in found.indices where found[i].alone >= least && !known(found[i]) {
            found[i].voice = try voice(sounds[i])
            if !found[i].voice.isEmpty { found[i].voiced = Self.voiced(sounds[i]) }
        }
        return found
    }

    /// The voice in a stretch where only one person speaks.
    func voice(in sound: [Float]) throws -> (numbers: [Float], voiced: Float) {
        var x = Array(sound.prefix(Self.window))
        Loudness.normalise(&x)
        return (try voice(x), Self.voiced(x))
    }
    /// One voice as numbers (length 1). The sound is repeated until it fills the window, so no silence dilutes it.
    /// The model has room for three voices, but all of them would be taken from the first sound: so one voice at a time.
    func voice(_ sound: [Float]) throws -> [Float] {
        guard !sound.isEmpty else { return [] }
        let row = voiceIn.dataPointer.assumingMemoryBound(to: Float.self)
        sound.withUnsafeBufferPointer { b in
            var at = 0
            while at < Self.window { let n = min(sound.count, Self.window - at); (row + at).update(from: b.baseAddress!, count: n); at += n }
        }
        let out = try voice.prediction(from: MLDictionaryFeatureProvider(dictionary: ["waveform": MLFeatureValue(multiArray: voiceIn), "mask": MLFeatureValue(multiArray: mask)]))
        guard let e = out.featureValue(for: "embedding")?.multiArrayValue else { return [] }
        let step = e.strides[1].intValue
        return e.withUnsafeBufferPointer(ofType: Float.self) { b in Self.unit((0..<Self.size).map { b[$0 * step] }) }
    }

    public static func unit(_ v: [Float]) -> [Float] {
        let n = max(sqrt(vDSP.sumOfSquares(v)), 1e-9)
        return n.isFinite ? vDSP.divide(v, n) : []
    }
    public static func alike(_ a: [Float], _ b: [Float]) -> Float { a.count == b.count && !a.isEmpty ? vDSP.dot(a, b) : 0 }

    /// The share of the louder moments that have a pitch between 70 and 400 Hz.
    static func voiced(_ x: [Float]) -> Float {
        let len = 640, lags = 40...228
        var steps: [(at: Int, loud: Float)] = []
        x.withUnsafeBufferPointer { p in
            var i = 0
            while i + len + lags.upperBound <= x.count { steps.append((i, Loudness.rms(p.baseAddress! + i, len))); i += len }
        }
        guard !steps.isEmpty else { return 0 }
        let loud = steps.sorted { $0.loud > $1.loud }.prefix(max(1, min(60, steps.count / 2)))
        var n = 0
        x.withUnsafeBufferPointer { p in
            for s in loud {
                let a = p.baseAddress! + s.at
                var own: Float = 0; vDSP_svesq(a, 1, &own, vDSP_Length(len))
                var top: Float = 0
                for lag in lags {
                    var both: Float = 0, other: Float = 0
                    vDSP_dotpr(a, 1, a + lag, 1, &both, vDSP_Length(len))
                    vDSP_svesq(a + lag, 1, &other, vDSP_Length(len))
                    top = max(top, both / max(sqrt(own * other), 1e-9))
                }
                if top > 0.6 { n += 1 }
            }
        }
        return Float(n) / Float(loud.count)
    }
}
