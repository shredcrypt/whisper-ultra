import Accelerate
import Foundation

/// The small network behind `Tidy` (an ELECTRA of 14 million numbers), worked out directly on the processor. The file is mapped and its
/// numbers are widened one layer at a time, so it needs next to no memory, opens at once and never has to be prepared by the system.
final class TidyReader {
    private struct Header: Decodable { let layers, width, small, inner, heads: Int; let at: [String: Int]; let pieces: [String] }
    let pieces: [String: Int32]
    private let file: Data, h: Header, start: Int
    private var wide: [Float]

    init?(_ url: URL) {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count > 10, d.prefix(6) == Data("TIDY1\n".utf8) else { return nil }
        let n = d.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 6, as: UInt32.self)) }
        guard 10 + n < d.count, let h = try? JSONDecoder().decode(Header.self, from: d.subdata(in: 10..<(10 + n))) else { return nil }
        // Every table has to be inside the file.
        guard h.at.count == 10 + h.layers * 22, h.at.values.allSatisfy({ $0 >= 0 && 10 + n + $0 < d.count }), let end = h.at["out+"], 10 + n + end + 16 <= d.count else { return nil }
        file = d; self.h = h; start = 10 + n
        pieces = Dictionary(h.pieces.enumerated().map { ($1, Int32($0)) }, uniquingKeysWith: { a, _ in a })
        wide = [Float](repeating: 0, count: h.width * h.inner)
    }

    /// The chances of the four marks for every piece, one after the other. At most 192 pieces.
    func read(_ ids: [Int32]) -> [Float] {
        file.withUnsafeBytes { raw in
            let base = raw.baseAddress! + start, n = ids.count, w = h.width
            func floats(_ name: String) -> UnsafePointer<Float> { (base + h.at[name]!).assumingMemoryBound(to: Float.self) }
            /// y = x · Wᵀ + b for all pieces at once
            func times(_ name: String, _ x: [Float], _ from: Int, _ to: Int) -> [Float] {
                let q = (base + h.at[name]!).assumingMemoryBound(to: Int8.self), f = floats(name + "*"), b = floats(name + "+")
                var y = [Float](repeating: 0, count: n * to)
                wide.withUnsafeMutableBufferPointer { p in
                    vDSP_vflt8(q, 1, p.baseAddress!, 1, vDSP_Length(from * to))
                    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(n), Int32(to), Int32(from), 1, x, Int32(from), p.baseAddress!, Int32(from), 0, &y, Int32(to))
                }
                y.withUnsafeMutableBufferPointer { y in for i in 0..<n { let r = y.baseAddress! + i * to; vDSP_vma(r, 1, f, 1, b, 1, r, 1, vDSP_Length(to)) } }
                return y
            }
            func level(_ x: inout [Float], _ size: Int, _ name: String, _ shift: String) {
                let g = floats(name), b = floats(shift)
                x.withUnsafeMutableBufferPointer { x in
                    for i in 0..<n {
                        let r = x.baseAddress! + i * size
                        var mean: Float = 0, square: Float = 0
                        vDSP_meanv(r, 1, &mean, vDSP_Length(size)); var minus = -mean
                        vDSP_vsadd(r, 1, &minus, r, 1, vDSP_Length(size)); vDSP_measqv(r, 1, &square, vDSP_Length(size))
                        var by = 1 / (square + 1e-12).squareRoot()
                        vDSP_vsmul(r, 1, &by, r, 1, vDSP_Length(size)); vDSP_vma(r, 1, g, 1, b, 1, r, 1, vDSP_Length(size))
                    }
                }
            }
            func soft(_ r: UnsafeMutablePointer<Float>, _ size: Int) {
                var top: Float = 0, sum: Float = 0, c = Int32(size)
                vDSP_maxv(r, 1, &top, vDSP_Length(size)); var minus = -top
                vDSP_vsadd(r, 1, &minus, r, 1, vDSP_Length(size)); vvexpf(r, r, &c)
                vDSP_sve(r, 1, &sum, vDSP_Length(size)); vDSP_vsdiv(r, 1, &sum, r, 1, vDSP_Length(size))
            }
            // The words and their places
            let words = (base + h.at["words"]!).assumingMemoryBound(to: Int8.self), by = floats("words*"), places = floats("places")
            var x = [Float](repeating: 0, count: n * h.small)
            for i in 0..<n {
                let id = Int(ids[i])
                for k in 0..<h.small { x[i * h.small + k] = Float(words[id * h.small + k]) * by[id] + places[i * h.small + k] }
            }
            level(&x, h.small, "n0", "b0")
            x = times("up", x, h.small, w)
            let each = w / h.heads, scale = 1 / Float(each).squareRoot()
            var look = [Float](repeating: 0, count: n * n)
            for l in 0..<h.layers {
                let q = times("\(l)q", x, w, w), k = times("\(l)k", x, w, w), v = times("\(l)v", x, w, w)
                var mix = [Float](repeating: 0, count: n * w)
                for a in 0..<h.heads {
                    q.withUnsafeBufferPointer { q in k.withUnsafeBufferPointer { k in v.withUnsafeBufferPointer { v in look.withUnsafeMutableBufferPointer { s in mix.withUnsafeMutableBufferPointer { m in
                        let o = a * each, N = Int32(n), W = Int32(w), E = Int32(each)
                        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, N, N, E, scale, q.baseAddress! + o, W, k.baseAddress! + o, W, 0, s.baseAddress!, N)
                        for i in 0..<n { soft(s.baseAddress! + i * n, n) }
                        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, N, E, N, 1, s.baseAddress!, N, v.baseAddress! + o, W, 0, m.baseAddress! + o, W)
                    } } } } }
                }
                x = vDSP.add(x, times("\(l)o", mix, w, w)); level(&x, w, "\(l)n1", "\(l)n1+")
                // GELU, with tanh: x / 2 · (1 + tanh(√(2/π) · (x + 0.044715 x³)))
                var y = times("\(l)f", x, w, h.inner)
                var t = vDSP.multiply(vDSP.add(1, vDSP.multiply(0.044715, vDSP.square(y))), vDSP.multiply(Float(0.7978845608), y))
                var c = Int32(t.count); vvtanhf(&t, t, &c)
                y = vDSP.multiply(vDSP.multiply(0.5, y), vDSP.add(1, t))
                x = vDSP.add(x, times("\(l)g", y, h.inner, w)); level(&x, w, "\(l)n2", "\(l)n2+")
            }
            var out = [Float](repeating: 0, count: n * 4)
            cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(n), 4, Int32(w), 1, x, Int32(w), floats("out"), Int32(w), 0, &out, 4)
            let b = floats("out+")
            out.withUnsafeMutableBufferPointer { o in for i in 0..<n { let r = o.baseAddress! + i * 4; vDSP_vadd(r, 1, b, 1, r, 1, 4); soft(r, 4) } }
            return out
        }
    }
}
