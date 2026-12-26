import CoreML
import FluidAudio
import Foundation
import Synchronization

/// Gets the speech model onto this Mac and into memory. The model itself only runs on `thread`.
public final class SpeechEngine: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case missing, downloading(Double), loading, ready, asleep, failed(String)
    }
    public enum Recognizer {
        case cohere(CoherePipeline.LoadedModels, CohereMelSpectrogram)
        case unified(UnifiedAsrManager)
        case parakeet(FastTdt)
    }

    public let thread = SpeechThread()
    /// Only on `thread`.
    private(set) var recognizer: Recognizer? { didSet { hears.store(recognizer != nil, ordering: .relaxed); speller = nil; hintCache = nil } }
    /// A model is in memory. While another one downloads, that is still the old one.
    let hears = Atomic<Bool>(false)
    public var engineForChecks: Recognizer? { recognizer }
    private let lock = NSLock()
    private var _state = State.missing
    public private(set) var state: State {
        get { lock.withLock { _state } }
        set { lock.withLock { _state = newValue }; onState?(newValue) }
    }
    public var onState: ((State) -> Void)?
    private var loaded: (SpeechModel, Hardware)?
    private var lastActiveAt: Double = 0
    private var ticket = 0
    private var misses: [SpeechModel: Int] = [:]     // times in a row each model did not start

    public init() {}

    public static var modelsBase: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("FluidAudio", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    public static func folder(_ m: SpeechModel) -> URL {
        switch m {
        case .cohere2Nano:
            return modelsBase.appendingPathComponent(CohereAsrConfig.Model.transcribe2Nano.repo.folderName)
        case .unified:
            return modelsBase.appendingPathComponent(UnifiedModelFamily.parakeetEnglish.repo.folderName)
        case .v3:
            return AsrModels.defaultCacheDirectory(for: .v3)
        }
    }

    public static func isDownloaded(_ m: SpeechModel) -> Bool {
        let dir = folder(m)
        let fm = FileManager.default
        switch m {
        case .cohere2Nano:
            let hasEnc = fm.fileExists(atPath: dir.appendingPathComponent(ModelNames.CohereTranscribe.encoderV3CompiledFile).path)
                || fm.fileExists(atPath: dir.appendingPathComponent(ModelNames.CohereTranscribe.encoderCompiledFile).path)
            let hasDec = fm.fileExists(atPath: dir.appendingPathComponent(CoherePipeline.DecoderVariant.v5Int8.compiledFileName).path)
                || fm.fileExists(atPath: dir.appendingPathComponent(CoherePipeline.DecoderVariant.v5.compiledFileName).path)
            let hasCross = fm.fileExists(atPath: dir.appendingPathComponent(ModelNames.CohereTranscribe.crossKVCompiledFile).path)
            let hasVocab = fm.fileExists(atPath: dir.appendingPathComponent("vocab.json").path)
            return hasEnc && hasDec && hasCross && hasVocab
        case .unified:
            let fam = UnifiedModelFamily.parakeetEnglish
            let req = [fam.offlineEncoderFile(precision: .int8), fam.decoderFile, fam.jointDecisionFile, fam.vocab]
            return req.allSatisfy { fm.fileExists(atPath: dir.appendingPathComponent($0).path) }
        case .v3:
            return AsrModels.modelsExist(at: dir, version: .v3)
        }
    }

    public static func size(_ m: SpeechModel) -> Int {
        let e = FileManager.default.enumerator(at: folder(m), includingPropertiesForKeys: [.fileSizeKey])
        var n = 0
        while let u = e?.nextObject() as? URL { n += (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        return n
    }

    /// Downloads if needed, loads, and runs one silent pass so that the first real one is fast.
    public func prepare(_ s: Settings) {
        let mine = lock.withLock { ticket += 1; return ticket }
        Task.detached(priority: .userInitiated) { [self] in
            do {
                let reset = lock.withLock {
                    guard misses[s.model, default: 0] >= 2 else { return false }
                    misses[s.model] = 0; return true
                }
                if reset {
                    Log.write("model: would not start twice, downloading it afresh")
                    try? Self.delete(s.model)
                }
                if !Self.isDownloaded(s.model) {
                    state = .downloading(0)
                    Log.write("model: downloading \(s.model.rawValue)")
                    try await Self.download(s.model) { [weak self] p in
                        self?.state = .downloading(min(0.99, p))
                    }
                }
                guard lock.withLock({ ticket == mine }) else { return }
                thread.run { [self] in load(s) }
            } catch {
                Log.write("model: download failed (\(error))")
                state = .failed(later("The speech model could not be downloaded. Check the internet connection, then press Try Again."))
            }
        }
    }

    private static func download(_ m: SpeechModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        switch m {
        case .cohere2Nano:
            try await ModelHub.download(
                CohereAsrConfig.Model.transcribe2Nano.repo,
                to: modelsBase,
                variant: "base"
            ) { p in progress(p.fractionCompleted) }
        case .unified:
            let fam = UnifiedModelFamily.parakeetEnglish
            try await ModelHub.download(
                fam.repo,
                to: modelsBase,
                variant: "offline"
            ) { p in progress(p.fractionCompleted) }
        case .v3:
            _ = try await AsrModels.download(version: .v3) { p in progress(p.fractionCompleted) }
        }
    }

    /// On `thread`. Loads again after `unload`, too.
    func load(_ s: Settings) {
        if recognizer != nil, let l = loaded, l == (s.model, s.hardware) { configure(s); state = .ready; return }
        state = .loading
        recognizer = nil
        let t = nowMs()
        do {
            let units: MLComputeUnits = switch s.hardware { case .auto: .cpuAndNeuralEngine; case .gpu: .cpuAndGPU; case .cpu: .cpuOnly }
            let loadedModel: Recognizer
            switch s.model {
            case .cohere2Nano:
                let dir = Self.folder(.cohere2Nano)
                let box = SyncBox<Result<CoherePipeline.LoadedModels, Error>>()
                let sem = DispatchSemaphore(value: 0)
                Task.detached(priority: .userInitiated) {
                    do {
                        let m = try await CoherePipeline.loadModels(
                            encoderDir: dir, decoderDir: dir, vocabDir: dir,
                            model: .transcribe2Nano, computeUnits: units, wordTimestamps: false)
                        box.value = .success(m)
                    } catch {
                        box.value = .failure(error)
                    }
                    sem.signal()
                }
                sem.wait()
                let models = try box.value!.get()
                loadedModel = .cohere(models, CohereMelSpectrogram())
            case .unified:
                let dir = Self.folder(.unified)
                let cfg = MLModelConfiguration()
                cfg.computeUnits = units
                let mgr = UnifiedAsrManager(configuration: cfg, encoderPrecision: .int8)
                let box = SyncBox<Error?>()
                let sem = DispatchSemaphore(value: 0)
                Task.detached(priority: .userInitiated) {
                    do { try await mgr.loadModels(from: dir); box.value = nil } catch { box.value = error }
                    sem.signal()
                }
                sem.wait()
                if let err = box.value ?? nil { throw err }
                loadedModel = .unified(mgr)
            case .v3:
                let f = try FastTdt(directory: Self.folder(.v3), encoderUnits: units)
                loadedModel = .parakeet(f)
            }
            recognizer = loadedModel
            loaded = (s.model, s.hardware)
            lock.withLock { misses[s.model] = 0 }
            configure(s)
            let t2 = nowMs()
            warm()
            Log.write(String(format: "model: %@ ready in %.0f ms, first pass %.0f ms, memory %.0f MB", s.model.rawValue, t2 - t, nowMs() - t2, Memory.footprintMB()))
            state = .ready
        } catch {
            Log.write("model: could not load (\(error))")
            let again = lock.withLock { let n = misses[s.model, default: 0] + 1; misses[s.model] = n; return n >= 2 }
            state = .failed(again ? later("The speech model still does not start, so its files may be damaged. Try Again downloads it afresh, which takes a few minutes.") : later("The speech model would not start. Press Try Again."))
        }
    }

    func configure(_ s: Settings) {
        if case .parakeet(let f) = recognizer {
            f.setLanguage(s.language)
            f.setVocabulary(s.dictionary.filter { !$0.term.contains(where: { "@.".contains($0) }) }.map { CustomVocabularyTerm(text: $0.term) })
        }
    }

    /// The names from the dictionary and the words on the screen, ready for the model. Only on `thread`; nil when the model can't use them.
    /// `own`: what the person says again and again (see `OwnWords`).
    public func hints(_ s: Settings, screen: [String] = [], own: [String] = []) -> CohereHints? {
        guard case .cohere(let models, _) = recognizer, !["ja", "zh"].contains(Settings.normalizeLanguage(s.language)) else { return nil }
        func usable(_ t: String) -> Bool {
            let words = t.split(separator: " ")
            return t.count >= 2 && t.count <= 40 && (1...4).contains(words.count) && !t.contains(where: { "@/:".contains($0) })
                && !(words.count == 1 && t == t.lowercased() && EnglishWords.contains(t))      // the model knows ordinary words by itself
        }
        let listed = s.dictionary.prefix(300).map(\.term).filter(usable)
        if speller == nil { speller = .init(vocabulary: models.vocabulary) }
        // What the model has one piece for ("Mrs", "Greek") it knows well enough.
        let nearby = own.prefix(OwnWords.most).filter { usable($0) && (speller!.encode($0)?.count ?? 0) >= 2 } + screen.prefix(40).filter { usable($0) && $0.count >= 5 }
        if let h = hintCache, h.listed == listed, h.nearby == Array(nearby) { return h.hints }
        let made = CohereHints(listed: listed, nearby: Array(nearby), speller: speller!)
        hintCache = (listed, Array(nearby), made)
        return made
    }
    private var speller: CohereHints.Speller?, hintCache: (listed: [String], nearby: [String], hints: CohereHints?)?

    func markUsed() { lastActiveAt = nowMs() }

    func warm(aborted: () -> Bool = { false }) {
        guard nowMs() - lastActiveAt > 20_000 else { return }
        let quiet = [Float](repeating: 0, count: 16_000)
        switch recognizer {
        case .cohere(let models, let mel):
            _ = try? CoherePipeline.transcribeWindowSync(audio: quiet, models: models, language: .english, transcriptMode: .clean, mel: mel, computeConfidences: false, aborted: aborted)
        case .unified(let mgr):
            let sem = DispatchSemaphore(value: 0)
            Task.detached(priority: .userInitiated) { _ = try? await mgr.transcribe(quiet); sem.signal() }
            sem.wait()
        case .parakeet(let f):
            _ = try? f.transcribe(quiet, look: .normal, aborted: aborted)
        case nil:
            break
        }
        lastActiveAt = nowMs()
    }

    public func unload(unless busy: @escaping @Sendable () -> Bool = { false }) {
        thread.run { [self] in
            guard recognizer != nil, !busy() else { return }
            recognizer = nil; loaded = nil; state = .asleep
            Log.write(String(format: "model: unloaded, memory %.0f MB", Memory.footprintMB()))
        }
    }

    public static func delete(_ m: SpeechModel) throws {
        let dir = folder(m)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }
}

final class SyncBox<T>: @unchecked Sendable {
    var value: T?
}

public enum Memory {
    public static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Double(info.phys_footprint) / 1_048_576
    }
}
