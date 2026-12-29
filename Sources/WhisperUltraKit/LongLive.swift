import Foundation

/// The live text, cleaned up. In a long dictation the beginning does not change any more, so only the last few hundred words are gone through again:
/// the key would wait for it. The final text is always cleaned up as a whole.
public struct LongLive {
    private var early: [String] = [], cleaned: [LiveTranscript.Word] = []
    public init() {}
    public mutating func shown(_ words: [LiveTranscript.Word], _ pol: Polish) -> [LiveTranscript.Word] {
        if words.count < early.count || !zip(early, words).allSatisfy({ $0 == $1.text }) { early = []; cleaned = [] }
        while words.count - early.count > 300 {
            let a = early.count
            let end = (a + 50..<a + 150).last { words[$0].text.last.map { ".!?".contains($0) } ?? false }.map { $0 + 1 } ?? a + 150
            cleaned += pol.run(Array(words[a..<end])); early += words[a..<end].map(\.text)
        }
        return early.isEmpty ? pol.run(words) : cleaned + pol.run(Array(words[early.count...]))
    }
}
