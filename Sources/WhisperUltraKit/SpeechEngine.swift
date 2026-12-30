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
        set { lock.withLock { _state = newValue; return stateTo }?(newValue) }
    }
    /// Changed on the main thread while `thread` calls it.
    public var onState: ((State) -> Void)? { get { lock.withLock { stateTo } } set { lock.withLock { stateTo = newValue } } }
    private var stateTo: ((State) -> Void)?
    private var loaded: (SpeechModel, Hardware)?
    private var lastActiveAt: Double = 0
    private var ticket = 0
    private var misses: [SpeechModel: Int] = [:]     // times in a row each model did not start

    public init() {}

    public static var modelsBase: URL {
        Places.home.appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent("FluidAudio", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    public static func folder(_ m: SpeechModel) -> URL { folder(m, in: modelsBase) }
    private static func folder(_ m: SpeechModel, in base: URL) -> URL {
        switch m {
        case .cohere2Nano:
            return base.appendingPathComponent(CohereAsrConfig.Model.transcribe2Nano.repo.folderName)
        case .cohere2:
            return base.appendingPathComponent(CohereAsrConfig.Model.transcribe2.repo.folderName)
        case .unified:
            return base.appendingPathComponent(UnifiedModelFamily.parakeetEnglish.repo.folderName)
        case .v3:
            let usual = AsrModels.defaultCacheDirectory(for: .v3)
            return base == modelsBase ? usual : base.appendingPathComponent(usual.lastPathComponent)
        }
    }

    /// `ios/install.sh` writes "no" in there before it copies the model to an iPhone, and "yes" when all of it is there. Without this file nobody copied anything.
    static var copied: URL { modelsBase.appendingPathComponent("copied") }
    public static func isHalfCopied(_ mark: URL) -> Bool {
        (try? String(contentsOf: mark, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == "no"
    }

    private static func hasNonEmptyBundle(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return false }
        guard hasNonEmptyFile(url.appendingPathComponent("coremldata.bin")) else { return false }
        let weightsDir = url.appendingPathComponent("weights")
        var weightsIsDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: weightsDir.path, isDirectory: &weightsIsDir), weightsIsDir.boolValue {
            return hasNonEmptyFile(weightsDir.appendingPathComponent("weight.bin"))
        }
        return true
    }
    private static func hasNonEmptyFile(_ url: URL) -> Bool {
        ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
    }
    public static func isModelComplete(at dir: URL, model m: SpeechModel) -> Bool {
        let fm = FileManager.default
        switch m {
        case .cohere2Nano:
            let hasEnc = hasNonEmptyBundle(dir.appendingPathComponent(ModelNames.CohereTranscribe.encoderV3CompiledFile))
                || hasNonEmptyBundle(dir.appendingPathComponent(ModelNames.CohereTranscribe.encoderCompiledFile))
            let hasDec = hasNonEmptyBundle(dir.appendingPathComponent(CoherePipeline.DecoderVariant.v5Int8.compiledFileName))
                || hasNonEmptyBundle(dir.appendingPathComponent(CoherePipeline.DecoderVariant.v5.compiledFileName))
            let hasCross = hasNonEmptyBundle(dir.appendingPathComponent(ModelNames.CohereTranscribe.crossKVCompiledFile))
            let hasVocab = hasNonEmptyFile(dir.appendingPathComponent("vocab.json"))
            return hasEnc && hasDec && hasCross && hasVocab
        case .cohere2:
            let hasEnc = hasNonEmptyBundle(dir.appendingPathComponent(ModelNames.CohereTranscribe.encoderV3CompiledFile))
                || hasNonEmptyBundle(dir.appendingPathComponent(ModelNames.CohereTranscribe.encoderCompiledFile))
            let hasDec = hasNonEmptyBundle(dir.appendingPathComponent(CoherePipeline.DecoderVariant.v5.compiledFileName))
            let hasCross = hasNonEmptyBundle(dir.appendingPathComponent(ModelNames.CohereTranscribe.crossKVCompiledFile))
            let hasVocab = hasNonEmptyFile(dir.appendingPathComponent("vocab.json"))
            return hasEnc && hasDec && hasCross && hasVocab
        case .unified:
            let fam = UnifiedModelFamily.parakeetEnglish
            let req = [fam.offlineEncoderFile(precision: .int8), fam.decoderFile, fam.jointDecisionFile, fam.vocab]
            return req.allSatisfy { fm.fileExists(atPath: dir.appendingPathComponent($0).path) }
        case .v3:
            return AsrModels.modelsExist(at: dir, version: .v3)
        }
    }
    public static func isDownloaded(_ m: SpeechModel) -> Bool {
        if m == .cohere2Nano, isHalfCopied(copied) { return false }
        return isModelComplete(at: folder(m), model: m)
    }

    public static func size(_ m: SpeechModel) -> Int {
        let e = FileManager.default.enumerator(at: folder(m), includingPropertiesForKeys: [.fileSizeKey])
        var n = 0
        while let u = e?.nextObject() as? URL { n += (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        return n
    }

    /// Said only by the newest `prepare`: another model may have been chosen while the one before was still on its way.
    func say(_ s: State, _ mine: Int) { lock.withLock { () -> ((State) -> Void)? in guard ticket == mine else { return nil }; _state = s; return stateTo }?(s) }

    /// Downloads if needed, loads, and runs one silent pass so that the first real one is fast.
    public func prepare(_ s: Settings) {
        let mine = lock.withLock { ticket += 1; return ticket }
        Task.detached(priority: .userInitiated) { [self] in
            do {
                let reset = lock.withLock {
                    misses[s.model, default: 0] >= 2
                }
                if reset {
                    Log.write("model: would not start twice, downloading it afresh")
                    say(.downloading(0), mine)
                    do {
                        try await Self.fetchAfresh(s.model) { [weak self] p in self?.say(.downloading(min(0.99, p)), mine) }
                        lock.withLock { misses[s.model] = 0 }
                    } catch {
                        guard Self.isDownloaded(s.model) else { throw error }
                        Log.write("model: download failed (\(error)), trying the old files once more")
                    }
                } else if !Self.isDownloaded(s.model) {
                    say(.downloading(0), mine)
                    Log.write("model: downloading \(s.model.rawValue)")
                    try await Self.download(s.model, to: Self.modelsBase) { [weak self] p in
                        self?.say(.downloading(min(0.99, p)), mine)
                    }
                }
                guard lock.withLock({ ticket == mine }) else { return }
                thread.run { [self] in load(s) }
            } catch {
                Log.write("model: download failed (\(error))")
                say(.failed(later("The speech model could not be downloaded. Check the internet connection, then press Try Again.")), mine)
            }
        }
    }

    /// Only gets the files; the iPhone app does this for its keyboard, which loads them itself.
    public static func fetch(_ m: SpeechModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        if !isDownloaded(m) {
            try await download(m, to: modelsBase, progress: progress)
            if m == .cohere2Nano { try? FileManager.default.removeItem(at: copied) }
        }
        noBackup(m)
    }
    private static func noBackup(_ m: SpeechModel) {
        #if os(iOS)
        var dir = folder(m), v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? dir.setResourceValues(v)
        #endif
    }
    /// Gets the files although there are some, because they seem to be damaged. The old ones stay until all of the new ones are there:
    /// the reason may have been another one, and without internet or room for both there would be no model at all.
    public static func fetchAfresh(_ m: SpeechModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard hasRoom(for: size(m), free: free, model: m) else { throw NoRoom() }
        fetching.store(true, ordering: .relaxed); defer { fetching.store(false, ordering: .relaxed) }
        try await download(m, to: fresh, progress: progress)
        try put(folder(m, in: fresh), inPlaceOf: folder(m))
        try? FileManager.default.removeItem(at: fresh)
        if m == .cohere2Nano { try? FileManager.default.removeItem(at: copied) }
        noBackup(m)
    }
    public struct NoRoom: Error {}
    public static func minDiskBytes(for m: SpeechModel) -> Int { m == .cohere2 ? 8_000_000_000 : 450_000_000 }
    /// Free disk space required to download a fresh copy while the existing copy stays on disk (4.3 GB + >3.7 GB CoreML ANE cache/swap headroom for Cohere 2.0). nil: unknown, so allow trying.
    public static func hasRoom(for bytes: Int, free: Int?, model: SpeechModel = .cohere2Nano) -> Bool { free.map { $0 >= max(bytes, minDiskBytes(for: model)) + 150_000_000 } ?? true }
    private static var free: Int? {
        let v = try? modelsBase.deletingLastPathComponent().deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        // The first one is 0 where the system cannot say.
        return [v?.volumeAvailableCapacityForImportantUsage.map(Int.init), v?.volumeAvailableCapacity].compactMap { $0 }.filter { $0 > 0 }.max()
    }
    private static var fresh: URL { modelsBase.appendingPathComponent("Fresh", isDirectory: true) }
    private static let fetching = Atomic<Bool>(false)
    /// A model works: what is left of a download that was never finished only takes up space. Not one that the iPhone app is still busy with.
    public static func removeFresh(_ dir: URL? = nil) {
        let dir = dir ?? fresh, fm = FileManager.default
        guard !fetching.load(ordering: .relaxed), fm.fileExists(atPath: dir.path) else { return }
        var last = (try? fm.attributesOfItem(atPath: dir.path))?[.modificationDate] as? Date ?? .distantPast
        for case let u as URL in fm.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) ?? .init() {
            last = max(last, (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }
        guard abs(last.timeIntervalSinceNow) > 3600 else { return }
        do { try fm.removeItem(at: dir); Log.write("model: removed a download that was never finished") } catch { Log.write("model: an old download stays (\(error))") }
    }
    public static func put(_ new: URL, inPlaceOf old: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: old.path) { _ = try fm.replaceItemAt(old, withItemAt: new) } else {
            try fm.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: new, to: old)
        }
    }

    private static func download(_ m: SpeechModel, to base: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        switch m {
        case .cohere2Nano:
            try await ModelHub.download(
                CohereAsrConfig.Model.transcribe2Nano.repo,
                to: base,
                variant: "base"
            ) { p in progress(p.fractionCompleted) }
        case .cohere2:
            try await ModelHub.download(
                CohereAsrConfig.Model.transcribe2.repo,
                to: base,
                variant: "base"
            ) { p in progress(p.fractionCompleted) }
        case .unified:
            let fam = UnifiedModelFamily.parakeetEnglish
            try await ModelHub.download(
                fam.repo,
                to: base,
                variant: "offline"
            ) { p in progress(p.fractionCompleted) }
        case .v3:
            _ = try await AsrModels.download(to: folder(m, in: base), version: .v3) { p in progress(p.fractionCompleted) }
        }
    }

    /// On `thread`. Loads again after `unload`, too.
    ///
    /// The Neural Engine is the fastest and leaves the rest of the machine free, but its first start can take a minute: the system
    /// prepares the model for it, again whenever that work was thrown away, and sometimes it cannot do it at all. So nobody waits
    /// for it: until it is ready the same model runs on the processor.
    func load(_ s: Settings, retryANE: Bool = false) {
        if recognizer != nil, let l = loaded, l == (s.model, s.hardware) { configure(s); state = .ready; return }
        state = .loading
        autoreleasepool { recognizer = nil }
        onProcessor = false
        round += 1
        let t = nowMs()
        do {
            switch s.hardware {
            case .gpu: recognizer = try Self.open(s.model, .cpuAndGPU)
            case .cpu: recognizer = try Self.open(s.model, .cpuOnly)
            case .auto: recognizer = try openAuto(s.model, retryANE: retryANE)
            }
            loaded = (s.model, s.hardware)
            lock.withLock { misses[s.model] = 0 }
            configure(s)
            let t2 = nowMs()
            // Somebody may be talking already. The processor needs no warming up.
            if onProcessor { state = .ready; markUsed() } else { warm() }
            let first = nowMs() - t2
            #if !os(iOS)
            // Clear the per-model ANE crash-loop guard for full Cohere 2.0 only after the first warm-up pass finishes cleanly.
            if s.hardware == .auto, !onProcessor, s.model == .cohere2 {
                pendingANEAttempt.withLock { $0 = nil }
                NeuralEngine.proven(s.model)
            }
            #endif
            Log.write(String(format: "model: %@ ready in %.0f ms%@, first pass %.0f ms, memory %.0f MB", s.model.rawValue, t2 - t, onProcessor ? " on the processor" : "", first, Memory.footprintMB()))
            state = .ready
            DispatchQueue.global(qos: .background).async { Self.removeFresh() }
            #if !os(iOS)
            if s.hardware == .auto, !onProcessor {
                if s.model == .cohere2 {
                    if first > 5000 { Log.write(String(format: "model: cohere2 first pass took %.0f ms (expected for full model; live preview disabled)", first)) }
                } else if first > 500 {
                    check(s.model)
                }
            }
            #endif
        } catch {
            Log.write("model: could not load (\(error))")
            let again = lock.withLock { let n = misses[s.model, default: 0] + 1; misses[s.model] = n; return n >= 2 }
            state = .failed(again ? later("The speech model still does not start, so its files may be damaged. Try Again downloads it afresh, which takes a few minutes.") : later("The speech model would not start. Press Try Again."))
        }
    }

    /// How long the Neural Engine gets before the processor steps in. With everything prepared it needs 0.2 to 0.6 s.
    static let patience = 900.0
    /// Only on `thread`. Which load is the current one, so that a Neural Engine that comes late knows whether it is still wanted.
    private var round = 0
    /// Only on `thread`. The Neural Engine is not in use although it was asked for.
    private(set) var onProcessor = false
    /// Tracks an in-flight risky ANE load/warm-up so a clean user quit (`applicationWillTerminate`) clears its crash-loop marker instead of falsely resting ANE.
    private let pendingANEAttempt = Mutex<SpeechModel?>(nil)
    public func cancelPendingANEAttempt() {
        if let m = pendingANEAttempt.withLock({ let v = $0; $0 = nil; return v }) { NeuralEngine.reset(for: m) }
    }
    /// Whether `openAuto` should attempt the Neural Engine for full-size Cohere 2.0.
    public static func shouldAttemptANE(retryANE: Bool, isResting: Bool) -> Bool { retryANE || !isResting }
    /// Streaming transcription interval (ms) per model, or `nil` when live streaming previews and head-start passes are disabled.
    /// Full-size 4.3 GB Cohere 2.0 takes ~30 s per pass on 16 GB Apple Silicon, so previews/head-start would only queue and starve the final pass.
    public static func streamingInterval(for m: SpeechModel) -> Double? {
        switch m {
        case .cohere2: nil
        case .cohere2Nano: 340
        case .unified, .v3: 260
        }
    }
    /// Whether live streaming previews and head-start passes are enabled for this model.
    public static func supportsStreaming(for m: SpeechModel) -> Bool { streamingInterval(for: m) != nil }

    private func openAuto(_ m: SpeechModel, retryANE: Bool = false) throws -> Recognizer {
        #if os(iOS)
        return try Self.open(m, .cpuAndNeuralEngine)        // a keyboard may not take the memory for two
        #else
        // The full 4.3 GB FP16 Cohere 2.0 model must not be loaded twice at once (CPU + ANE), so open it directly on the Neural Engine with a sequential CPU fallback.
        if m == .cohere2 {
            if !Self.shouldAttemptANE(retryANE: retryANE, isResting: NeuralEngine.isResting(for: m)) {
                Log.write("model: cohere2 stays on the processor for now (Neural Engine is resting)")
                onProcessor = true
                return try Self.open(m, .cpuOnly)
            }
            // Quietly persist the per-model ANE rest marker BEFORE attempting the 4.3 GB ANE load so a hard OOM/Jetsam crash during load or warm-up cannot crash-loop on relaunch.
            // load(_:) clears it via NeuralEngine.proven(m) only after warm() completes cleanly; on throw here, the catch block keeps the rest marker and logs the fallback once.
            pendingANEAttempt.withLock { $0 = m }
            NeuralEngine.beginAttempt(for: m)
            if let fast: Recognizer = autoreleasepool(invoking: {
                do {
                    let r = try Self.open(m, .cpuAndNeuralEngine)
                    onProcessor = false
                    return r
                } catch {
                    pendingANEAttempt.withLock { $0 = nil }
                    Log.write("model: cohere2 Neural Engine load failed (\(error)), falling back sequentially to CPU")
                    return nil
                }
            }) {
                return fast
            }
            onProcessor = true
            return try Self.open(m, .cpuOnly)
        }
        // Known to be quick here: it gets a moment. Otherwise the processor goes first, alone, and is there sooner.
        var opening: Opening?
        if NeuralEngine.isProven(m) {
            opening = Opening { try Self.open(m, .cpuAndNeuralEngine) }
            if case .success(let fast)? = opening!.wait(Self.patience) { return fast }
        }
        guard let slow = try? Self.open(m, .cpuOnly) else {
            return try (opening ?? Opening { try Self.open(m, .cpuAndNeuralEngine) }).wait(.infinity)!.get()
        }
        onProcessor = true
        if let opening { takeOver(m, opening) }
        else if !NeuralEngine.isResting(for: m) { takeOver(m, Opening { try Self.open(m, .cpuAndNeuralEngine) }) }
        return slow
        #endif
    }
    /// The Neural Engine takes over as soon as it is ready, if it is any good.
    private func takeOver(_ m: SpeechModel, _ opening: Opening) {
        let mine = round, settling = settling
        settling.enter()
        opening.then { [weak self] r in
            defer { settling.leave() }
            guard case .success(let fast) = r else { NeuralEngine.rest("it did not start", for: m); return }
            Self.pass(fast)                                 // the first one is always slow
            let a = Self.time { Self.pass(fast) }
            settling.enter()
            guard let self else { settling.leave(); return }
            self.thread.run { [weak self] in
                defer { settling.leave() }
                guard let self, self.round == mine, let now = self.recognizer else { return }
                let b = min(Self.time { Self.pass(now) }, Self.time { Self.pass(now) })
                // Where the system could not prepare it, the "Neural Engine" is a slow stand-in that takes 2 GB.
                guard a < b * 1.5 else { NeuralEngine.rest(String(format: "%.0f ms a pass, the processor %.0f", a, b), for: m); return }
                self.recognizer = fast; self.onProcessor = false; self.markUsed(); NeuralEngine.proven(m)
                Log.write(String(format: "model: the Neural Engine takes over, %.0f ms a pass, the processor %.0f, memory %.0f MB", a, b, Memory.footprintMB()))
            }
        }
    }
    private let settling = DispatchGroup()
    /// Waits until it is decided who reads, the Neural Engine or the processor. For the install script, so that the app itself starts at once.
    public func settle(_ seconds: Double) { _ = settling.wait(timeout: .now() + seconds) }
    /// The Neural Engine was there at once but reads slowly: the processor takes over if it is faster.
    private func check(_ m: SpeechModel) {
        guard let now = recognizer, let slow = try? Self.open(m, .cpuOnly) else { return }
        let a = min(Self.time { Self.pass(now) }, Self.time { Self.pass(now) })
        Self.pass(slow)
        let b = Self.time { Self.pass(slow) }
        guard a >= b * 1.5 else { return }
        recognizer = slow; onProcessor = true
        NeuralEngine.rest(String(format: "%.0f ms a pass, the processor %.0f", a, b), for: m)
    }

    /// Now and then while nobody is talking: back to the light, fast way when something kept the model from it at the start.
    public func improve(_ s: Settings, unless busy: @escaping @Sendable () -> Bool) {
        thread.run { [self] in
            guard recognizer != nil, let l = loaded, l == (s.model, s.hardware), !busy() else { return }
            let room = Disk.freeGB >= Disk.needed
            if !room { afresh = false }
            // With a full disk the system cannot put the prepared model there and holds all of it in memory.
            if !onProcessor, Memory.footprintMB() > Self.heavy(for: s.model), room, !afresh {
                afresh = true                               // once, however it ends
                Log.write("model: there is room on the disk again, starting it afresh")
                autoreleasepool { recognizer = nil; loaded = nil }
                load(s)
            } else if onProcessor, s.hardware == .auto, room, !NeuralEngine.isResting(for: s.model) {
                let m = s.model
                if m == .cohere2 {
                    guard Self.isDownloaded(m) else { return }
                    // Release the CPU copy first inside an autoreleasepool so CoreML/ObjC memory drains before retrying ANE sequentially.
                    // openAuto persists NeuralEngine.beginAttempt before trying ANE (and load clears it via NeuralEngine.proven after warm() succeeds), avoiding double backoff escalation.
                    autoreleasepool { recognizer = nil; loaded = nil }
                    load(s, retryANE: true)
                } else {
                    NeuralEngine.rest("trying again", for: m)   // once, however it ends; taking over ends the rest
                    takeOver(m, Opening { try Self.open(m, .cpuAndNeuralEngine) })
                }
            }
        }
    }
    /// Only on `thread`.
    private var afresh = false
    /// Normal ANE memory ceiling (MB) before the model is considered stuck in memory due to a full disk (normal M4 ANE footprint for Cohere 2.0 is ~150–370 MB).
    public static func heavy(for m: SpeechModel) -> Double { m == .cohere2 ? 3500.0 : 900.0 }
    /// The model is held in memory as a whole because the disk has no room for it.
    public static func needsDisk(for m: SpeechModel = .cohere2Nano) -> Bool { Memory.footprintMB() > heavy(for: m) && Disk.freeGB < Disk.needed }

    /// Reads one model from the disk into memory. Takes as long as it takes.
    private static func open(_ m: SpeechModel, _ units: MLComputeUnits) throws -> Recognizer {
        func wait<T>(_ job: @escaping @Sendable () async throws -> T) throws -> T {
            let box = SyncBox<Result<T, Error>>(), done = DispatchSemaphore(value: 0)
            Task.detached(priority: .userInitiated) {
                do { box.value = .success(try await job()) } catch { box.value = .failure(error) }
                done.signal()
            }
            done.wait()
            return try box.value!.get()
        }
        let dir = folder(m)
        switch m {
        case .cohere2Nano:
            return .cohere(try wait {
                try await CoherePipeline.loadModels(encoderDir: dir, decoderDir: dir, vocabDir: dir, model: .transcribe2Nano, computeUnits: units, wordTimestamps: false)
            }, CohereMelSpectrogram())
        case .cohere2:
            return .cohere(try wait {
                try await CoherePipeline.loadModels(encoderDir: dir, decoderDir: dir, vocabDir: dir, model: .transcribe2, computeUnits: units, wordTimestamps: false)
            }, CohereMelSpectrogram())
        case .unified:
            let cfg = MLModelConfiguration(); cfg.computeUnits = units
            let mgr = UnifiedAsrManager(configuration: cfg, encoderPrecision: .int8)
            try wait { try await mgr.loadModels(from: dir) }
            return .unified(mgr)
        case .v3:
            return .parakeet(try FastTdt(directory: dir, encoderUnits: units))
        }
    }

    private static func time(_ job: () -> Void) -> Double { let t = nowMs(); job(); return nowMs() - t }

    /// Reads one second of silence.
    private static func pass(_ r: Recognizer, aborted: () -> Bool = { false }) {
        let quiet = [Float](repeating: 0, count: 16_000)
        switch r {
        case .cohere(let models, let mel):
            _ = try? CoherePipeline.transcribeWindowSync(audio: quiet, models: models, language: .english, transcriptMode: .clean, mel: mel, computeConfidences: false, aborted: aborted)
        case .unified(let mgr):
            let sem = DispatchSemaphore(value: 0)
            Task.detached(priority: .userInitiated) { _ = try? await mgr.transcribe(quiet); sem.signal() }
            sem.wait()
        case .parakeet(let f):
            _ = try? f.transcribe(quiet, look: .normal, aborted: aborted)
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
        if let recognizer { Self.pass(recognizer, aborted: aborted) }
        lastActiveAt = nowMs()
    }

    public func unload(unless busy: @escaping @Sendable () -> Bool = { false }) {
        thread.run { [self] in
            guard recognizer != nil, !busy() else { return }
            recognizer = nil; loaded = nil; round += 1; state = .asleep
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

public enum Disk {
    /// What the system wants free before it keeps a prepared model (about 0.7 GB) instead of making it again every time.
    public static let needed = 2.5
    public static var freeGB: Double {
        let v = try? SpeechEngine.modelsBase.deletingLastPathComponent().deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return Double(v?.volumeAvailableCapacity ?? .max) / 1e9
    }
}

/// A model being opened on its own thread, which nobody has to wait for.
private final class Opening: @unchecked Sendable {
    private let lock = NSCondition()
    private var result: Result<SpeechEngine.Recognizer, Error>?
    private var next: ((Result<SpeechEngine.Recognizer, Error>) -> Void)?

    init(_ job: @escaping () throws -> SpeechEngine.Recognizer) {
        let t = Thread { [self] in
            let r = Result { try autoreleasepool { try job() } }
            lock.lock(); result = r; let go = next; next = nil; lock.broadcast(); lock.unlock()
            go?(r)
        }
        t.qualityOfService = .userInitiated; t.stackSize = 4 << 20; t.start()
    }
    /// The model, or nil when it is not there after so many milliseconds.
    func wait(_ ms: Double) -> Result<SpeechEngine.Recognizer, Error>? {
        lock.lock(); defer { lock.unlock() }
        let until = ms.isFinite ? Date(timeIntervalSinceNow: ms / 1000) : .distantFuture
        while result == nil { if !lock.wait(until: until) { break } }
        return result
    }
    /// Runs `go` on that thread, or right here if the model is there already.
    func then(_ go: @escaping (Result<SpeechEngine.Recognizer, Error>) -> Void) {
        lock.lock()
        if let r = result { lock.unlock(); go(r) } else { next = go; lock.unlock() }
    }
}

/// Remembers per model when the Neural Engine is of no use right now, so a heavy model failing ANE never downgrades another model (such as Cohere 2.0 Nano) to CPU.
/// Forgotten after a restart of the machine, which repairs most of it, and after an hour (the Mac may only have been very busy). When it is of no use again, after a day.
public enum NeuralEngine {
    private static func sinceKey(_ m: SpeechModel) -> String { "neuralEngineRestsSince.\(m.rawValue)" }
    private static func timesKey(_ m: SpeechModel) -> String { "neuralEngineRests.\(m.rawValue)" }
    private static func provenKey(_ m: SpeechModel) -> String { "neuralEngineProven.\(m.rawValue)" }
    private static var startedAt: Double {
        var t = timeval(), n = MemoryLayout<timeval>.size
        return sysctlbyname("kern.boottime", &t, &n, nil, 0) == 0 ? Double(t.tv_sec) : 0
    }
    public static func isResting(for m: SpeechModel, in store: UserDefaults = .standard) -> Bool {
        let since = store.double(forKey: sinceKey(m)), now = Date().timeIntervalSince1970
        return since > startedAt && since <= now && now - since < (store.integer(forKey: timesKey(m)) > 1 ? 86_400 : 3_600)
    }
    /// This model has run well on it since the last system update, which makes everything be prepared anew.
    public static func isProven(_ m: SpeechModel, in store: UserDefaults = .standard) -> Bool { !isResting(for: m, in: store) && store.string(forKey: provenKey(m)) == mark(m) }
    public static func proven(_ m: SpeechModel, in store: UserDefaults = .standard) {
        store.set(mark(m), forKey: provenKey(m)); store.removeObject(forKey: sinceKey(m)); store.removeObject(forKey: timesKey(m))
    }
    private static func mark(_ m: SpeechModel) -> String { m.rawValue + " " + ProcessInfo.processInfo.operatingSystemVersionString }
    /// Quietly persists the per-model rest marker before a risky ANE load so an OOM/Jetsam crash won't crash-loop on relaunch, without emitting a false failure log on normal startup.
    public static func beginAttempt(for m: SpeechModel, in store: UserDefaults = .standard) {
        store.set(Date().timeIntervalSince1970, forKey: sinceKey(m)); store.set(store.integer(forKey: timesKey(m)) + 1, forKey: timesKey(m)); store.removeObject(forKey: provenKey(m))
        store.synchronize()
    }
    public static func rest(_ why: String, for m: SpeechModel, in store: UserDefaults = .standard) {
        beginAttempt(for: m, in: store)
        Log.write("model: \(m.rawValue) stays on the processor for now, the Neural Engine is of no use (\(why))")
    }
    public static func reset(for m: SpeechModel, in store: UserDefaults = .standard) {
        store.removeObject(forKey: sinceKey(m)); store.removeObject(forKey: timesKey(m))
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
