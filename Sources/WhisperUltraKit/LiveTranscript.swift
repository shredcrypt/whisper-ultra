import FluidAudio
import Foundation
import NaturalLanguage

/// Turns a growing recording into words, again and again while the person speaks.
///
/// For Cohere 2.0 Nano, completed ~11 s stretches are frozen at natural pauses with 4 s overlap and cached, so even a
/// 30–60 s talk only decodes the trailing ~4–14 s chunk at key-up. For Parakeet models, stretches freeze at pauses too.
/// Use from the speech thread only.
public final class LiveTranscript {
    public struct Word: Equatable, Codable, Sendable {
        public var text: String                 // with its punctuation, no spaces around it
        public var start: Double, end: Double   // seconds
        public var confidence: Float
        var kept = false                        // said on purpose, see `Stays`: no clean-up may take it out
        private enum CodingKeys: String, CodingKey { case text, start, end, confidence }
        public init(text: String, start: Double, end: Double, confidence: Float) {
            self.text = text; self.start = start; self.end = end; self.confidence = confidence
        }
    }

    private static let rate = 16_000
    private static let parakeetWindowMax = FastTdt.maxSamples - FastTdt.leadSteps * 1280
    private static let freezeAfter = 11 * rate
    private static let context = 2 * rate
    private static let cohereWindowSamples = Int(CohereAsrConfig.maxAudioSeconds) * rate   // 35 s encoder limit
    private static let cohereChunkMax = 14 * rate                                          // freeze once tail exceeds 14 s
    private static let cohereChunkLo = 8 * rate                                            // pause search start (+8 s)
    private static let cohereChunkHi = 11 * rate                                           // pause search end (+11 s)
    private static let cohereOverlapHalf = 2 * rate                                        // 4 s overlap around pause valley

    /// For the checks only: what every pass heard.
    public var trace: ((String) -> Void)?

    private let recognizer: SpeechEngine.Recognizer
    private let sound: SoundBuffer
    private let language: String
    private let among: [CohereAsrConfig.Language]       // only these are heard; empty: `language` counts
    private let traditional: Bool               // Chinese with the characters of Taiwan and Hong Kong
    private let cleanMode: Bool
    // Parakeet sliding-window state
    private var kept: [Word] = []
    private var base = 0
    private var cut = 0.0
    // Cohere window cache: completed windows decoded once and reused for the rest of the recording (including JA/ZH pause windows)
    private var cohereFrozen: [Range<Int>: (tokens: [Int], confs: [Float], muted: [Range<Int>])] = [:]
    private var muted: [Range<Int>] = []        // what the words so far leave out, because somebody else said it
    // Japanese and Chinese are written without spaces. Known at once when the language is chosen; with "Automatic" it is
    // seen in the first finished stretch.
    private var spaceless: Bool?
    private let mayChange: Bool                 // somebody may go on in Chinese after an English beginning
    /// Names to listen for. May arrive while the recording runs.
    public var hints: CohereHints?
    /// In a loud place: the sound as it was recorded, sample by sample the same as `sound`, from which the filter took the noise
    /// and some of the voice. What is final is read from both together, previews only from `sound`. Cohere only.
    public var original: SoundBuffer?
    private var readTogether = false            // the last pass did that
    private var doubted = false                 // the last preview was so unsure of its newest stretch that the filtered sound alone won't do

    public private(set) var words: [Word] = []
    public private(set) var readTo = 0
    public private(set) var passes = 0
    public private(set) var secondLooks = 0

    public init(recognizer: SpeechEngine.Recognizer, sound: SoundBuffer, language: String = "en", among: [String] = [], cleanMode: Bool = true, hints: CohereHints? = nil) {
        self.recognizer = recognizer
        self.hints = hints
        self.sound = sound
        let spoken = among.compactMap { CohereAsrConfig.Language(rawValue: Settings.normalizeLanguage($0)) }
        self.among = spoken
        self.language = spoken.isEmpty ? Settings.normalizeLanguage(language) : spoken.count == 1 ? spoken[0].rawValue : "auto"
        traditional = Chinese.wantsTraditional(language, among: among)
        self.cleanMode = cleanMode
        spaceless = ["ja", "zh"].contains(self.language) || (!spoken.isEmpty && spoken.allSatisfy(\.writesWithoutSpaces)) ? true
            : self.language == "auto" && (spoken.isEmpty || spoken.contains(where: \.writesWithoutSpaces)) ? nil : false
        mayChange = spaceless == nil
    }

    /// Convenience init for direct FastTdt tests.
    public convenience init(engine: FastTdt, sound: SoundBuffer, language: String = "en") {
        self.init(recognizer: .parakeet(engine), sound: sound, language: language)
    }

    /// Reads everything up to `end` and returns all words so far.
    @discardableResult
    public func pass(to end: Int, final: Bool, aborted: () -> Bool = { false }) throws -> [Word] {
        let now = sound.muted
        if now != muted {
            // Words that were heard before it was clear who said them must not come back from memory.
            if case .cohere = recognizer {} else { kept = []; base = 0; cut = 0; words = [] }
            muted = now; readTo = 0
        }
        switch recognizer {
        case .cohere(let models, let mel):
            return try passCohere(to: end, final: final, models: models, mel: mel, aborted: aborted)
        case .unified(let mgr):
            return try passUnified(to: end, final: final, manager: mgr, aborted: aborted)
        case .parakeet(let engine):
            return try passParakeet(to: end, final: final, engine: engine, aborted: aborted)
        }
    }

    // MARK: Cohere 2.0 Nano (pause-aligned frozen stretches with 4 s overlap)

    private func passCohere(to end: Int, final: Bool, models: CoherePipeline.LoadedModels, mel: CohereMelSpectrogram, aborted: () -> Bool) throws -> [Word] {
        guard end > 0 else { return words }
        let cohereLang: CohereAsrConfig.Language? = language == "auto" ? nil : CohereAsrConfig.Language(rawValue: language)
        let mode: CohereAsrConfig.TranscriptMode = cleanMode ? .clean : .verbatim
        var ranges = Self.coherePauseRanges(count: end, sound: sound, overlap: spaceless != true)
        var mergedTokens: [Int] = []
        var mergedConfs: [Float] = []
        var pieces: [(text: String, confidence: Float)] = []        // spaceless text, stretch by stretch
        var rangeIdx = 0

        while rangeIdx < ranges.count {
            let range = ranges[rangeIdx]
            defer { rangeIdx += 1 }
            if aborted() { throw CancellationError() }
            let winTokens: [Int]
            let winConfs: [Float]
            let isCompleted = rangeIdx < ranges.count - 1, silent = muted.filter { $0.overlaps(range) }.map { $0.clamped(to: range) }
            // Nothing but somebody else: silence, and a model that is given silence makes up words.
            if silent.reduce(0, { $0 + $1.count }) >= range.count - 3200 { continue }
            if isCompleted, let cached = cohereFrozen[range], SoundBuffer.apart(cached.muted, silent) <= 2400 {
                winTokens = cached.tokens
                winConfs = cached.confs
            } else {
                var x = sound.copy(range.lowerBound, range.upperBound)
                if x.isEmpty { continue }
                Self.level(&x, gaps: !silent.isEmpty)
                let res = try CoherePipeline.transcribeWindowSync(
                    audio: x, also: { final || isCompleted ? self.originals(range) : [] }, unsure: final && !isCompleted && doubted, models: models, language: cohereLang, transcriptMode: mode,
                    mel: mel, computeConfidences: true, hints: hints, among: languages(models), aborted: aborted)
                winTokens = res.tokenIds
                winConfs = res.confidences
                if !final, !isCompleted { doubted = winConfs.reduce(0, +) < 0.94 * Float(winConfs.count) }
                if isCompleted { cohereFrozen[range] = (winTokens, winConfs, silent) }
            }
            if spaceless == nil ? isCompleted : mayChange && spaceless == false && ranges.count > 1 {
                let first = CoherePipeline.detokenizeWords(winTokens, confidences: winConfs, vocabulary: models.vocabulary)
                if !first.isEmpty {
                    spaceless = Self.isSpaceless(first.map(\.text).joined())
                    if spaceless == true {
                        // Start over with stretches that don't overlap: matching the overlap needs words with spaces between them.
                        ranges = Self.coherePauseRanges(count: end, sound: sound, overlap: false)
                        cohereFrozen.removeAll(); mergedTokens = []; mergedConfs = []; pieces = []; rangeIdx = -1
                        continue
                    }
                }
            }
            if spaceless == true {
                pieces += CoherePipeline.detokenizeWords(winTokens, confidences: winConfs, vocabulary: models.vocabulary)
                continue
            }
            if mergedTokens.isEmpty {
                mergedTokens = winTokens
                mergedConfs = winConfs
            } else {
                let m = CoherePipeline.mergeTokensWithConfidences(
                    prefix: mergedTokens, prefixConf: mergedConfs,
                    suffix: winTokens, suffixConf: winConfs)
                if m.tokens.count == mergedTokens.count + winTokens.count, mergedConfs.count == mergedTokens.count, winConfs.count == winTokens.count, let cut = Self.sameWords(mergedTokens, winTokens, models.vocabulary) {
                    mergedTokens = Array(mergedTokens[..<cut.keep]) + winTokens[cut.skip...]
                    mergedConfs = Array(mergedConfs[..<cut.keep]) + winConfs[cut.skip...]
                } else {
                    mergedTokens = m.tokens
                    mergedConfs = m.confidences
                }
            }
        }
        let raw = spaceless == true ? Self.joinSpaceless(pieces)
            : Self.joinSpaceless(CoherePipeline.detokenizeWords(mergedTokens, confidences: mergedConfs, vocabulary: models.vocabulary))
        words = Self.placeWordsOnTimeline(language == "zh" || language == "auto" ? Chinese.written(raw, traditional: traditional) : raw, audioEnd: end, sound: sound)
        readTo = end; readTogether = final
        passes += 1
        trace?(String(format: "cohere 0–%.1f (%d win): ", Double(end) / Double(Self.rate), ranges.count) + words.map(\.text).joined(separator: " "))
        return words
    }

    /// The original sound as it is, a little faster and a little slower. The model stumbles over other words in each of them, so with the
    /// filtered one that makes four that correct each other.
    /// Only asked for where that one alone is not sure.
    private func originals(_ range: Range<Int>) -> [[Float]] {
        guard var x = original?.copy(range.lowerBound, range.upperBound, whole: true), x.count >= 1600 else { return [] }
        Self.hush(&x, as: sound.copy(range.lowerBound, range.upperBound))
        return [x, Self.stretched(x, by: 15.0 / 16), Self.stretched(x, by: 16.0 / 15)].map { var y = Array($0.prefix(Self.cohereWindowSamples)); Self.level(&y); return y }
    }
    /// Wherever the filter heard nobody, only what it left is there: that's where somebody else talks or sings. But not right next to the voice,
    /// whose first and last sounds the filter may have taken.
    public static func hush(_ x: inout [Float], as filtered: [Float]) {
        let closed = zip(Loudness.steps(x), Loudness.steps(filtered)).map { $1 < 0.25 * $0 }
        var i = 0
        while let from = closed[i...].firstIndex(of: true) {
            i = closed[from...].firstIndex(of: false) ?? closed.count
            let a = from == 0 ? 0 : from + beside, b = i == closed.count ? i : i - beside
            if a < b { x.replaceSubrange(a * 320..<b * 320, with: filtered[a * 320..<b * 320]) }
        }
    }
    static let beside = 10      // 0.2 s
    /// The same sound a little faster (`by` below 1) or slower, like a tape: every sample is worked out from the 16 around its place.
    public static func stretched(_ x: [Float], by: Double) -> [Float] {
        let half = 8, fine = 256, cut = min(1, by), last = x.count - 1
        // How much a sample counts at this distance: a sinc with soft ends, lower when samples move closer together.
        let weights = (0...half * fine).map { i -> Float in
            let d = Double(i) / Double(fine), a = .pi * d * cut
            return Float((i == 0 ? 1 : sin(a) / a) * (0.5 + 0.5 * cos(.pi * d / Double(half))) * cut)
        }
        return x.withUnsafeBufferPointer { x in weights.withUnsafeBufferPointer { w in
            (0..<Int(Double(x.count) * by)).map { i in
                let at = Double(i) / by, k = Int(at)
                var sum: Float = 0, j = max(0, k - half + 1)
                while j <= min(last, k + half) { sum += x[j] * w[Int(abs(at - Double(j)) * Double(fine) + 0.5)]; j += 1 }
                return sum
            }
        } }
    }

    /// The loudness the model likes, with a little silence where the sound begins or ends in the middle of speech.
    private static func level(_ x: inout [Float], gaps: Bool = false) {
        Loudness.normalise(&x, gaps: gaps)
        // Only pad edges that actually start or end right on speech (e.g. cold-mic immediate speech or abrupt key-up),
        // leaving clips with natural lead-in/tail untouched so Conformer alignment on faint whispers never shifts.
        let edgeWin = min(1600, x.count / 4)
        if edgeWin >= 320, x.count < cohereWindowSamples - 3200 {
            let clipRMS = x.withUnsafeBufferPointer { Loudness.rms($0.baseAddress!, $0.count) }
            let headRMS = x.withUnsafeBufferPointer { Loudness.rms($0.baseAddress!, edgeWin) }
            let tailRMS = x.withUnsafeBufferPointer { Loudness.rms($0.baseAddress! + (x.count - edgeWin), edgeWin) }
            let padHead = headRMS >= max(clipRMS * 0.25, 0.02) ? min(2560, cohereWindowSamples - x.count) : 0
            let padTail = tailRMS >= max(clipRMS * 0.25, 0.02) ? min(2560, cohereWindowSamples - x.count - padHead) : 0
            if padHead > 0 || padTail > 0 {
                // Gentle 8 ms fade on padded edge prevents a step click into the mel spectrogram.
                let fade = min(128, x.count / 4)
                if padHead > 0 { for i in 0..<fade { x[i] *= Float(i) / Float(fade) } }
                if padTail > 0 { for i in 0..<fade { x[x.count - 1 - i] *= Float(i) / Float(fade) } }
                var padded = [Float](repeating: 0, count: padHead + x.count + padTail)
                padded.replaceSubrange(padHead..<(padHead + x.count), with: x)
                x = padded
            }
        }
    }

    /// Made once for every choice of languages. Speech thread only.
    private func languages(_ models: CoherePipeline.LoadedModels) -> CohereLanguages? {
        guard !among.isEmpty else { return nil }
        if let l = Self.lastLanguages, l.languages == among { return l }
        let l = CohereLanguages(among, vocabulary: models.vocabulary); Self.lastLanguages = l
        return l
    }
    nonisolated(unsafe) private static var lastLanguages: CohereLanguages?

    /// Where two overlapping stretches say the same, when capitals or punctuation differ ("apples. Number two" and "apples, number two").
    /// Letters are compared, because the same word is cut into other pieces when it begins with a capital.
    static func sameWords(_ a: [Int], _ b: [Int], _ vocabulary: [Int: String]) -> (keep: Int, skip: Int)? {
        func letters(_ t: ArraySlice<Int>) -> [(at: Int, c: Character, last: Bool)] {
            t.indices.flatMap { i in
                let s = (vocabulary[t[i]] ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
                return s.enumerated().map { (i, $1, $0 == s.count - 1) }
            }
        }
        let x = letters(a.suffix(40)), y = letters(b.prefix(40))
        guard !x.isEmpty, !y.isEmpty else { return nil }
        var best = 0, end = (0, 0), row = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            var before = 0
            for j in 1...y.count {
                let old = row[j]
                row[j] = x[i - 1].c == y[j - 1].c ? before + 1 : 0
                if x[i - 1].last, y[j - 1].last, row[j] > best || (row[j] == best && best > 0 && i > end.0) { best = row[j]; end = (i, j) }
                before = old
            }
        }
        // Four seconds hold about 100 letters. Anything farther apart is somebody repeating themselves.
        guard best >= 14, x.count - end.0 + end.1 <= 100 else { return nil }
        return (x[end.0 - 1].at + 1, y[end.1 - 1].at + 1)
    }

    /// Deterministic pause-aligned windowing for Cohere talks over 14 s: finds the quietest 240 ms valley in
    /// `[start + 8 s, start + 11 s]` and overlaps 2 s on each side (4 s total overlap) so earlier stretches stay frozen
    /// across streaming passes and key-up only decodes the trailing 4–14 s tail.
    /// Without `overlap` (Japanese and Chinese) the stretches meet exactly in the middle of the pause and are simply put one after the other.
    public static func coherePauseRanges(count: Int, sound: SoundBuffer, overlap: Bool = true) -> [Range<Int>] {
        let half = overlap ? cohereOverlapHalf : 0
        if count <= cohereChunkMax { return [0..<count] }
        var out: [Range<Int>] = []
        var start = 0
        while start < count {
            if count - start <= cohereChunkMax {
                out.append(start..<count)
                break
            }
            let searchLo = start + cohereChunkLo
            let searchHi = start + cohereChunkHi
            var bestCut = start + (cohereChunkLo + cohereChunkHi) / 2
            let steps = Loudness.steps(sound.copy(searchLo, searchHi, whole: true))      // the same cuts, whoever is left out
            if steps.count >= 12 {
                var bestEnergy = Float.greatestFiniteMagnitude
                for i in 0...(steps.count - 12) {
                    var sum: Float = 0
                    for k in 0..<12 { sum += steps[i + k] }
                    if sum < bestEnergy { bestEnergy = sum; bestCut = searchLo + (i + 6) * 320 }
                }
            }
            let stop = min(count, bestCut + half)
            out.append(start..<stop)
            start = max(start + 6 * rate, bestCut - half)
        }
        return out
    }

    /// Kana, Han and their punctuation.
    static func isSpaceless(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        return (0x3000...0x30FF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v) || (0xFF00...0xFFEF).contains(v)
    }
    public static func isSpaceless(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter)
        return !letters.isEmpty && letters.filter(isSpaceless).count * 2 > letters.count
    }
    /// Pieces that meet in a script without spaces become one, so that no space ends up between them.
    static func joinSpaceless(_ raw: [(text: String, confidence: Float)]) -> [(text: String, confidence: Float)] {
        guard raw.count > 1 else { return raw }
        var out: [(text: String, confidence: Float)] = []
        for r in raw {
            if let l = out.last, let a = l.text.last, let b = r.text.first, isSpaceless(a), isSpaceless(b) {
                let n = Float(l.text.count), m = Float(r.text.count)
                out[out.count - 1] = (l.text + r.text, (l.confidence * n + r.confidence * m) / (n + m))
            } else { out.append(r) }
        }
        return out
    }

    /// Maps detokenized words evenly across the detected active speech span in `0..<audioEnd`.
    private static func placeWordsOnTimeline(_ raw: [(text: String, confidence: Float)], audioEnd: Int, sound: SoundBuffer) -> [Word] {
        guard !raw.isEmpty else { return [] }
        let totalDur = Double(audioEnd) / Double(rate)
        let steps = sound.steps(to: audioEnd)
        let sorted = steps.sorted()
        let floor = sorted.isEmpty ? 0 : sorted[sorted.count * 15 / 100]
        let peak = sorted.isEmpty ? 0 : sorted[sorted.count * 95 / 100]
        let thresh = max(0.0005, floor + max(0, peak - floor) * 0.15)
        let firstActive = steps.firstIndex(where: { $0 >= thresh }).map { Double($0) * 0.02 } ?? 0
        let lastActive = steps.lastIndex(where: { $0 >= thresh }).map { Double($0 + 1) * 0.02 } ?? totalDur
        let spanStart = min(firstActive, totalDur)
        let spanEnd = max(spanStart + 0.05, min(lastActive, totalDur))
        let totalChars = max(1, raw.reduce(0) { $0 + max(1, $1.text.count) })
        var cursor = spanStart
        var out: [Word] = []
        out.reserveCapacity(raw.count)
        for item in raw {
            let share = (spanEnd - spanStart) * Double(max(1, item.text.count)) / Double(totalChars)
            let wEnd = min(totalDur, cursor + max(0.04, share))
            out.append(Word(text: item.text, start: cursor, end: wEnd, confidence: item.confidence))
            cursor = wEnd
        }
        return out
    }

    // MARK: Parakeet Unified EN

    private func passUnified(to end: Int, final: Bool, manager: UnifiedAsrManager, aborted: () -> Bool) throws -> [Word] {
        let windowMax = 15 * Self.rate
        while true {
            if aborted() { throw CancellationError() }
            let stop = min(end, base + windowMax)
            var x = sound.copy(base, stop)
            if x.isEmpty { return words }
            Loudness.normalise(&x, gaps: !muted.isEmpty)
            let box = SyncBox<Result<UnifiedAsrManager.TranscriptionWithTimings, Error>>()
            let sem = DispatchSemaphore(value: 0)
            Task.detached(priority: .userInitiated) {
                do { box.value = .success(try await manager.transcribeWithTimings(x)) } catch { box.value = .failure(error) }
                sem.signal()
            }
            sem.wait()
            if aborted() { throw CancellationError() }
            let res = try box.value!.get()
            let offset = Double(base) / Double(Self.rate)
            let found = Self.wordsFromTimings(res.tokenTimings, offset: offset)
            let fresh = Self.join(kept, found.filter { $0.start >= cut })
            if stop < end || (!final && stop - base > Self.freezeAfter) {
                freeze(fresh, windowEnd: stop, mustMove: stop < end)
                if stop < end { continue }
                words = kept + Self.join(kept, fresh.filter { $0.start >= cut })
            } else {
                words = kept + fresh
            }
            readTo = end
            passes += 1
            return words
        }
    }

    private static func wordsFromTimings(_ tokens: [TokenTiming], offset: Double) -> [Word] {
        var out: [Word] = [], sum: Float = 0, n: Float = 0
        for t in tokens {
            let clean = t.token.replacingOccurrences(of: "\u{2581}", with: " ")
            let new = clean.hasPrefix(" ") || out.isEmpty
            let text = clean.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            if new {
                out.append(Word(text: text, start: offset + t.startTime, end: offset + t.endTime, confidence: t.confidence))
                sum = t.confidence; n = 1
            } else {
                out[out.count - 1].text += text
                out[out.count - 1].end = max(out[out.count - 1].end, offset + t.endTime)
                if !text.allSatisfy(\.isPunctuation) { sum += t.confidence; n += 1; out[out.count - 1].confidence = sum / n }
            }
        }
        return out
    }

    // MARK: Parakeet v3 (FastTdt)

    private func passParakeet(to end: Int, final: Bool, engine: FastTdt, aborted: () -> Bool) throws -> [Word] {
        while true {
            let stop = min(end, base + Self.parakeetWindowMax)
            var x = sound.copy(base, stop)
            if x.isEmpty { return words }
            Loudness.normalise(&x, gaps: !muted.isEmpty)
            let found = try look(at: x, engine: engine, final: final, aborted: aborted)
            let fresh = Self.join(kept, found.filter { $0.start >= cut })
            trace?(String(format: "%.1f–%.1f cut %.2f: ", Double(base) / 16_000, Double(stop) / 16_000, cut)
                + found.map { String(format: "%@@%.1f", $0.text, $0.start) }.joined(separator: " "))
            if stop < end || (!final && stop - base > Self.freezeAfter) {
                freeze(fresh, windowEnd: stop, mustMove: stop < end)
                if stop < end { continue }
                words = kept + Self.join(kept, fresh.filter { $0.start >= cut })
            } else {
                words = kept + fresh
            }
            readTo = end
            passes += 1
            return words
        }
    }

    private func look(at x: [Float], engine: FastTdt, final: Bool, aborted: () -> Bool) throws -> [Word] {
        let offset = Double(base) / Double(Self.rate), end = offset + Double(x.count) / Double(Self.rate)
        let memory = words.filter { $0.start >= offset + 0.15 && $0.end < end }
        let ways: [FastTdt.Look] = base == 0 ? [.normal, .lead] : [.lead, .hiss]
        let first = Self.words(try engine.transcribe(x, look: ways[0], aborted: aborted), offset: offset)
        let missing = Self.lost(first, memory, from: offset, to: end)
        guard !missing.isEmpty || (final && first.isEmpty && x.count > 9600) else { return first }
        let second = Self.words(try engine.transcribe(x, look: ways[1], aborted: aborted), offset: offset)
        secondLooks += 1
        if memory.isEmpty {
            guard !second.isEmpty else { return [] }
            let sure = second.map(\.confidence).reduce(0, +) / Float(second.count)
            if language == "en" {
                let real = second.filter { EnglishWords.contains($0.text.trimmingCharacters(in: .punctuationCharacters)) }.count
                return sure >= 0.85 && real * 3 >= second.count * 2 ? second : []
            }
            return sure >= 0.85 ? second : []
        }
        let best = second.count > first.count ? second : first
        return (best + Self.lost(best, memory, from: offset, to: end)).sorted { $0.start < $1.start }
    }

    static func lost(_ now: [Word], _ memory: [Word], from: Double, to: Double) -> [Word] {
        var out: [Word] = []
        for i in 0...now.count {
            let a = i == 0 ? from : now[i - 1].end, b = i == now.count ? to : now[i].start
            guard b - a > 0.7 else { continue }
            let inside = memory.filter { $0.start > a - 0.05 && $0.end < b + 0.05 && $0.start < b - 0.2 }
            if inside.count >= 2, inside.map(\.confidence).reduce(0, +) / Float(inside.count) > 0.6 { out += inside }
        }
        return out
    }

    private func freeze(_ fresh: [Word], windowEnd: Int, mustMove: Bool) {
        let endTime = Double(windowEnd) / Double(Self.rate), from = Double(base) / Double(Self.rate)
        var best = -1, bestScore = 0.0
        for i in 0..<max(0, fresh.count - 1) where fresh[i + 1].start > from + 4 && fresh[i + 1].start < endTime - 1.5 {
            var score = fresh[i + 1].start - fresh[i].end
            if let mark = fresh[i].text.last { score += ".?!".contains(mark) ? 0.4 : (mark == "," ? 0.15 : 0) }
            if score > bestScore || best < 0 { best = i; bestScore = score }
        }
        if best >= 0, mustMove || bestScore >= 0.16 {
            let next = fresh[best + 1].start
            cut = next - min(0.24, max(0.04, (next - fresh[best].start) / 2))
            kept += fresh[...best]
        } else if mustMove {
            cut = endTime - 1.5
            kept += fresh.filter { $0.start < cut }
        } else { return }
        base = max(base + 1280, (Int(cut * Double(Self.rate)) - Self.context) / 1280 * 1280)
    }

    static func join(_ kept: [Word], _ next: [Word]) -> [Word] {
        guard let last = kept.last, let first = next.first, first.start - last.start < 0.35,
              plain(first.text) == plain(last.text) else { return next }
        return Array(next.dropFirst())
    }
    private static func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    static func words(_ tokens: [FastTdt.Token], offset: Double) -> [Word] {
        var out: [Word] = [], sum: Float = 0, n: Float = 0
        for t in tokens {
            let new = t.piece.hasPrefix(" ") || out.isEmpty
            let text = t.piece.trimmingCharacters(in: .whitespaces)
            if new { out.append(Word(text: text, start: offset + t.start, end: offset + t.end, confidence: t.confidence)); sum = t.confidence; n = 1 }
            else {
                out[out.count - 1].text += text
                out[out.count - 1].end = max(out[out.count - 1].end, offset + (text.allSatisfy(\.isPunctuation) ? t.start : t.end))
                if !text.allSatisfy(\.isPunctuation) { sum += t.confidence; n += 1; out[out.count - 1].confidence = sum / n }
            }
        }
        return out.filter { !$0.text.isEmpty }
    }

    /// The last pass read exactly this much, and left out the same people.
    func isRead(to end: Int) -> Bool { readTo == end && sound.muted == muted && !owesOriginal }
    /// Only a preview so far, without the original sound.
    private var owesOriginal: Bool { if case .cohere = recognizer { return original != nil && !readTogether }; return false }
    /// True when the last pass already holds every word: the last word ended a while before that pass, and everything
    /// since then is far quieter than the voice. In a loud place this is never true, and one more pass is made.
    /// For Cohere (synthetic timeline), only reuse when <= 100 ms of new audio arrived since the last preview pass.
    public func isComplete(at end: Int) -> Bool {
        guard passes > 0, sound.muted == muted, !owesOriginal, let last = words.last, readTo <= end, end - readTo < 2 * Self.rate else { return false }
        if case .cohere = recognizer, end - readTo > 1600 { return false }
        guard Double(readTo) / Double(Self.rate) - last.end > 0.35 else { return false }
        let voice = Loudness.steps(sound.copy(Int(words[max(0, words.count - 12)].start * Double(Self.rate)), Int(last.end * Double(Self.rate)) + 1600)).sorted()
        guard voice.count > 10 else { return false }
        let loud = voice[voice.count * 8 / 10]
        let after = Loudness.steps(sound.copy(Int(last.end * Double(Self.rate)) + 4000, end))
        return !after.isEmpty && after.max()! < loud * 0.12
    }

    /// Is most of it the same few words three times in a row? Together with low confidence that is a model stuck in noise.
    private static func repeats(_ words: [Word]) -> Bool {
        let w = words.map { $0.text.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        for n in 3...16 where n * 3 <= w.count {
            var run = 0
            for i in n..<w.count {
                run = w[i] == w[i - n] ? run + 1 : 0
                if run >= 2 * n, (run + n) * 2 >= w.count { return true }
            }
        }
        return false
    }
    /// Café chatter and hiss sometimes come out as a stray word or two, or as a scrap of another language. Real speech is
    /// almost always surer than that. The confidence floor applies at ANY length so long background chatter is never typed.
    /// `among`: the languages that are spoken here, when there is more than one.
    public static func isNoise(_ words: [Word], language: String, among: [String] = [], known custom: Set<String> = []) -> Bool {
        guard !words.isEmpty else { return false }
        let mean = words.map(\.confidence).reduce(0, +) / Float(words.count)
        if mean < (words.count == 1 ? 0.55 : 0.48) { return true }
        if mean < 0.7, repeats(words) { return true }
        let spoken = Set((among.isEmpty ? [language] : among).map(Settings.normalizeLanguage))
        guard words.count <= 10, spoken.contains("en"), mean < 0.90, !words.contains(where: { $0.text.contains(where: isSpaceless) }) else { return false }
        let known = words.filter {
            let bare = $0.text.trimmingCharacters(in: .punctuationCharacters)
            return EnglishWords.contains(bare) || custom.contains(bare.lowercased())
        }.count
        guard known * 3 <= words.count * 2 else { return false }
        let guess = NLLanguageRecognizer()
        guess.languageConstraints = [.english, .french, .spanish, .italian, .portuguese, .german, .dutch]
        guess.processString(words.map(\.text).joined(separator: " "))
        let best = guess.languageHypotheses(withMaximum: 1).first
        return best.map { !spoken.contains($0.key.rawValue) && $0.value > 0.8 } ?? false
    }
}
