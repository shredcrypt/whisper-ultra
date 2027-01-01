import Accelerate
@preconcurrency import CoreML
import Foundation

/// Other versions of the same sound, read in step with the main one. In loud places the original and the cleaned sound each lose other words.
/// Every piece of the text is chosen from what all versions make likely together, so what one of them lost the others can still give.
/// One after another on the same thread: a Core ML model is not made to be asked from several at once, and it would be no faster.
final class CohereCompanions {
    private var all: [CohereCompanion]
    init(_ all: [CohereCompanion]) { self.all = all }
    /// Reads one piece in all of them, and with `votes` adds how likely they make every next piece. One that failed is not asked again: the
    /// others still make a good text.
    func read(_ token: Int, at step: Int) { for c in all { c.read(token, at: step, adding: false) }; all.removeAll { $0.failed } }
    func read(_ token: Int, at step: Int, votes: inout CohereVotes) {
        for c in all { c.read(token, at: step, adding: true); if !c.failed { votes.add(&c.logits) } }
        all.removeAll { $0.failed }
    }
    /// The pieces after `step` are taken back.
    func forget(after step: Int, to last: Int) { for c in all { c.forget(after: step, to: last) } }
}

/// One of them.
final class CohereCompanion {
    private let decoder: MLModel, outputs: [String], banks: [[MLMultiArray]]
    private let providers: [MLDictionaryFeatureProvider], options: [MLPredictionOptions]
    private let id: MLMultiArray, position: MLMultiArray, mask: MLMultiArray
    fileprivate var logits: [Float] = [], failed = false

    /// `nil` for models whose decoder does not write into fixed memory: those read only one version.
    init?(hidden: MLMultiArray, validFrames: Int, models: CoherePipeline.LoadedModels) throws {
        typealias P = CoherePipeline
        let layers = models.numDecoderLayers, length = models.cacheLength
        func bank(_ zero: Bool) -> [MLMultiArray]? { P.makeIOSurfaceCaches(count: 2 * layers, kvHeads: models.numKVHeads, cacheLength: length, headDim: models.headDim, zero: zero) }
        guard models.decoderVariant.usesStaticSelfMask, models.cacheDataType == .float16, let a = bank(true), let b = bank(false) else { return nil }
        decoder = models.decoder; banks = [a, b]
        id = try MLMultiArray(shape: [1, 1], dataType: .int32); position = try MLMultiArray(shape: [1, 1], dataType: .int32)
        mask = try MLMultiArray(shape: [1, 1, 1, NSNumber(value: length)], dataType: .float16)
        P.fill(mask, range: 0..<length, with: P.maskedValue)
        let names = (0..<layers).map { "k_cache_\($0)" } + (0..<layers).map { "v_cache_\($0)" }
        outputs = names.map { $0 + "_out" }
        var fixed = try P.windowInputs(encoderHidden: hidden, crossKV: models.crossKV, numLayers: layers)
        fixed["input_id"] = MLFeatureValue(multiArray: id); fixed["position_id"] = MLFeatureValue(multiArray: position)
        fixed["attention_mask"] = MLFeatureValue(multiArray: mask)
        fixed["cross_attention_mask"] = MLFeatureValue(multiArray: try P.buildCrossAttentionMask(encoderSeqLen: hidden.shape[1].intValue, encoderValid: validFrames, dtype: .float16))
        var p: [MLDictionaryFeatureProvider] = [], o: [MLPredictionOptions] = []
        for (from, to) in [(a, b), (b, a)] {
            var inputs = fixed
            for (n, x) in zip(names, from) { inputs[n] = MLFeatureValue(multiArray: x) }
            p.append(try MLDictionaryFeatureProvider(dictionary: inputs))
            let back = MLPredictionOptions(); back.outputBackings = Dictionary(uniqueKeysWithValues: zip(outputs, to)); o.append(back)
        }
        providers = p; options = o
    }

    /// Reads one piece. `adding`: how likely it makes every next piece is needed.
    fileprivate func read(_ token: Int, at step: Int, adding: Bool) {
        id.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = Int32(token)
        position.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = Int32(step)
        CoherePipeline.fill(mask, range: step..<(step + 1), with: 0)
        autoreleasepool {
            guard let out = try? decoder.prediction(from: providers[step & 1], options: options[step & 1]) else { failed = true; return }
            // Core ML may put the result somewhere else, and the next piece would be read from memory that was never written.
            for (n, bank) in zip(outputs, banks[1 - step & 1]) {
                guard let x = out.featureValue(for: n)?.multiArrayValue, x === bank || x.pixelBuffer === bank.pixelBuffer else { failed = true; return }
            }
            guard adding else { return }
            guard let l = out.featureValue(for: "logits")?.multiArrayValue else { failed = true; return }
            CoherePipeline.copyLogitsFloat32(l, into: &logits)
        }
    }
    /// The pieces after `step` are taken back.
    fileprivate func forget(after step: Int, to last: Int) {
        if step < last { CoherePipeline.fill(mask, range: (step + 1)..<(last + 1), with: CoherePipeline.maskedValue) }
    }
}

/// How likely every next piece is to all versions together. A version that is torn between many pieces counts for less than one that is sure.
struct CohereVotes {
    private(set) var sum: [Float] = [], weight: Float = 0
    mutating func clear() { weight = 0; vDSP.fill(&sum, with: 0) }
    /// `logits` become logarithms of probabilities.
    mutating func add(_ logits: inout [Float]) {
        let top = vDSP.maximum(logits)
        var p = vForce.exp(vDSP.add(-top, logits))
        let all = vDSP.sum(p)
        vDSP.divide(p, all, result: &p); vDSP.add(-top - log(all), logits, result: &logits)
        // A piece that cannot be (-inf) would make the doubt unknown.
        vDSP.threshold(logits, to: -100, with: .clampToThreshold, result: &logits)
        let doubt = -vDSP.sum(vDSP.multiply(p, logits)), w = 1 / (0.1 + doubt)
        guard doubt.isFinite, w > 0 else { return }
        if sum.count != p.count { sum = [Float](repeating: 0, count: p.count); weight = 0 }
        vDSP.add(sum, vDSP.multiply(w, p), result: &sum); weight += w
    }
    /// The logarithm of what they make of it together. Leaves `out` alone when nobody voted.
    func result(_ out: inout [Float]) {
        guard weight > 0, sum.count == out.count else { return }
        out = vForce.log(vDSP.add(1e-12, vDSP.divide(sum, weight)))
    }
}
