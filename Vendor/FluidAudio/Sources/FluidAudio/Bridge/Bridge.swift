import Foundation

/// Minimal stable public bridge exposing FluidAudio's internal vocabulary bias and language script
/// filter to `WhisperUltraKit`, so `FluidAudio` compiles once and never rebuilds during Whisper Ultra iteration.
public final class VocabularyBias {
    private let inner: NemotronVocabularyBias

    /// `nil` when none of the terms can be used.
    public init?(terms: [CustomVocabularyTerm], tdtVocabulary: [Int: String]) {
        guard let bias = NemotronVocabularyBias(terms: terms, tdtVocabulary: tdtVocabulary) else { return nil }
        inner = bias
    }

    public func resetMatchState() {
        inner.resetMatchState()
    }

    public func observe(_ tokenId: Int) {
        inner.observe(tokenId)
    }

    public func pick(
        label: Int,
        topKIds: [Int],
        topKLogits: [Float],
        blankId: Int,
        allowed: (Int) -> Bool
    ) -> (token: Int, probability: Float)? {
        inner.pick(label: label, topKIds: topKIds, topKLogits: topKLogits, blankId: blankId, allowed: allowed)
    }
}

public func tokenMatchesLanguage(_ piece: String, language: Language) -> Bool {
    TokenLanguageFilter.matches(piece, language: language)
}
