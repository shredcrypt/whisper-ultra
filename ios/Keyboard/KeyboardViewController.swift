import Synchronization
import UIKit
import WhisperUltraKit

/// A keyboard without keys. The globe key opens it, it listens at once, a tap types the text and gives the normal keyboard back.
final class KeyboardViewController: UIInputViewController {
    private enum Step { case resting, listening, writing }

    /// The model stays in memory as long as iOS keeps the keyboard's process.
    private static let engine = SpeechEngine()
    private let panel = Panel()
    private let mic: SoundSource
    private var dictation: Dictation?
    private var mail = Mail()
    private var hold: Holding?
    private var step = Step.resting
    private var height: NSLayoutConstraint?
    private var saidUntil = 0.0, startedAt = 0.0
    private var liveAt = 0.0            // when the first sound came, 0 before that
    private static var loadingSince = 0.0
    private var turn: Turn?
    private var begun = false           // since it last came up
    private var field: UUID?            // the text field that was open when somebody began to talk
    private var lastTypedAt = 0.0       // when "Type my last words" was tapped
    private let buzz = UIImpactFeedbackGenerator(style: .medium)

    override init(nibName: String?, bundle: Bundle?) {
        #if targetEnvironment(simulator)
        mic = FileManager.default.fileExists(atPath: SpokenFile.url.path) ? SpokenFile() : WebMicrophone()
        #else
        mic = WebMicrophone()
        #endif
        super.init(nibName: nibName, bundle: bundle)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        panel.frame = view.bounds
        panel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(panel)
        panel.onTap = { [weak self] in self?.tapped($0) }
        panel.onBack = { [weak self] in self?.goBack() }
        panel.onLast = { [weak self] in self?.typeLast() }
        guard hasFullAccess else { return }
        Shared.keyboardSeen = true
        (mic as? WebMicrophone)?.attach(to: view)
        (mic as? WebMicrophone)?.onLost = { [weak self] _ in self?.dictation?.microphoneLost("iPhone") }
        makeDictation()
        NotificationCenter.default.addObserver(forName: Self.kept, object: nil, queue: .main) { [weak self] _ in
            guard let self, step == .resting || panel.look == .listening && panel.words.isEmpty else { return }
            if canOfferLast { panel.offersLast = true }
        }
        Self.engine.onState = { [weak self] s in
            // Counted for the app: a model that never starts is damaged, and only the app can get it again.
            switch s { case .failed: Shared.modelFailures += 1; case .ready: _ = Self.tidyOnce; if Shared.modelFailures > 0 { Shared.modelFailures = 0 }; default: break }
            DispatchQueue.main.async {
                self?.showReadiness()
                // iOS ended the keyboard in the middle of a dictation: what was said becomes text now. A tap goes first.
                if s == .ready, self?.step == .resting { self?.readKept() }
            }
        }
    }

    private static let tidyOnce: Void = {
        DispatchQueue.global(qos: .background).asyncAfter(deadline: .now() + 3) { Prepared.removeOld(); _ = Said.sounds.all() }
    }()

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        trace("willAppear animated=\(animated)")
        if height == nil {
            // As tall as Apple's keyboard, so that nothing on the screen jumps.
            height = view.heightAnchor.constraint(equalToConstant: 260).with(.init(999))
            height?.isActive = true
        }
        overrideUserInterfaceStyle = textDocumentProxy.keyboardAppearance == .dark ? .dark : .unspecified
        // iOS slides the keyboard up together with its text field, but swaps two keyboards without a slide: then somebody asked for this one.
        begin(asked: !animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        trace("didAppear animated=\(animated)")
        panel.takeTouchesAtOnce()
        begin(asked: !animated)
    }
    private func begin(asked: Bool) {
        guard !begun else { return }
        begun = true
        guard step == .resting else { return }
        if let missing = whatIsMissing { panel.look = .resting(missing, "The keyboard button takes you back"); return }
        // Put away in the middle last time: it may have come up by itself, and nobody wants to be recorded by surprise.
        if Shared.leftOpen, !asked { rest("Tap to talk"); readKept(); return }
        listen(nowMs())
    }

    private var whatIsMissing: String? {
        if !hasFullAccess { return "Turn on Allow Full Access: Settings › Apps › Whisper Ultra › Keyboards" }
        if !SpeechEngine.isDownloaded(.cohere2Nano) { return "Open the Whisper Ultra app once, so it can get the speech model" }
        return nil
    }

    private func makeDictation() {
        guard dictation == nil, hasFullAccess else { return }
        let d = Dictation(engine: Self.engine, mic: mic, settings: Shared.settings()), m = Mail()
        m.panel = { [weak self] e in if let self { happened(e) } else { Self.store(e) } }
        d.onEvent = { e, _ in m.got(e) }
        d.keepSound = Said.sounds
        dictation = d; mail = m
    }

    #if DEBUG
    private func trace(_ what: String) {
        Log.write("trace: \(what) window=\(view.window.map { "\($0.frame) key=\($0.isKeyWindow)" } ?? "nil") superview=\(view.superview != nil) before=\(textDocumentProxy.documentContextBeforeInput?.count ?? -1) hasText=\(textDocumentProxy.hasText) field=\(fieldNow?.uuidString.prefix(8) ?? "nil") first=\(isFirstResponder)")
    }
    override func textWillChange(_ t: UITextInput?) { trace("textWillChange \(t == nil ? "nil" : "some")") }
    override func textDidChange(_ t: UITextInput?) { trace("textDidChange \(t == nil ? "nil" : "some")") }
    override func selectionDidChange(_ t: UITextInput?) { trace("selectionDidChange") }
    override func viewDidDisappear(_ a: Bool) { super.viewDidDisappear(a); trace("didDisappear") }
    #else
    private func trace(_ what: String) {}
    #endif

    // MARK: Taps

    private func tapped(_ ago: Double) {
        let t = nowMs() - ago, was = step
        switch step {
        case .resting:
            guard t - saidUntil > 400 else { return }        // the second half of a double tap to finish
            guard whatIsMissing == nil else { return }
            listen(t)
        case .listening:
            // The second half of a double tap, or a tap just as the microphone comes on: nothing can have been said yet.
            guard t - startedAt > 250, liveAt > 0, t - liveAt > 250 else { return }
            stop(t)
        case .writing: return
        }
        Log.write(String(format: "keyboard: tap while %@, seen %.0f ms and done %.0f ms after the finger came down", "\(was)", ago, nowMs() - t))
    }
    /// The microphone first, everything else after it.
    private func listen(_ t: Double) {
        step = .listening; startedAt = t; liveAt = 0; field = fieldNow
        turn = Turn()
        switch Self.engine.state { case .loading, .ready: break; default: Self.loadingSince = nowMs() }
        panel.words = ""; panel.look = .opening; panel.offersLast = false
        makeDictation()
        dictation?.keyDown(t)
        Self.finishLoading()
        DispatchQueue.main.async { [self] in
            Shared.leftOpen = true      // until the keyboard was given back properly
            guard step == .listening else { return }
            buzz.prepare()
            showReadiness()
        }
    }
    private func stop(_ t: Double) {
        step = .writing; saidUntil = t; field = fieldNow ?? field
        dictation?.stop(t)
        panel.offersLast = false
        panel.look = .writing("")
        buzz.impactOccurred()
        showReadiness()
    }
    /// Put away while iOS still prepares the model (after an installation or an update of iOS): it may finish, or it would begin all over.
    private static func finishLoading() {
        guard engine.state != .ready, !isFinishing else { return }
        isFinishing = true
        let over = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Getting the speech model ready") { expired in
            if expired { over.signal(); DispatchQueue.main.async { isFinishing = false }; return }
            for _ in 0..<240 where engine.state != .ready { if over.wait(timeout: .now() + 0.25) == .success { break } }
            DispatchQueue.main.async { isFinishing = false }
        }
    }
    private static var isFinishing = false
    /// The key at the top left: nothing is typed. What was said is kept all the same, and offered the next time.
    private func goBack() {
        keepWhatWasSaid()
        giveBack()
    }
    private func giveBack() {
        step = .resting
        Shared.leftOpen = false
        advanceToNextInputMode()
        // iOS does not always do it, and then this panel must not say "Writing" for ever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, step == .resting else { return }
            if case .resting = panel.look { return }
            rest("Tap to talk")
        }
    }
    /// Which text field this is. Asked for this way because iOS has none at times, which Swift does not expect.
    private var fieldNow: UUID? {
        let p = textDocumentProxy, ask = #selector(getter: UITextDocumentProxy.documentIdentifier)
        return p.responds(to: ask) ? p.perform(ask)?.takeUnretainedValue() as? UUID : nil
    }
    /// The text goes where the cursor was when the talking ended. Somebody may tap on another field while it is being worked out.
    private var isSameField: Bool { guard let field, let now = fieldNow else { return true }; return field == now }
    /// Ends the dictation without typing: its text goes to the last dictations as soon as it is there.
    private func keepWhatWasSaid() {
        guard step != .resting, let d = dictation else { return }
        step = .resting
        let hold = hold ?? Holding(), turn = turn; self.hold = nil; self.turn = nil
        // Then it is also time for whatever could not be read before.
        let over: @Sendable () -> Void = { [weak d] in turn?.done(); if let d { Self.readKept(d) }; hold.done() }
        let end = { d.finishNow(nothing: over) }
        if let m = mic as? WebMicrophone { m.halt(then: end) } else { mic.stop(); end() }
        if let e = mail.close(to: { Self.store($0); over() }) { Self.store(e); over() }
        dictation = nil                                  // the next one gets its own
    }
    private func rest(_ title: String, _ hint: String = "The keyboard button takes you back") {
        step = .resting
        panel.look = .resting(title, hint)
        panel.offersLast = canOfferLast
    }
    /// Said a moment ago, but the text field was gone before it could be typed.
    private var untyped: Said? {
        let l = Said.all().prefix { !$0.typed && $0.date.timeIntervalSinceNow > -3600 }.filter { $0.cleared != true }
        return l.first { !$0.isUnsure } ?? l.first
    }
    /// What the model was not sure of is offered only right after "I didn't catch that".
    private var canOfferLast: Bool { untyped.map { !$0.isUnsure } ?? false }
    private func typeLast() {
        // The second half of a double tap must not type the one before it, too.
        guard step != .writing, nowMs() - lastTypedAt > 1500, let s = untyped else { return }
        lastTypedAt = nowMs(); panel.offersLast = false
        type(s.text, oneLine: s.oneLine)
        guard fieldNow != nil || isInFront(s.text) else { panel.offersLast = canOfferLast; return }
        Said.markTyped(s.id)
        goBack()
    }

    /// After iOS has ended the keyboard, the model has to be read into memory again. Whatever is said meanwhile is kept.
    private func showReadiness() {
        let ready = Self.engine.state == .ready
        // Normally half a second. After an installation iOS prepares the model for this iPhone, which took 27 seconds on an iPhone 17.
        let long = !ready && nowMs() - Self.loadingSince > 2500
        panel.note = ready ? Said.isFull ? Self.full : Self.endsSoon : long ? "The first start takes 30 s. Already listening" : "Warming up, but already listening"
        if step == .writing { panel.look = .writing(ready ? "" : long ? "The first start takes 30 s. Your words are safe" : "Warming up. Your words are safe") }
        if !ready, !long { DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in if let self, step != .resting { showReadiness() } } }
    }

    /// The Mac renews the app in time; this only shows up when it could not.
    private static var endsSoon: String? {
        guard let left = Shared.worksUntil?.timeIntervalSinceNow, left < 36 * 3600 else { return nil }
        return "Works \(max(1, Int(left / 3600))) h more: put it near your Mac, unlocked"
    }

    // MARK: What the dictation reports

    private static let full = "Could not be saved, the iPhone is full"
    private func happened(_ e: Dictation.Event) {
        if e.isLast { hold?.done(); hold = nil; turn?.done(); turn = nil }
        switch e {
        case .live(let ms, _):
            guard step == .listening else { return }
            Log.write(String(format: "keyboard: first sound %.0f ms after opening", ms))
            liveAt = nowMs(); if field == nil { field = fieldNow }
            panel.look = .listening
            if panel.words.isEmpty { panel.offersLast = canOfferLast }      // not sooner: a quick tap must not land on it
            buzz.impactOccurred()
        case .level(let l): if step == .listening { panel.level = l }
        case .words(let w):
            guard step == .listening else { return }
            panel.words = Polish.text(w)
            if !panel.words.isEmpty { panel.offersLast = false }     // a tap to finish must not land on it
        case .finishing:
            // It ended by itself: a call took the microphone, or the memory is full. A tap must not begin a new one now.
            guard step == .listening else { return }
            step = .writing; saidUntil = nowMs(); field = fieldNow ?? field
            if hold == nil { hold = Holding() }
            panel.offersLast = false
            panel.look = .writing("")
            showReadiness()
        case .finished(let r): readKept(); finished(r)
        case .unsure(let r):
            let safe = Said.keep(r, typed: false, unsure: true)
            readKept()
            guard step != .resting else { return }
            rest(r.missing ?? "I didn't catch that", safe ? "Tap to say it again" : Self.full)
            panel.offersLast = untyped != nil
        case .nothingHeard(let cleared):
            if let cleared { Said.keep(cleared, typed: false, cleared: true) }
            readKept()
            guard step != .resting else { return }
            if cleared != nil { rest("Cleared, you took it back", "Tap to say something else") } else { rest("I didn't hear any words", "Tap to try again") }
        case .problem(let why):
            readKept()
            guard step != .resting else { return }
            let hint = Said.sounds.justKept ? "What you said is kept. Tap to try again" : "Tap to try again"
            if case .failed = Self.engine.state {
                rest("The speech model would not start", Shared.modelFailures >= Shared.damaged ? "Open the Whisper Ultra app: it gets a fresh copy" : hint)
            } else { rest(why, hint) }
        default: break
        }
    }

    private func finished(_ r: Dictation.Result) {
        let isHere = step == .writing || step == .listening, typed = isHere && isSameField, safe = Said.keep(r, typed: typed)
        if isHere, !typed {
            Log.write("keyboard: another text field is open now, the text is offered")
            rest("This is another text field", safe ? "“Type my last words” puts them here" : Self.full)
            panel.offersLast = safe
            return
        }
        guard typed else {                               // the keyboard was put away before the text was there
            if step == .resting, !safe { rest("I couldn't save your last words", "The iPhone is full") }
            panel.offersLast = step == .resting && canOfferLast
            return
        }
        type(r.text, oneLine: r.oneLine)
        if !arrived(r.text), let d = r.said { Said.markTyped(Said.id(d), false) }
        Shared.worked = true
        Log.write(String(format: "keyboard: typed %.0f ms after the tap, memory %.0f MB, %.0f MB left", nowMs() - saidUntil, Memory.footprintMB(), Double(os_proc_available_memory()) / 1_048_576))
        // Cut off by a call, for example: the end is missing, and that has to be seen.
        if let why = r.missing { panel.words = ""; rest(why, "Tap to say the rest"); return }
        giveBack()
    }
    /// iOS had no text field any more, and nothing of the text is in front of the cursor: then it is offered again.
    private func arrived(_ text: String) -> Bool {
        field == nil || fieldNow != nil || isInFront(text)
    }
    private func isInFront(_ text: String) -> Bool {
        guard let before = textDocumentProxy.documentContextBeforeInput, let last = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).last else { return false }
        return before.suffix(last.count + 6).lowercased().contains(last.lowercased())
    }
    private func type(_ text: String, oneLine: String?) {
        let s = Shared.settings(), p = textDocumentProxy
        // A search field has one line, and a line break in it would already send it. The same where the return key says Send or Next.
        let single: Set<UIReturnKeyType> = [.search, .go, .google, .yahoo, .route, .send, .join, .next, .done, .continue], text = s.written(p.returnKeyType.map(single.contains) == true ? oneLine ?? text : text, in: nil)
        let keep = Set(s.dictionary.map(\.term).filter { $0.first?.isUppercase == true }.map { $0.lowercased() })
        p.insertText(ContextPolish.formatForCursor(
            text, before: p.documentContextBeforeInput ?? "", after: p.documentContextAfterInput ?? "",
            trailingSpace: s.trailingSpace, preserveCase: keep,
            english: Polish.isEnglish(text.split(separator: " ").map(String.init), language: s.language)))
    }

    // MARK: Put away

    /// The globe key was tapped instead of the panel, or the text field went away: what was said is typed all the same, if it still can be.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        trace("willDisappear animated=\(animated)")
        // iOS slides the keyboard away together with its text field, but swaps two keyboards without a slide.
        // After a slide this panel would come up by itself the next time. Apple's keyboard should, so it is given back now.
        // iOS does not always do it, so the panel also waits for a tap the next time.
        if animated { advanceToNextInputMode(); Shared.leftOpen = true }
        begun = false
        guard step != .resting, let d = dictation else {
            // It may still be on, ready for another try.
            (mic as? WebMicrophone)?.halt(); dictation?.finishNow(); dictation = nil
            return
        }
        let was = step
        // The text field is gone, or the model is still being read: the text is kept and offered the next time.
        guard !animated, Self.engine.state == .ready else {
            keepWhatWasSaid()
            if !animated { Shared.leftOpen = false }
            Log.write("keyboard: put away while \(was), the text will be kept")
            return
        }
        step = .resting
        (mic as? WebMicrophone)?.halt()
        Shared.leftOpen = false
        let turn = turn; self.turn = nil
        d.finishNow(nothing: { [mail] in mail.nothing() })
        let t = nowMs(), inTime = mail.wait(1.5), hold = inTime ? nil : Holding()
        // Also one that came in between, or was on its way here already.
        let e = mail.close(to: { [weak d] in Self.store($0); turn?.done(); if let d { Self.readKept(d) }; hold?.done() })
        var typed = false
        if case .finished(let r)? = e, isSameField {
            type(r.text, oneLine: r.oneLine); typed = arrived(r.text)
            Said.keep(r, typed: typed); Shared.worked = true
        } else if let e { Self.store(e) }
        if e != nil { hold?.done() }
        self.hold?.done(); self.hold = nil
        Log.write(String(format: "keyboard: put away while %@, waited %.0f ms, %@", "\(was)", nowMs() - t, typed ? "typed" : e != nil ? "nothing sure enough to type" : inTime ? "nothing to type" : "not ready in time"))
        if inTime || e != nil { turn?.done(); readKept() }
        dictation = nil                                  // iOS makes a new panel next time
    }
    /// Text that comes when the panel is gone: kept, and offered the next time. Not on the main thread, so that nothing can come in between.
    private static func store(_ e: Dictation.Event) {
        let safe: Bool
        switch e {
        case .finished(let r): safe = Said.keep(r, typed: false)
        case .unsure(let r): safe = Said.keep(r, typed: false, unsure: true)
        case .nothingHeard(let r?): safe = Said.keep(r, typed: false, cleared: true)
        default: return
        }
        Log.write(safe ? "keyboard: a text came too late to be typed and was kept" : "keyboard: a text came too late to be typed and could not be saved")
        DispatchQueue.main.async { NotificationCenter.default.post(name: kept, object: nil) }
    }
    /// The model works: what was said while it did not is turned into text now, for the app's list. A new dictation goes first.
    private func readKept() {
        guard Self.engine.state == .ready else { return }
        makeDictation()
        if let dictation { Self.readKept(dictation) }
    }
    nonisolated private static func readKept(_ d: Dictation) {
        DispatchQueue.global(qos: .utility).async {
            guard !Turn.isOn, !Said.sounds.all().isEmpty else { return }
            let hold = Holding()
            d.readKept(Said.sounds, aborted: { Turn.isOn }, each: { r, date, unsure in
                let safe = Said.add(Said(r, typed: false, unsure: unsure, date: date))
                DispatchQueue.main.async { NotificationCenter.default.post(name: Self.kept, object: nil) }
                return safe
            }, done: { hold.done() })
        }
    }
    private static let kept = Notification.Name("whisper-ultra.kept")
}

private extension Dictation.Event {
    /// With this one the dictation is over.
    var isLast: Bool { switch self { case .finished, .unsure, .nothingHeard, .cancelled, .problem: true; default: false } }
}

/// Between a dictation and the panel. A text stays in here until somebody takes it, so that none gets lost when the panel goes just then.
private final class Mail: @unchecked Sendable {
    private let lock = NSLock(), came = DispatchSemaphore(value: 0)
    private var last: [Dictation.Event] = [], none = false, late: ((Dictation.Event) -> Void)?
    /// Called on the main thread.
    var panel: ((Dictation.Event) -> Void)?

    /// On the dictation's own queue.
    func got(_ e: Dictation.Event) {
        let isLast = e.isLast
        let late = lock.withLock { if self.late == nil, isLast { last.append(e) }; return self.late }
        if let late { if isLast { late(e) }; return }
        if isLast { came.signal() }
        DispatchQueue.main.async { [self] in
            if !isLast { if lock.withLock({ self.late == nil }) { panel?(e) } } else if let e = lock.withLock({ last.isEmpty ? nil : last.removeFirst() }) { panel?(e) }
        }
    }
    /// No text is on its way any more.
    func nothing() { lock.withLock { none = true }; came.signal() }
    /// Until there is a text, or there will be none. False when it takes too long.
    func wait(_ seconds: Double) -> Bool {
        let end = DispatchTime.now() + seconds
        while !lock.withLock({ none || !last.isEmpty }) { if came.wait(timeout: end) == .timedOut { return false } }
        return true
    }
    /// The panel goes. Gives what it has not seen yet; the rest goes to `late`.
    func close(to late: @escaping (Dictation.Event) -> Void) -> Dictation.Event? { lock.withLock { self.late = late; return last.isEmpty ? nil : last.removeFirst() } }
}

/// Somebody is talking or waits for the text: nothing else may keep the model busy.
/// Each dictation has its own. The text of one that was put away may come when the next one has begun.
private final class Turn: Sendable {
    private static let running = Atomic<Int>(0)
    private let over = Atomic<Bool>(false)
    static var isOn: Bool { running.load(ordering: .relaxed) > 0 }
    init() { Self.running.add(1, ordering: .relaxed) }
    func done() { if !over.exchange(true, ordering: .relaxed) { Self.running.subtract(1, ordering: .relaxed) } }
    deinit { done() }
}

/// Asks iOS not to stop the keyboard until a text is safe. Nothing waits for it.
private final class Holding: @unchecked Sendable {
    private let over = DispatchSemaphore(value: 0)
    init() {
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Keeping what was said") { [over] expired in
            if expired { over.signal() } else { _ = over.wait(timeout: .now() + 60) }
        }
    }
    func done() { over.signal() }
}
