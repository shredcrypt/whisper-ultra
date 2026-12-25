import Accelerate
import Foundation
import WhisperUltraMath

/// Our own version of the model's two small networks (the word memory and the word picker), which run once per word
/// piece. Core ML spends most of its time there on call overhead; this reads the same 16-bit weights straight from the
/// model files (mapped, never copied) and gives the same words.
final class BlasTdtHead {
    static let hiddenSize = 640
    static let encSize = 1024
    static let gateSize = 2560 // 4 * 640
    static let vocabSize = 8193 // 8192 tokens + 1 blank
    static let durationCount = 5
    static let jointOutSize = 8198 // 8193 + 5

    /// 16-bit weights inside the mapped model files, row by row.
    private typealias Weights = UnsafeRawPointer
    private let files: [Data]   // keeps the mapping alive
    private let embed: Weights, wIH0: Weights, wHH0: Weights, b0: Weights, wIH1: Weights, wHH1: Weights, b1: Weights
    private let wPred: Weights, bPred: Weights, wOut: Weights, bOut: Weights
    private let wEnc: [Float], bEnc: [Float]

    private let h0 = zeros(hiddenSize), c0 = zeros(hiddenSize), h1 = zeros(hiddenSize), c1 = zeros(hiddenSize)
    private let input = zeros(hiddenSize), gates = zeros(gateSize), predProj = zeros(hiddenSize), jointHidden = zeros(hiddenSize)
    private let logits = zeros(jointOutSize), expScratch = zeros(vocabSize)
    private var encInput = [Float](repeating: 0, count: 188 * encSize)
    private var encProj = [Float](repeating: 0, count: 188 * hiddenSize)

    private static func zeros(_ n: Int) -> UnsafeMutablePointer<Float> {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: n)
        p.initialize(repeating: 0, count: n)
        return p
    }
    deinit { for p in [input, h0, c0, h1, c1, gates, predProj, jointHidden, logits, expScratch] { p.deallocate() } }

    init?(directory: URL) {
        let decDir = directory.appendingPathComponent("Decoder.mlmodelc")
        let jointDir = directory.appendingPathComponent("JointDecisionv3.mlmodelc")
        guard
            let decMil = try? String(contentsOf: decDir.appendingPathComponent("model.mil"), encoding: .utf8),
            let jointMil = try? String(contentsOf: jointDir.appendingPathComponent("model.mil"), encoding: .utf8),
            let decBin = try? Data(contentsOf: decDir.appendingPathComponent("weights/weight.bin"), options: .alwaysMapped),
            let jointBin = try? Data(contentsOf: jointDir.appendingPathComponent("weights/weight.bin"), options: .alwaysMapped)
        else { return nil }

        let decBlobs = Self.parseBlobs(mil: decMil)
        let jointBlobs = Self.parseBlobs(mil: jointMil)

        // Decoder blobs by shape & MIL variable bindings:
        // embed: [8193, 640]
        // layer0 lstm: weight_ih=[2560,640], weight_hh=[2560,640], bias=[2560]
        // layer1 lstm: weight_ih=[2560,640], weight_hh=[2560,640], bias=[2560]
        guard
            let embedOff = Self.findOffset(blobs: decBlobs, shape: "[8193, 640]"),
            let lstmSpecs = Self.parseLstmSpecs(mil: decMil, blobs: decBlobs),
            lstmSpecs.count == 2,
            let wEncOff = Self.findOffset(blobs: jointBlobs, shape: "[640, 1024]"),
            let wPredOff = Self.findOffset(blobs: jointBlobs, shape: "[640, 640]"),
            let wOutOff = Self.findOffset(blobs: jointBlobs, shape: "[8198, 640]"),
            let bOutOff = Self.findOffset(blobs: jointBlobs, shape: "[8198]"),
            let bEncOff = Self.findBias(mil: jointMil, blobs: jointBlobs, afterWeight: wEncOff.name),
            let bPredOff = Self.findBias(mil: jointMil, blobs: jointBlobs, afterWeight: wPredOff.name)
        else { return nil }

        guard
            let embed = Self.weights(from: decBin, blobOffset: embedOff.offset, expectedCount: 8193 * 640),
            let wIH0 = Self.weights(from: decBin, blobOffset: lstmSpecs[0].wIH, expectedCount: 2560 * 640),
            let wHH0 = Self.weights(from: decBin, blobOffset: lstmSpecs[0].wHH, expectedCount: 2560 * 640),
            let b0 = Self.weights(from: decBin, blobOffset: lstmSpecs[0].bias, expectedCount: 2560),
            let wIH1 = Self.weights(from: decBin, blobOffset: lstmSpecs[1].wIH, expectedCount: 2560 * 640),
            let wHH1 = Self.weights(from: decBin, blobOffset: lstmSpecs[1].wHH, expectedCount: 2560 * 640),
            let b1 = Self.weights(from: decBin, blobOffset: lstmSpecs[1].bias, expectedCount: 2560),
            let wEnc = Self.readFloat32(from: jointBin, blobOffset: wEncOff.offset, expectedCount: 640 * 1024),
            let bEnc = Self.readFloat32(from: jointBin, blobOffset: bEncOff, expectedCount: 640),
            let wPred = Self.weights(from: jointBin, blobOffset: wPredOff.offset, expectedCount: 640 * 640),
            let bPred = Self.weights(from: jointBin, blobOffset: bPredOff, expectedCount: 640),
            let wOut = Self.weights(from: jointBin, blobOffset: wOutOff.offset, expectedCount: 8198 * 640),
            let bOut = Self.weights(from: jointBin, blobOffset: bOutOff.offset, expectedCount: 8198)
        else { return nil }

        files = [decBin, jointBin]
        self.embed = embed
        self.wIH0 = wIH0; self.wHH0 = wHH0; self.b0 = b0
        self.wIH1 = wIH1; self.wHH1 = wHH1; self.b1 = b1
        self.wEnc = wEnc; self.bEnc = bEnc
        self.wPred = wPred; self.bPred = bPred
        self.wOut = wOut; self.bOut = bOut
    }

    func resetState() { for p in [h0, c0, h1, c1] { memset(p, 0, Self.hiddenSize * 4) } }

    /// Batch-projects all `frames` of encoder output `[1024]` -> `encProj[frames, 640]` in one SGEMM call.
    func projectEncoder(base: UnsafePointer<Float>, frames: Int, hiddenStride: Int, timeStride: Int) {
        if encInput.count < frames * Self.encSize {
            encInput = [Float](repeating: 0, count: frames * Self.encSize)
            encProj = [Float](repeating: 0, count: frames * Self.hiddenSize)
        }
        // Pack frames into row-major [frames, 1024]
        encInput.withUnsafeMutableBufferPointer { dst in
            for t in 0..<frames {
                cblas_scopy(Int32(Self.encSize), base + t * timeStride, Int32(hiddenStride), dst.baseAddress! + t * Self.encSize, 1)
            }
        }
        // encProj[frames, 640] = encInput[frames, 1024] * wEnc^T[1024, 640]
        cblas_sgemm(
            CblasRowMajor, CblasNoTrans, CblasTrans,
            Int32(frames), Int32(Self.hiddenSize), Int32(Self.encSize),
            1.0,
            encInput, Int32(Self.encSize),
            wEnc, Int32(Self.encSize),
            0.0,
            &encProj, Int32(Self.hiddenSize)
        )
        // Add bEnc to each projected frame
        encProj.withUnsafeMutableBufferPointer { ep in
            bEnc.withUnsafeBufferPointer { b in
                for t in 0..<frames {
                    vDSP_vadd(ep.baseAddress! + t * Self.hiddenSize, 1, b.baseAddress!, 1, ep.baseAddress! + t * Self.hiddenSize, 1, vDSP_Length(Self.hiddenSize))
                }
            }
        }
    }

    /// Feeds one word piece to the word memory and updates `predProj`.
    func stepDecoder(token: Int) {
        let H = Self.hiddenSize
        wu_widen_f16(embed + max(0, min(token, Self.vocabSize - 1)) * H * 2, input, H)
        lstmStep(input, wIH0, wHH0, b0, h0, c0)
        lstmStep(h0, wIH1, wHH1, b1, h1, c1)
        wu_gemv_f16(wPred, h1, bPred, predProj, H, H, 0)
    }

    /// Gates lie in the order Core ML stores them: input, forget, output, candidate.
    private func lstmStep(_ x: UnsafePointer<Float>, _ wIH: Weights, _ wHH: Weights, _ bias: Weights,
                          _ h: UnsafeMutablePointer<Float>, _ c: UnsafeMutablePointer<Float>) {
        let H = Self.hiddenSize, G = Self.gateSize
        let g = gates
        wu_gemv_f16(wIH, x, bias, g, G, H, 0)
        wu_gemv_f16(wHH, h, nil, g, G, H, 1)
        var sig = Int32(3 * H), n = Int32(H), one: Float = 1
        vDSP_vneg(g, 1, g, 1, vDSP_Length(3 * H))
        vvexpf(g, g, &sig)
        vDSP_vsadd(g, 1, &one, g, 1, vDSP_Length(3 * H))
        vDSP_svdiv(&one, g, 1, g, 1, vDSP_Length(3 * H))
        vvtanhf(g + 3 * H, g + 3 * H, &n)
        vDSP_vmma(g + H, 1, c, 1, g, 1, g + 3 * H, 1, c, 1, vDSP_Length(H))   // c = f*c + i*z
        vvtanhf(h, c, &n)
        vDSP_vmul(g + 2 * H, 1, h, 1, h, 1, vDSP_Length(H))                   // h = o*tanh(c)
    }

    /// Runs the joint head for `frame`: fills `logits` and returns the best word piece and the best skip.
    func evalJoint(frame: Int) -> (token: Int, tokenLogit: Float, duration: Int) {
        let H = Self.hiddenSize
        encProj.withUnsafeBufferPointer { vDSP_vadd($0.baseAddress! + frame * H, 1, predProj, 1, jointHidden, 1, vDSP_Length(H)) }
        var zero: Float = 0
        vDSP_vthres(jointHidden, 1, &zero, jointHidden, 1, vDSP_Length(H))
        wu_gemv_f16(wOut, jointHidden, bOut, logits, Self.jointOutSize, H, 0)
        var best: Float = 0, at: vDSP_Length = 0, skip: Float = 0, skipAt: vDSP_Length = 0
        vDSP_maxvi(logits, 1, &best, &at, vDSP_Length(Self.vocabSize))
        vDSP_maxvi(logits + Self.vocabSize, 1, &skip, &skipAt, vDSP_Length(Self.durationCount))
        return (Int(at), best, Int(skipAt))
    }

    /// Softmax probability of `token` from the current `logits` buffer.
    func tokenProbability(token: Int, maxLogit: Float) -> Float {
        var negMax = -maxLogit, count = Int32(Self.vocabSize), sum: Float = 0
        vDSP_vsadd(logits, 1, &negMax, expScratch, 1, vDSP_Length(Self.vocabSize))
        vvexpf(expScratch, expScratch, &count)
        vDSP_sve(expScratch, 1, &sum, vDSP_Length(Self.vocabSize))
        return sum > 0 ? expScratch[token] / sum : 0
    }

    /// Top-K `(ids, logits)` from current `logits[0..<vocabSize]`. Only called when bias or script filter triggers.
    func topK(_ k: Int = 16) -> ([Int], [Float]) {
        var ids = [Int](repeating: 0, count: k)
        var vals = [Float](repeating: -.infinity, count: k)
        var minVal: Float = -.infinity
        var minPos = 0
        do {
            for i in 0..<Self.vocabSize {
                let v = logits[i]
                if v > minVal {
                    ids[minPos] = i
                    vals[minPos] = v
                    // Find new minimum in top-k
                    minVal = vals[0]; minPos = 0
                    for j in 1..<k where vals[j] < minVal {
                        minVal = vals[j]; minPos = j
                    }
                }
            }
        }
        let order = (0..<k).sorted { vals[$0] > vals[$1] }
        return (order.map { ids[$0] }, order.map { vals[$0] })
    }

    // MARK: - MIL & BlobFile v2 parsing

    private struct BlobRef { let name: String; let shape: String; let offset: UInt64 }
    private struct LstmSpec { let wIH: UInt64; let wHH: UInt64; let bias: UInt64 }

    private static func parseBlobs(mil: String) -> [BlobRef] {
        // Matches: tensor<fp16, [640, 1024]> varName = const()...BLOBFILE(...offset = tensor<uint64, []>(64))
        let pattern = #"tensor<fp(?:16|32),\s*(\[[^\]]+\])>\s*([A-Za-z0-9_]+)\s*=\s*const\([^;]+BLOBFILE\([^;]+offset\s*=\s*tensor<uint64,\s*\[\]>\((\d+)\)"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = mil as NSString
        return re.matches(in: mil, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges == 4, let off = UInt64(ns.substring(with: m.range(at: 3))) else { return nil }
            return BlobRef(name: ns.substring(with: m.range(at: 2)), shape: ns.substring(with: m.range(at: 1)), offset: off)
        }
    }

    private static func findOffset(blobs: [BlobRef], shape: String) -> BlobRef? {
        blobs.first { $0.shape == shape }
    }

    private static func findBias(mil: String, blobs: [BlobRef], afterWeight weightName: String) -> UInt64? {
        // Matches linear(bias = <biasName>, weight = <weightName>, ...)
        let pattern = #"linear\([^)]*bias\s*=\s*([A-Za-z0-9_]+)[^)]*weight\s*=\s*"# + NSRegularExpression.escapedPattern(for: weightName) + #"\b"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: mil, range: NSRange(location: 0, length: (mil as NSString).length)) else { return nil }
        let bName = (mil as NSString).substring(with: m.range(at: 1))
        return blobs.first { $0.name == bName }?.offset
    }

    private static func parseLstmSpecs(mil: String, blobs: [BlobRef]) -> [LstmSpec]? {
        let byName = Dictionary(uniqueKeysWithValues: blobs.map { ($0.name, $0.offset) })
        let pattern = #"=\s*lstm\(([^)]+)\)"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = mil as NSString
        var specs: [LstmSpec] = []
        for m in re.matches(in: mil, range: NSRange(location: 0, length: ns.length)) {
            let args = ns.substring(with: m.range(at: 1))
            func arg(_ key: String) -> String? {
                let p = "\\b" + key + #"\s*=\s*([A-Za-z0-9_]+)"#
                guard let r = try? NSRegularExpression(pattern: p),
                      let hit = r.firstMatch(in: args, range: NSRange(location: 0, length: (args as NSString).length)) else { return nil }
                return (args as NSString).substring(with: hit.range(at: 1))
            }
            guard let ihName = arg("weight_ih"), let hhName = arg("weight_hh"), let bName = arg("bias"),
                  let ih = byName[ihName], let hh = byName[hhName], let b = byName[bName] else { return nil }
            specs.append(LstmSpec(wIH: ih, wHH: hh, bias: b))
        }
        return specs
    }

    private static func weights(from data: Data, blobOffset: UInt64, expectedCount: Int) -> Weights? {
        data.withUnsafeBytes { raw -> Weights? in
            let off = Int(blobOffset)
            guard off >= 0, off + 24 <= raw.count, raw.loadUnaligned(fromByteOffset: off, as: UInt32.self) == 0xDEADBEEF,
                  raw.loadUnaligned(fromByteOffset: off + 4, as: UInt32.self) == 1,
                  raw.loadUnaligned(fromByteOffset: off + 8, as: UInt64.self) == UInt64(expectedCount * 2) else { return nil }
            let start = Int(raw.loadUnaligned(fromByteOffset: off + 16, as: UInt64.self))
            guard start >= 0, start + expectedCount * 2 <= raw.count else { return nil }
            return raw.baseAddress! + start
        }
    }

    private static func readFloat32(from data: Data, blobOffset: UInt64, expectedCount: Int) -> [Float]? {
        let off = Int(blobOffset)
        guard off >= 0, off + 64 <= data.count else { return nil }
        let (magic, dtype, sizeBytes, dataOffset): (UInt32, UInt32, UInt64, UInt64) = data.withUnsafeBytes { raw in
            let p = raw.baseAddress!.advanced(by: off)
            return (
                p.loadUnaligned(fromByteOffset: 0, as: UInt32.self),
                p.loadUnaligned(fromByteOffset: 4, as: UInt32.self),
                p.loadUnaligned(fromByteOffset: 8, as: UInt64.self),
                p.loadUnaligned(fromByteOffset: 16, as: UInt64.self)
            )
        }
        guard magic == 0xDEADBEEF else { return nil }
        let start = Int(dataOffset)
        let bytes = Int(sizeBytes)
        guard start >= 0, start + bytes <= data.count else { return nil }

        if dtype == 1 { // Float16
            guard bytes == expectedCount * 2 else { return nil }
            var out = [Float](repeating: 0, count: expectedCount)
            _ = data.withUnsafeBytes { raw in
                out.withUnsafeMutableBytes { dst in
                    var srcBuf = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: raw.baseAddress!.advanced(by: start)),
                                               height: 1, width: vImagePixelCount(expectedCount), rowBytes: bytes)
                    var dstBuf = vImage_Buffer(data: dst.baseAddress!, height: 1, width: vImagePixelCount(expectedCount), rowBytes: expectedCount * 4)
                    vImageConvert_Planar16FtoPlanarF(&srcBuf, &dstBuf, 0)
                }
            }
            return out
        } else if dtype == 2 { // Float32
            guard bytes == expectedCount * 4 else { return nil }
            var out = [Float](repeating: 0, count: expectedCount)
            _ = data.withUnsafeBytes { raw in
                out.withUnsafeMutableBytes { dst in
                    memcpy(dst.baseAddress!, raw.baseAddress!.advanced(by: start), bytes)
                }
            }
            return out
        }
        return nil
    }
}
