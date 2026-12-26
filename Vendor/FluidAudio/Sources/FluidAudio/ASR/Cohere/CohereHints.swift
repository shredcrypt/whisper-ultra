import Accelerate
import Foundation

/// Names and terms from the person's own dictionary, tried out inside the decoder.
///
/// The model writes the likeliest common word ("famous") for a rare name ("Pamance") even when it hears the
/// difference. Wherever a listed name could start, the decoder is made to spell it, and the model's own probabilities
/// say how well every piece fits the sound. Only a name that fits from start to end is kept. Otherwise decoding goes
/// back to that place and on with the model's own choice, so without a match the text is the same as without a list.
public struct CohereHints: Sendable {
    /// How unlikely a whole name may be, as the sum of -ln(probability) over its pieces. Measured on 650 recordings:
    /// true names mostly stay below it, and ordinary speech, even in a loud café, almost never gets there.
    public static let listed: Float = 7.5
    /// Up to here a listed name still counts when no single piece is really contradicted by the sound and the model
    /// carries on confidently behind it. A wrong name fails one of the two.
    static let stretch: Float = 9.5, worstPiece: Float = 6.2, surely: Float = 0.6
    /// For words that merely happen to be on the screen.
    public static let nearby: Float = 5
    static let short: Float = 4, first: Float = 6, second: Float = 0.7

    struct Term: Sendable { let text: String, tokens: [Int], limit: Float }
    let terms: [Term]
    let vocabulary: [Int: String]

    /// Turns names into the model's pieces. Making one takes a few milliseconds, so it is kept.
    public final class Speller: Sendable {
        let vocabulary: [Int: String], ids: [String: Int]
        public init(vocabulary: [Int: String]) {
            self.vocabulary = vocabulary
            ids = Dictionary(vocabulary.map { ($1, $0) }, uniquingKeysWith: min)
        }
        /// Byte-pair encoding the way SentencePiece does it: pieces were numbered in the order they were learned,
        /// so the neighbours whose joint piece has the lowest number are joined first. `nil` when a letter is unknown.
        public func encode(_ text: String) -> [Int]? {
            var parts = ("▁" + text.split(separator: " ").joined(separator: "▁")).map(String.init)
            while parts.count > 1 {
                var best = Int.max, at = -1
                for i in 0..<(parts.count - 1) {
                    if let id = ids[parts[i] + parts[i + 1]], id < best { best = id; at = i }
                }
                if at < 0 { break }
                parts[at] += parts.remove(at: at + 1)
            }
            let out = parts.compactMap { ids[$0] }
            return out.count == parts.count && out.count <= 16 ? out : nil
        }
    }

    /// `nil` when there is nothing to listen for.
    public init?(listed: [String], nearby: [String] = [], speller: Speller) {
        var seen: Set<String> = [], list: [Term] = []
        for (names, limit) in [(listed, Self.stretch), (nearby, Self.nearby)] {
            for n in names where seen.insert(n.lowercased()).inserted {
                guard let t = speller.encode(n) else { continue }
                list.append(Term(text: n, tokens: t, limit: n.filter { $0.isLetter || $0.isNumber }.count <= 3 ? min(limit, Self.short) : limit))
            }
        }
        if list.isEmpty { return nil }
        terms = list; vocabulary = speller.vocabulary
    }

    /// One place in the text where a name is being tried.
    struct Trial {
        var spelled: [Int]                          // pieces given to the decoder so far
        var candidates: [Int]                       // terms that start with those pieces
        var other: (token: Int, cost: Float)?       // a second first piece, if this one does not fit
        var cost: Float
        var confidences: [Float]
        let from: Int, own: Int, ownConfidence: Float   // the place, and what the model wanted there
    }
    enum Move {
        case own                                    // nothing to try, or nothing fits: the model's own choice
        case feed(Int)                              // give the decoder this piece next
        case back(to: Int, token: Int, confidence: Float, accepted: [(Int, Float)])
        case retry(to: Int, token: Int)
    }

    /// Called after every step with the logits, the model's own choice and its probability.
    func next(_ trial: inout Trial?, logits: [Float], own: Int, ownConfidence: Float, step: Int, stepsLeft: Int) -> Move {
        let top = vDSP.maximum(logits), base = -log(max(ownConfidence, 1e-9))
        func cost(_ token: Int) -> Float { base + top - logits[token] }
        let piece = vocabulary[own] ?? ""

        guard var t = trial else {
            guard piece.first == "▁" else { return .own }        // names start where a word starts
            var a: (token: Int, cost: Float)?, b = a
            for term in terms where term.tokens.count < stepsLeft {
                let k = term.tokens[0], c = cost(k)
                if c > min(Self.first, term.limit) || k == a?.token || k == b?.token { continue }
                if c < a?.cost ?? .infinity { b = a; a = (k, c) } else if c < b?.cost ?? .infinity { b = (k, c) }
            }
            guard let a else { return .own }
            trial = begin(a, other: b, from: step, own: own, ownConfidence: ownConfidence)
            return .feed(a.token)
        }

        let n = t.spelled.count
        let whole = t.candidates.first { terms[$0].tokens.count == n }
        // Longer names go first ("Claude Code" before "Claude"), as long as the next piece is likely.
        var best: (term: Int, cost: Float)?
        for i in t.candidates where terms[i].tokens.count > n {
            let c = cost(terms[i].tokens[n])
            if t.cost + c <= terms[i].limit, c < best?.cost ?? .infinity, whole == nil || c < Self.second { best = (i, c) }
        }
        if let best, stepsLeft > 1 {
            let token = terms[best.term].tokens[n]
            t.spelled.append(token); t.cost += best.cost; t.confidences.append(exp(-best.cost))
            t.candidates = t.candidates.filter { terms[$0].tokens.count > n && terms[$0].tokens[n] == token }
            trial = t
            return .feed(token)
        }
        func fits(_ limit: Float) -> Bool {
            if t.cost <= min(limit, Self.listed) { return true }
            return t.cost <= limit && ownConfidence >= Self.surely && -log(max(t.confidences.min() ?? 0, 1e-9)) <= Self.worstPiece
        }
        // The whole name is spelled, and something new has to start behind it ("Pamances" is not "Pamance", "Claude's" is).
        if let whole, fits(terms[whole].limit), piece.first.map({ !$0.isLetter && !$0.isNumber }) ?? true || piece == "s" {
            trial = nil
            return .back(to: step, token: own, confidence: ownConfidence, accepted: Array(zip(t.spelled, t.confidences)))
        }
        if let o = t.other {
            trial = begin(o, other: nil, from: t.from, own: t.own, ownConfidence: t.ownConfidence)
            return .retry(to: t.from, token: o.token)
        }
        trial = nil
        return .back(to: t.from, token: t.own, confidence: t.ownConfidence, accepted: [])
    }

    private func begin(_ f: (token: Int, cost: Float), other: (token: Int, cost: Float)?, from: Int, own: Int, ownConfidence: Float) -> Trial {
        Trial(spelled: [f.token], candidates: terms.indices.filter { terms[$0].tokens[0] == f.token }, other: other, cost: f.cost,
              confidences: [exp(-f.cost)], from: from, own: own, ownConfidence: ownConfidence)
    }
}
