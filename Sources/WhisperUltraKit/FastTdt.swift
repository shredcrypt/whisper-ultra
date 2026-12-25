import Accelerate
import CoreML
import FluidAudio
import Foundation

/// Runs the Parakeet speech model (v3 family) on up to 15 s of sound: the same models and the same word-picking rules
/// as FluidAudio's `AsrManager`, but on the caller's own thread, with every buffer allocated once, and it stops at the
/// next step when the answer is no longer wanted. The big encoder runs on the Neural Engine; the two small networks
/// that pick the words run in `BlasTdtHead`. Not thread-safe: use from one thread.
public final class FastTdt {
    public struct Token: Sendable, Equatable {
        public let id: Int
        public let piece: String      // " word" starts a word
        public let frame: Int         // 80 ms per frame (absolute when chunked)
        public let duration: Int
        public let confidence: Float
        public var start: Double { Double(frame) * 0.08 }
        public var end: Double { Double(frame + max(1, duration)) * 0.08 }
    }
    public struct Timing: Sendable {
        public var mel = 0.0, encoder = 0.0, decode = 0.0
        public var steps = 0
        public var usedBlas = false
        public init() {}
    }
    public enum Failure: Error { case aborted, badModel(String) }

    public static let sampleRate = 16_000
    public static let maxSamples = 240_000          // 15.0 s
    public static let samplesPerFrame = 1_280       // 80 ms
    public private(set) var timing = Timing()
    public var isUsingBlasHead: Bool { blasHead != nil }

    private let preprocessor: MLModel
    private let encoder: MLModel
    private let blasHead: BlasTdtHead?
    // Fallback CoreML decoder + joint (only loaded if BlasTdtHead is unavailable or disabled)
    private let decoder: MLModel?
    private let joint: MLModel?

    private let vocabulary: [Int: String]
    private var allowedTokens: Set<Int>?
    private let blank = 8192
    private var bias: VocabularyBias?

    private let audio: MLMultiArray, audioLength: MLMultiArray
    private let melOut: MLMultiArray, melLength: MLMultiArray
    private let encOut: MLMultiArray, encLength: MLMultiArray
    private let preIn, encIn: MLDictionaryFeatureProvider
    private let preOpt = MLPredictionOptions(), encOpt = MLPredictionOptions()

    // CoreML fallback buffers
    private let encStep: MLMultiArray?, decStep: MLMultiArray?
    private let target: MLMultiArray?, targetLength: MLMultiArray?
    private var h: [MLMultiArray] = [], c: [MLMultiArray] = []
    private let predOut: MLMultiArray?
    private let tokenId: MLMultiArray?, tokenProb: MLMultiArray?, duration: MLMultiArray?
    private let topIds: MLMultiArray?, topLogits: MLMultiArray?
    private let jointIn: MLDictionaryFeatureProvider?
    private let decIn: [MLDictionaryFeatureProvider]
    private let jointOpt = MLPredictionOptions()
    private let decOpt: [MLPredictionOptions]

    private var usedSamples = 0
    private var side = 0   // which h/c pair holds the current state (CoreML fallback)

    /// `directory` is what `AsrModels.download` returns.
    public init(
        directory: URL,
        encoderUnits: MLComputeUnits = .cpuAndNeuralEngine,
        stepUnits: MLComputeUnits = .cpuOnly,
        useBlas: Bool = true
    ) throws {
        func load(_ name: String, _ units: MLComputeUnits) throws -> MLModel {
            let config = MLModelConfiguration()
            config.computeUnits = units
            return try MLModel(contentsOf: directory.appendingPathComponent(name + ".mlmodelc"), configuration: config)
        }
        preprocessor = try load("Preprocessor", .cpuOnly)
        encoder = try load("Encoder", encoderUnits)

        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("parakeet_vocab.json")))
        var vocab: [Int: String] = [:]
        if let map = raw as? [String: String] { for (k, v) in map { if let i = Int(k) { vocab[i] = v } } }
        else if let list = raw as? [String] { for (i, v) in list.enumerated() { vocab[i] = v } }
        vocabulary = vocab.mapValues { $0.replacingOccurrences(of: "\u{2581}", with: " ") }
        guard vocabulary.count > 8000 else { throw Failure.badModel("word list has \(vocabulary.count) entries") }
        allowedTokens = Set(vocabulary.filter { tokenMatchesLanguage($0.value, language: .english) }.map(\.key))

        func make(_ model: MLModel, output name: String) throws -> MLMultiArray {
            guard let k = model.modelDescription.outputDescriptionsByName[name]?.multiArrayConstraint else {
                throw Failure.badModel("no output \(name)")
            }
            return try MLMultiArray(shape: k.shape, dataType: k.dataType)
        }
        func make(_ model: MLModel, input name: String) throws -> MLMultiArray {
            guard let k = model.modelDescription.inputDescriptionsByName[name]?.multiArrayConstraint else {
                throw Failure.badModel("no input \(name)")
            }
            return try MLMultiArray(shape: k.shape, dataType: k.dataType)
        }

        audio = try make(preprocessor, input: "audio_signal")
        audioLength = try make(preprocessor, input: "audio_length")
        melOut = try make(preprocessor, output: "mel")
        melLength = try make(preprocessor, output: "mel_length")
        encOut = try make(encoder, output: "encoder")
        encLength = try make(encoder, output: "encoder_length")
        guard audio.dataType == .float32, encOut.dataType == .float32 else {
            throw Failure.badModel("audio or encoder output is not 32-bit float")
        }
        memset(audio.dataPointer, 0, audio.count * 4)

        preIn = try MLDictionaryFeatureProvider(dictionary: ["audio_signal": audio, "audio_length": audioLength])
        encIn = try MLDictionaryFeatureProvider(dictionary: ["mel": melOut, "mel_length": melLength])
        preOpt.outputBackings = ["mel": melOut, "mel_length": melLength]
        encOpt.outputBackings = ["encoder": encOut, "encoder_length": encLength]

        if useBlas, let fastHead = BlasTdtHead(directory: directory) {
            blasHead = fastHead
            decoder = nil; joint = nil
            encStep = nil; decStep = nil; target = nil; targetLength = nil
            predOut = nil; tokenId = nil; tokenProb = nil; duration = nil
            topIds = nil; topLogits = nil; jointIn = nil; decIn = []; decOpt = []
        } else {
            blasHead = nil
            let dec = try load("Decoder", stepUnits)
            let jnt = try load("JointDecisionv3", stepUnits)
            decoder = dec
            joint = jnt

            let _encStep = try make(jnt, input: "encoder_step")
            let _decStep = try make(jnt, input: "decoder_step")
            let _target = try make(dec, input: "targets")
            let _targetLength = try make(dec, input: "target_length")
            _targetLength[0] = 1
            let _h = [try make(dec, input: "h_in"), try make(dec, input: "h_in")]
            let _c = [try make(dec, input: "c_in"), try make(dec, input: "c_in")]
            let _predOut = try make(dec, output: "decoder")
            let _tokenId = try make(jnt, output: "token_id")
            let _tokenProb = try make(jnt, output: "token_prob")
            let _duration = try make(jnt, output: "duration")
            let _topIds = try make(jnt, output: "top_k_ids")
            let _topLogits = try make(jnt, output: "top_k_logits")

            for (a, name) in [(_encStep, "encoder step"), (_decStep, "decoder step"),
                              (_predOut, "decoder"), (_h[0], "h"), (_c[0], "c"),
                              (_tokenProb, "probability"), (_topLogits, "logits")]
            where a.dataType != .float32 { throw Failure.badModel("\(name) is not 32-bit") }

            encStep = _encStep; decStep = _decStep; target = _target; targetLength = _targetLength
            h = _h; c = _c; predOut = _predOut
            tokenId = _tokenId; tokenProb = _tokenProb; duration = _duration
            topIds = _topIds; topLogits = _topLogits

            jointIn = try MLDictionaryFeatureProvider(dictionary: ["encoder_step": _encStep, "decoder_step": _decStep])
            decIn = try (0..<2).map { i in
                try MLDictionaryFeatureProvider(dictionary: ["targets": _target, "target_length": _targetLength, "h_in": _h[i], "c_in": _c[i]])
            }
            jointOpt.outputBackings = ["token_id": _tokenId, "token_prob": _tokenProb, "duration": _duration,
                                       "top_k_ids": _topIds, "top_k_logits": _topLogits]
            decOpt = (0..<2).map { i in
                let o = MLPredictionOptions()
                o.outputBackings = ["decoder": _predOut, "h_out": _h[1 - i], "c_out": _c[1 - i]]
                return o
            }
        }
    }

    /// Words to prefer when the sound allows it (names, products).
    public func setVocabulary(_ terms: [CustomVocabularyTerm]) {
        bias = terms.isEmpty ? nil : VocabularyBias(terms: terms, tdtVocabulary: vocabulary)
    }

    /// Sets script filter for language code ("auto" = no filter, "en" = English Latin script, etc.).
    public func setLanguage(_ code: String) {
        let lower = code.lowercased().split(separator: "-").first.map(String.init) ?? code.lowercased()
        if lower.isEmpty || lower == "auto" {
            allowedTokens = nil
        } else if lower == "en" {
            allowedTokens = Set(vocabulary.filter { tokenMatchesLanguage($0.value, language: .english) }.map(\.key))
        } else if let lang = Language(rawValue: lower) {
            allowedTokens = Set(vocabulary.filter { tokenMatchesLanguage($0.value, language: lang) }.map(\.key))
        } else {
            allowedTokens = nil
        }
    }

    /// Different ways of showing the same sound to the model. On some lengths it goes blank although there is speech;
    /// a small change of the frame around the sound wakes it up.
    public enum Look: String, CaseIterable, Sendable { case normal, full, hiss, lead }
    /// Silence put in front of every window, in 80 ms steps.
    public static var leadSteps = 4
    public func transcribe(_ x: [Float], look: Look, aborted: () -> Bool = { false }) throws -> [Token] {
        timing = Timing()
        guard x.count >= 1600, x.count <= Self.maxSamples else { return [] }
        let p = audio.dataPointer.assumingMemoryBound(to: Float.self)
        memset(p, 0, Self.maxSamples * 4)
        usedSamples = Self.maxSamples
        let aligned = min(Self.maxSamples, (x.count + 1279) / 1280 * 1280)
        var lead = 0
        if look == .lead { lead = min(Self.leadSteps * 1280, (Self.maxSamples - aligned) / 1280 * 1280) }
        x.withUnsafeBufferPointer { _ = memcpy(p + lead, $0.baseAddress!, x.count * 4) }
        switch look {
        case .normal: return try pass(length: aligned, fullMel: false, aborted: aborted)
        case .full: return try pass(length: aligned, fullMel: true, aborted: aborted)
        case .hiss:
            var seed: UInt32 = 7
            for i in x.count..<Self.maxSamples { seed = seed &* 1664525 &+ 1013904223; p[i] = (Float(seed >> 16) / 65536 - 0.5) * 0.0006 }
            return try pass(length: Self.maxSamples, fullMel: false, aborted: aborted, frames: aligned / 1280)
        case .lead:
            let shift = lead / 1280
            return try pass(length: aligned + lead, fullMel: false, aborted: aborted).map {
                Token(id: $0.id, piece: $0.piece, frame: max(0, $0.frame - shift), duration: $0.duration, confidence: $0.confidence)
            }
        }
    }

    // MARK: - One pass

    private func pass(length: Int, fullMel: Bool, aborted: () -> Bool, frames only: Int? = nil) throws -> [Token] {
        try autoreleasepool {
            func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
            var t = now()
            audioLength[0] = NSNumber(value: length)
            let m = try preprocessor.prediction(from: preIn, options: preOpt)
            keep(m, "mel", melOut); keep(m, "mel_length", melLength)
            if fullMel { melLength[0] = melOut.shape[2] }
            timing.mel += now() - t; t = now()
            if aborted() { throw Failure.aborted }
            let e = try encoder.prediction(from: encIn, options: encOpt)
            keep(e, "encoder", encOut); keep(e, "encoder_length", encLength)
            timing.encoder += now() - t; t = now()
            if aborted() { throw Failure.aborted }
            defer { timing.decode += now() - t }
            let real = only ?? Int((Double(length) / 1280).rounded(.up))
            let frames = min(encLength[0].intValue, real)
            if let fast = blasHead {
                return try decodeBlas(fast, frames: frames, aborted: aborted)
            }
            return try decodeCoreML(frames: frames, aborted: aborted)
        }
    }

    @inline(__always) private func keep(_ f: MLFeatureProvider, _ name: String, _ into: MLMultiArray) {
        guard let a = f.featureValue(for: name)?.multiArrayValue, a !== into, a.dataPointer != into.dataPointer else { return }
        for i in 0..<a.count { into[i] = a[i] }
    }

    // MARK: - Fused BLAS Decode Path (~2 ms!)

    private func decodeBlas(_ head: BlasTdtHead, frames: Int, aborted: () -> Bool) throws -> [Token] {
        guard frames > 1 else { return [] }
        let hiddenAxis = encOut.shape[1].intValue == 1024 ? 1 : 2
        let hs = encOut.strides[hiddenAxis].intValue, ts = encOut.strides[3 - hiddenAxis].intValue
        head.projectEncoder(
            base: encOut.dataPointer.assumingMemoryBound(to: Float.self),
            frames: frames, hiddenStride: hs, timeStride: ts
        )
        bias?.resetMatchState()
        head.resetState()
        head.stepDecoder(token: blank)

        var out: [Token] = []
        out.reserveCapacity(64)
        var t = 0, lastEmit = -1, here = 0
        while t < frames {
            if aborted() { throw Failure.aborted }
            let d = chooseBlas(head, frame: t)
            if d.token == blank { t += max(1, d.skip); continue }
            var skip = d.skip
            if skip == 0 && t == lastEmit { skip = 1 }
            let at = t
            t += skip
            guard t < frames else { t = at; break }
            add(&out, d, at, skip)
            head.stepDecoder(token: d.token)
            if at == lastEmit { here += 1 } else { lastEmit = at; here = 1 }
            if here >= 10 { t = min(t + 1, frames - 1); here = 0; lastEmit = -1 }
        }

        // Flush pending end-of-utterance tokens
        var blanks = 0, step = 0, pos = frames
        while step < 10 && blanks < 5 {
            if aborted() { throw Failure.aborted }
            let f = [min(pos, frames - 1), frames - 1, max(0, frames - 2)][step % 3]
            let d = chooseBlas(head, frame: f, flushing: true)
            if d.token == blank { blanks += 1 } else {
                blanks = 0
                add(&out, d, min(pos, frames - 1), d.skip)
                head.stepDecoder(token: d.token)
            }
            pos = min(pos + max(1, d.skip), frames)
            step += 1
        }
        return out
    }

    @inline(__always)
    private func chooseBlas(_ head: BlasTdtHead, frame: Int, flushing: Bool = false) -> Choice {
        timing.steps += 1
        let raw = head.evalJoint(frame: frame)
        var pick = Choice(token: raw.token, probability: 1.0, skip: raw.duration, fromBlank: false)
        let wrongScript: Bool
        if let allowed = allowedTokens {
            wrongScript = raw.token != blank && !allowed.contains(raw.token)
        } else {
            wrongScript = false
        }

        if !wrongScript && (bias == nil || (flushing && raw.token == blank)) {
            if raw.token != blank {
                pick.probability = head.tokenProbability(token: raw.token, maxLogit: raw.tokenLogit)
            }
            return pick
        }

        let (ids, topLogits) = head.topK(16)
        if wrongScript, let allowed = allowedTokens,
           let i = ids.indices.filter({ ids[$0] != blank && allowed.contains(ids[$0]) }).max(by: { topLogits[$0] < topLogits[$1] }) {
            pick.token = ids[i]
        }
        if let b = bias?.pick(label: pick.token, topKIds: ids, topKLogits: topLogits, blankId: blank, allowed: { self.allowedTokens?.contains($0) ?? true }) {
            pick.fromBlank = pick.token == blank
            pick.token = b.token
            pick.probability = b.probability
            if pick.fromBlank { pick.skip = min(pick.skip, 1) }
        } else if pick.token != blank {
            pick.probability = head.tokenProbability(token: pick.token, maxLogit: raw.tokenLogit)
        }
        return pick
    }

    // MARK: - CoreML Fallback Decode Path

    private func runDecoderCoreML(_ token: Int) throws {
        guard let decoder, let target, let predOut, let decStep else { return }
        target.dataPointer.assumingMemoryBound(to: Int32.self)[0] = Int32(token)
        let o = try decoder.prediction(from: decIn[side], options: decOpt[side])
        keep(o, "decoder", predOut); keep(o, "h_out", h[1 - side]); keep(o, "c_out", c[1 - side])
        side = 1 - side
        memcpy(decStep.dataPointer, predOut.dataPointer, 640 * 4)
    }

    private struct Choice { var token: Int; var probability: Float; var skip: Int; var fromBlank: Bool }

    private func chooseCoreML(frame: Int, hiddenStride: Int, timeStride: Int, flushing: Bool = false) throws -> Choice {
        guard let joint, let encStep, let jointIn, let tokenId, let tokenProb, let duration, let topIds, let topLogits else {
            return Choice(token: blank, probability: 1, skip: 1, fromBlank: false)
        }
        cblas_scopy(1024, encOut.dataPointer.assumingMemoryBound(to: Float.self) + frame * timeStride, Int32(hiddenStride),
                    encStep.dataPointer.assumingMemoryBound(to: Float.self), 1)
        timing.steps += 1
        let o = try joint.prediction(from: jointIn, options: jointOpt)
        keep(o, "token_id", tokenId); keep(o, "token_prob", tokenProb); keep(o, "duration", duration)
        keep(o, "top_k_ids", topIds); keep(o, "top_k_logits", topLogits)
        let label = Int(tokenId.dataPointer.assumingMemoryBound(to: Int32.self)[0])
        var pick = Choice(token: label, probability: tokenProb.dataPointer.assumingMemoryBound(to: Float.self)[0],
                          skip: Int(duration.dataPointer.assumingMemoryBound(to: Int32.self)[0]), fromBlank: false)
        let wrongScript = (allowedTokens != nil) && label != blank && !(allowedTokens!.contains(label))
        guard wrongScript || (bias != nil && !(flushing && label == blank)) else { return pick }
        let k = topIds.count
        let ids = UnsafeBufferPointer(start: topIds.dataPointer.assumingMemoryBound(to: Int32.self), count: k).map(Int.init)
        let logits = Array(UnsafeBufferPointer(start: topLogits.dataPointer.assumingMemoryBound(to: Float.self), count: k))
        if wrongScript, let allowed = allowedTokens,
           let i = ids.indices.filter({ ids[$0] != blank && allowed.contains(ids[$0]) }).max(by: { logits[$0] < logits[$1] }) {
            pick.token = ids[i]
        }
        if let b = bias?.pick(label: pick.token, topKIds: ids, topKLogits: logits, blankId: blank, allowed: { self.allowedTokens?.contains($0) ?? true }) {
            pick.fromBlank = pick.token == blank
            pick.token = b.token
            pick.probability = b.probability
            if pick.fromBlank { pick.skip = min(pick.skip, 1) }
        }
        return pick
    }

    private func decodeCoreML(frames: Int, aborted: () -> Bool) throws -> [Token] {
        guard frames > 1 else { return [] }
        let hiddenAxis = encOut.shape[1].intValue == 1024 ? 1 : 2
        let hs = encOut.strides[hiddenAxis].intValue, ts = encOut.strides[3 - hiddenAxis].intValue
        bias?.resetMatchState()
        side = 0
        memset(h[0].dataPointer, 0, h[0].count * 4); memset(c[0].dataPointer, 0, c[0].count * 4)
        try runDecoderCoreML(blank)
        var out: [Token] = []
        var t = 0, lastEmit = -1, here = 0
        while t < frames {
            if aborted() { throw Failure.aborted }
            let d = try chooseCoreML(frame: t, hiddenStride: hs, timeStride: ts)
            if d.token == blank { t += max(1, d.skip); continue }
            var skip = d.skip
            if skip == 0 && t == lastEmit { skip = 1 }
            let at = t
            t += skip
            guard t < frames else { t = at; break }
            add(&out, d, at, skip)
            try runDecoderCoreML(d.token)
            if at == lastEmit { here += 1 } else { lastEmit = at; here = 1 }
            if here >= 10 { t = min(t + 1, frames - 1); here = 0; lastEmit = -1 }
        }
        var blanks = 0, step = 0, pos = frames
        while step < 10 && blanks < 5 {
            if aborted() { throw Failure.aborted }
            let f = [min(pos, frames - 1), frames - 1, max(0, frames - 2)][step % 3]
            let d = try chooseCoreML(frame: f, hiddenStride: hs, timeStride: ts, flushing: true)
            if d.token == blank { blanks += 1 } else {
                blanks = 0
                add(&out, d, min(pos, frames - 1), d.skip)
                try runDecoderCoreML(d.token)
            }
            pos = min(pos + max(1, d.skip), frames)
            step += 1
        }
        return out
    }

    private func add(_ out: inout [Token], _ d: Choice, _ frame: Int, _ skip: Int) {
        bias?.observe(d.token)
        guard let piece = vocabulary[d.token], piece != "<unk>" else { return }
        out.append(Token(id: d.token, piece: piece, frame: frame, duration: skip, confidence: d.probability))
    }
}
