import Accelerate
import CoreML
import Foundation

/// Takes one voice out of music, singing and other people. It is given three seconds of the voice it has to follow.
/// VoxLock (github.com/arbazsiddiqui/voxlock, Apache 2.0), taught songs, whispers and laptop microphones on top. Used from one thread at a time.
public final class Isolator: @unchecked Sendable {
    static let hop = 128, window = 512, pad = 256, frames = 100
    /// Samples that one step takes in, and how many are finished after it (0.8 s).
    static let take = frames * hop + window - hop, gives = frames * hop
    public static let keyLength = 48_000
    static let gain: Float = -0.5                       // the model gives the voice back twice as loud, and upside down

    nonisolated(unsafe) public static var folder = SpeechEngine.modelsBase.appendingPathComponent("whisper-ultra-isolate", isDirectory: true)
    static let files = ["isolate.mlmodelc", "enroll.mlmodelc"]
    public static var isDownloaded: Bool { files.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0 + "/coremldata.bin").path) } }

    static let parts = ["coremldata.bin", "metadata.json", "model.mil", "weights/weight.bin", "analytics/coremldata.bin"]
    static let source = "https://github.com/shredcrypt/whisper-ultra/releases/download/voice-filter-1/"
    /// About 57 MB, once. Everything goes into a new folder first, so half a download never counts.
    public static func download() async throws {
        let fm = FileManager.default, new = folder.appendingPathExtension("part")
        try? fm.removeItem(at: new)
        for f in files {
            for p in parts {
                let (file, answer) = try await URLSession.shared.download(from: URL(string: source + (f + "/" + p).replacingOccurrences(of: "/", with: "-"))!)
                guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let to = new.appendingPathComponent(f + "/" + p)
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: file, to: to)
            }
        }
        try? fm.removeItem(at: folder)
        try fm.moveItem(at: new, to: folder)
    }

    /// The voice to follow, the way the model keeps it.
    public struct Key: @unchecked Sendable { let n: MLMultiArray, k: MLMultiArray, v: MLMultiArray }

    private let step: MLModel, enroll: MLModel, empty: MLMultiArray
    private let taper: [Float]                          // the window, squared

    public init(units: MLComputeUnits = .cpuAndGPU) throws {
        let c = MLModelConfiguration(); c.computeUnits = units
        step = try MLModel(contentsOf: Self.folder.appendingPathComponent(Self.files[0]), configuration: c)
        c.computeUnits = .cpuOnly
        enroll = try MLModel(contentsOf: Self.folder.appendingPathComponent(Self.files[1]), configuration: c)
        guard let shape = step.modelDescription.inputDescriptionsByName["h"]?.multiArrayConstraint?.shape else { throw CocoaError(.fileReadCorruptFile) }
        empty = try MLMultiArray(shape: shape, dataType: .float16)
        empty.dataPointer.assumingMemoryBound(to: Float16.self).update(repeating: 0, count: empty.count)
        taper = (0..<Self.window).map { let w = 0.5 - 0.5 * cos(2 * Float.pi * Float($0) / Float(Self.window)); return w * w }
    }

    public func key(_ sound: [Float]) throws -> Key {
        let a = try MLMultiArray(shape: [1, Self.keyLength as NSNumber], dataType: .float32), p = a.dataPointer.assumingMemoryBound(to: Float.self)
        for i in 0..<Self.keyLength { p[i] = sound.isEmpty ? 0 : sound[i % sound.count] }
        let o = try enroll.prediction(from: MLDictionaryFeatureProvider(dictionary: ["enroll": MLFeatureValue(multiArray: a)]))
        guard let n = o.featureValue(for: "enroll_n")?.multiArrayValue, let k = o.featureValue(for: "k")?.multiArrayValue, let v = o.featureValue(for: "v")?.multiArrayValue else { throw CocoaError(.fileReadCorruptFile) }
        return Key(n: n, k: k, v: v)
    }

    /// One recording, cleaned while it goes on.
    public final class Stream {
        private let model: Isolator, key: Key
        private var h: MLMultiArray, c: MLMultiArray
        private var head: [Float] = [], input: [Float] = [], begun = false
        private var sum = [Float](repeating: 0, count: Isolator.window), weight = [Float](repeating: 0, count: Isolator.window)
        private var drop = Isolator.pad
        public private(set) var given = 0
        private var total = 0
        public init(_ model: Isolator, _ key: Key) { self.model = model; self.key = key; h = model.empty; c = model.empty }

        /// Takes in any amount, and gives back what is finished: always whole steps.
        public func push(_ x: [Float]) throws -> [Float] {
            total += x.count
            if begun { input += x } else {
                head += x
                guard head.count > Isolator.pad else { return [] }
                input = head[1...Isolator.pad].reversed() + head
                head = []; begun = true
            }
            var out: [Float] = []
            while input.count >= Isolator.take { out += try run(Array(input[..<Isolator.take])); input.removeFirst(Isolator.gives) }
            given += out.count
            return out
        }
        /// What is not finished yet, as well as it is known now. More sound may still come after it.
        public func rest() throws -> [Float] {
            let left = total - given
            guard begun else { return head }
            guard left > 0 else { return [] }
            var x = input + input[max(0, input.count - Isolator.pad - 1)..<(input.count - 1)].reversed()
            let state = (h, c, sum, weight, drop)
            defer { (h, c, sum, weight, drop) = state }
            var out: [Float] = []
            while out.count < left {
                let used = min(Isolator.take, x.count)
                out += try run(Array(x[..<used]) + [Float](repeating: 0, count: Isolator.take - used))
                x.removeFirst(min(Isolator.gives, x.count))
            }
            return Array(out[..<left])
        }
        private func run(_ x: [Float]) throws -> [Float] {
            let a = try MLMultiArray(shape: [1, Isolator.take as NSNumber], dataType: .float16), to = a.dataPointer.assumingMemoryBound(to: Float16.self)
            for i in 0..<Isolator.take { to[i] = Float16(x[i]) }
            func f(_ m: MLMultiArray) -> MLFeatureValue { MLFeatureValue(multiArray: m) }
            let o = try model.step.prediction(from: MLDictionaryFeatureProvider(dictionary: ["wav": f(a), "enroll_n": f(key.n), "k": f(key.k), "v": f(key.v), "h": f(h), "c": f(c)]))
            guard let y = o.featureValue(for: "frames")?.multiArrayValue, let h2 = o.featureValue(for: "h_out")?.multiArrayValue, let c2 = o.featureValue(for: "c_out")?.multiArrayValue else { throw CocoaError(.fileReadCorruptFile) }
            h = h2; c = c2
            var s = sum + [Float](repeating: 0, count: Isolator.gives), w = weight + [Float](repeating: 0, count: Isolator.gives)
            let row = y.strides[1].intValue, col = y.strides[2].intValue
            func add<T: BinaryFloatingPoint & MLShapedArrayScalar>(_ p: UnsafeBufferPointer<T>) {
                for j in 0..<Isolator.frames {
                    let at = j * Isolator.hop
                    for i in 0..<Isolator.window { s[at + i] += Float(p[j * row + i * col]); w[at + i] += model.taper[i] }
                }
            }
            if y.dataType == .float16 { y.withUnsafeBufferPointer(ofType: Float16.self) { add($0) } } else { y.withUnsafeBufferPointer(ofType: Float.self) { add($0) } }
            var out = [Float](repeating: 0, count: Isolator.gives)
            for i in out.indices { out[i] = s[i] / (w[i] > 1e-11 ? w[i] : 1) * Isolator.gain }
            sum = Array(s[Isolator.gives...]); weight = Array(w[Isolator.gives...])
            let cut = min(drop, out.count); drop -= cut
            return Array(out[cut...])
        }
    }

    /// The loudest three seconds of the first thirty.
    public static func loudest(_ x: [Float]) -> [Float] {
        let n = min(x.count, 480_000) / 160, w = keyLength / 160
        guard n > w else { return x }
        let e = x.withUnsafeBufferPointer { p in (0..<n).map { i in let r = Loudness.rms(p.baseAddress! + i * 160, 160); return r * r } }
        var now = e[..<w].reduce(0, +), best = now, at = 0
        for i in w..<n { now += e[i] - e[i - w]; if now > best { best = now; at = i - w + 1 } }
        return Array(x[(at * 160)..<(at * 160 + keyLength)])
    }
}
