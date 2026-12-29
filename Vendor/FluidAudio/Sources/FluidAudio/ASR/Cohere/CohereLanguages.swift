import Foundation

/// The languages somebody speaks: only these are heard. The model names the language it hears before it writes the first word,
/// so the choice between them costs nothing. Only when two of them are nearly as likely are both read, and the surer text is taken.
///
/// Letters none of them is written with are never written, whatever the model thinks.
public final class CohereLanguages: @unchecked Sendable {
    public let languages: [CohereAsrConfig.Language]
    let banned: [Bool]
    /// Closer than this (in logits) and both are read.
    static let close: Float = 3

    public init(_ languages: [CohereAsrConfig.Language], vocabulary: [Int: String]) {
        self.languages = languages
        var b = [Bool](repeating: false, count: (vocabulary.keys.max() ?? -1) + 1)
        for (id, piece) in vocabulary where id >= 0 { b[id] = !Self.canWrite(piece, languages) }
        banned = b
    }

    /// Can this piece stand in a text in one of these languages? English words, digits and marks can stand in all of them.
    public static func canWrite(_ piece: String, _ languages: [CohereAsrConfig.Language]) -> Bool {
        if piece.hasPrefix("<|") { return true }
        // A piece that is only one byte of a character.
        if piece.count == 6, piece.hasPrefix("<0x"), piece.hasSuffix(">"), let byte = UInt8(piece.dropFirst(3).prefix(2), radix: 16) {
            switch byte {
            case 0xCE, 0xCF: return languages.contains(.greek)
            case 0xD0, 0xD1: return false
            case 0xD8...0xDB: return languages.contains(.arabic)
            case 0xE3...0xE9: return languages.contains(.chinese) || languages.contains(.japanese)
            case 0xEA...0xED: return languages.contains(.korean)
            default: return true
            }
        }
        return piece.unicodeScalars.allSatisfy { s in
            switch s.value {
            case 0x3041...0x30FA, 0x30FD...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9D: languages.contains(.japanese)
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF: languages.contains(.chinese) || languages.contains(.japanese)
            case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: languages.contains(.korean)
            case 0x0370...0x03FF, 0x1F00...0x1FFF: languages.contains(.greek)
            case 0x0600...0x06FF, 0x0750...0x077F, 0xFB50...0xFDFF, 0xFE70...0xFEFC: languages.contains(.arabic)
            case 0x0400...0x052F, 0x0590...0x05FF, 0x0900...0x10FF: false
            case 0x1EA0...0x1EF9, 0x01A0, 0x01A1, 0x01AF, 0x01B0: languages.contains(.vietnamese)
            case 0xBF, 0xA1: languages.contains(.spanish)
            case 0xDF, 0x1E9E: languages.contains(.german)
            default: true
            }
        }
    }

    /// The likeliest of the languages, and the next one when it is nearly as likely.
    func choice(_ logits: [Float]) -> (first: CohereAsrConfig.Language, close: CohereAsrConfig.Language?) {
        let r = languages.map { ($0, $0.tokenId < logits.count ? logits[$0.tokenId] : -.infinity) }.sorted { $0.1 > $1.1 }
        return (r[0].0, r.count > 1 && r[0].1 - r[1].1 < Self.close ? r[1].0 : nil)
    }
    /// Of two readings of the same sound the surer one is taken. But when both languages were spoken in it, one reading may have left
    /// a sentence out, and is no less sure of the rest: then the one that has clearly more in it is taken.
    public static func isBetter(_ a: (text: String, confidences: [Float]), than b: (text: String, confidences: [Float])) -> Bool {
        func sure(_ c: [Float]) -> Float { c.isEmpty ? 0 : exp(c.reduce(0) { $0 + log(max(1e-6, $1)) } / Float(c.count)) }
        // About the time it takes to say it: 8 characters of Chinese take as long as 5 English words.
        func length(_ t: String) -> Float {
            let han = t.unicodeScalars.count { (0x3041...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) }
            let words = t.unicodeScalars.split { !$0.properties.isAlphabetic && $0 != "'" && $0 != "’" || (0x3041...0x9FFF).contains($0.value) }.count
            return Float(han) / 1.6 + Float(words)
        }
        let x = (sure(a.confidences), length(a.text)), y = (sure(b.confidences), length(b.text))
        if x.0 > 0.7, x.1 >= y.1 * 1.3 + 2 { return true }
        if y.0 > 0.7, y.1 >= x.1 * 1.3 + 2 { return false }
        return x.0 > y.0
    }
    /// The best piece that may be written.
    func best(_ logits: UnsafePointer<Float>, count: Int) -> (Int, Float)? {
        var at = -1, top = -Float.infinity
        for i in 0..<count where logits[i] > top && !(i < banned.count && banned[i]) { top = logits[i]; at = i }
        return at < 0 ? nil : (at, top)
    }
}
