import AppKit
import Carbon.HIToolbox
import WhisperUltraKit

/// Puts text where the cursor is: clipboard, ⌘V, and your old clipboard back.
/// The text is handed over only when the other app asks for it. So there is no guessing how long to wait: the old
/// clipboard returns right after the text was taken, and if nobody takes it you are told instead of losing it.
@MainActor final class Paster: NSObject, NSPasteboardItemDataProvider {
    enum Outcome: Equatable {
        case taken(Double)      // ms between ⌘V and the moment the other app took it
        case copied             // nobody took it: it stays on the clipboard
        case lost               // nobody took it, and something else was copied meanwhile, which is left alone
        case locked             // the screen was locked before its turn came
        case elsewhere          // when its turn came, another app was in front: nothing was pressed
    }
    private enum What { case text(String), file(URL) }
    private struct Job { var what: What; let make: (() -> String)?, still: () -> Bool, landed: () -> Bool?, nowhere: () -> Bool, done: (Outcome) -> Void }

    nonisolated static let mark: Int64 = 0x4D75726D
    private let board: NSPasteboard
    private var now: Job?, settling = false, waiting: [Job] = []          // one at a time: the next one goes when this one was taken
    private var saved: [NSPasteboardItem] = [], savedCount = -1, ours = -1, sentAt = 0.0, round = 0
    /// The checks replace this, so that they never type into anything.
    var press: () -> Void = { Paster.commandV() }
    var isStuck: () -> Bool = { false }
    var passwordStays = 45.0
    /// The app that ⌘V went to. Somebody may have gone on to another one while it is stuck.
    private var into: pid_t?

    init(board: NSPasteboard = .general) {
        self.board = board; super.init()
        isStuck = { [weak self] in ScreenContext.isStuck(self?.into) }
    }

    /// Called at key down, while the person speaks, so that nothing has to be copied at the end.
    func remember() {
        guard now == nil, !settling, board.changeCount != ours, board.changeCount != savedCount else { return }
        savedCount = board.changeCount
        // The other app may have to make each format first. A big table comes in twenty of them, and the first few are enough to paste it again.
        let began = nowMs(), needed: Set<NSPasteboard.PasteboardType> = [.string, .fileURL, .URL, .png, .tiff, Self.concealed]
        saved = (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for t in item.types where nowMs() - began < 250 || needed.contains(t) && !(t == .tiff && copy.types.contains(.png)) { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
            return copy
        }
        if nowMs() - began > 100 { Log.write(String(format: "clipboard: remembered in %.0f ms", nowMs() - began)) }
    }
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    /// The dictation ended without a text: nobody needs the copy any more, and it may be a password.
    func forget() { if now == nil, !settling, waiting.isEmpty { saved = []; savedCount = -1 } }

    /// `still`: is the place it is for in front? Asked again right before ⌘V, because it may have to wait for the one before.
    /// `landed`: did the cursor move since? Nil when nobody can tell.
    /// `nowhere`: is it certain that it went into no text box? Asked at the end, when the cursor has not moved. Then `done` comes once more, with `.copied`.
    func paste(_ s: String, still: @escaping () -> Bool = { true }, landed: @escaping () -> Bool? = { nil }, nowhere: @escaping () -> Bool = { false }, done: @escaping (Outcome) -> Void) { paste(making: { s }, still: still, landed: landed, nowhere: nowhere, done: done) }
    /// `making` is asked when its turn has come: what is in front of the cursor may be the text before it.
    func paste(making: @escaping () -> String, still: @escaping () -> Bool = { true }, landed: @escaping () -> Bool? = { nil }, nowhere: @escaping () -> Bool = { false }, done: @escaping (Outcome) -> Void) { add(Job(what: .text(""), make: making, still: still, landed: landed, nowhere: nowhere, done: done)) }
    func paste(file: URL, still: @escaping () -> Bool = { true }, done: @escaping (Outcome) -> Void) { add(Job(what: .file(file), make: nil, still: still, landed: { nil }, nowhere: { false }, done: done)) }
    private func add(_ j: Job) { waiting.append(j); next() }

    /// The screen was locked: what still waits for its turn is not typed any more.
    func giveUp() { let l = waiting; waiting = []; for j in l { j.done(.locked) } }

    private func next() {
        guard now == nil, !settling, var job = waiting.first else { return }
        waiting.removeFirst()
        guard job.still() else { job.done(.elsewhere); next(); return }
        if let make = job.make { job.what = .text(make()) }
        remember()
        now = job; round += 1
        let item = NSPasteboardItem()
        switch job.what { case .text: item.setDataProvider(self, forTypes: [.string]); case .file: item.setDataProvider(self, forTypes: [.fileURL]) }
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: .init("org.nspasteboard.AutoGeneratedType"))
        board.clearContents(); board.writeObjects([item])
        ours = board.changeCount
        sentAt = nowMs(); into = NSWorkspace.shared.frontmostApplication?.processIdentifier
        press()
        look(round, after: 2.5)
    }
    /// Did anybody take it? An app that is stuck still will, once it is itself again, so it gets a little longer.
    private func look(_ mine: Int, after: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + after) { [self] in
            guard mine == round, let job = now else { return }
            if nowMs() - sentAt < 12_000, board.changeCount == ours, isStuck() { look(mine, after: 1); return }
            let mineStill = board.changeCount == ours
            if mineStill { switch job.what { case .text(let s): copy(s); case .file(let u): board.clearContents(); board.writeObjects([u as NSURL]); savedCount = -1; saved = [] } }
            now = nil
            job.done(mineStill ? .copied : .lost)
            next()
        }
    }
    /// For somebody to paste. False while another text is on its way through the clipboard.
    func leave(_ s: String) -> Bool { guard now == nil, !settling else { return false }; copy(s); return true }
    func leave(file: URL) -> Bool { guard now == nil, !settling else { return false }; board.clearContents(); board.writeObjects([file as NSURL]); savedCount = -1; saved = []; return true }
    func copy(_ s: String) { board.clearContents(); board.setString(s, forType: .string); savedCount = -1; saved = [] }

    /// macOS calls this on the main thread when another app reads the clipboard.
    nonisolated func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        nonisolated(unsafe) let item = item
        MainActor.assumeIsolated { hand(item) }
    }
    private func hand(_ item: NSPasteboardItem) {
        guard let job = now else { return }
        switch job.what { case .text(let s): item.setString(s, forType: .string); case .file(let u): item.setString(u.absoluteString, forType: .fileURL) }
        now = nil; settling = true
        job.done(.taken(nowMs() - sentAt))
        settle(job, from: nowMs())
    }
    /// Whoever read it first may have been a clipboard manager, and the app itself is only about to. So the text stays there until the
    /// cursor has moved, or a little longer when that cannot be seen. Not from in `hand`: somebody is still reading then.
    private func settle(_ job: Job, from: Double, after: Double = 0.1) {
        DispatchQueue.main.asyncAfter(deadline: .now() + after) { [self] in
            let past = nowMs() - from
            if board.changeCount == ours {              // otherwise someone copied something new: leave it
                let landed = job.landed()
                if landed != true {
                    if past < (landed == nil ? 700 : 1500) { settle(job, from: from); return }
                    // An app that is stuck has not read it yet: it would paste the old clipboard.
                    if past < 12_000, isStuck() { settle(job, from: from, after: 0.4); return }
                }
                if landed != true, case .text(let s) = job.what, job.nowhere() { copy(s); ours = -1; job.done(.copied) }
                else if waiting.isEmpty { putBack() }
            }
            settling = false
            next()
        }
    }

    private func putBack() {
        board.clearContents()
        if !saved.isEmpty { board.writeObjects(saved) }
        // A password manager takes its password away after a while, but only if nothing touched the clipboard. So this does it instead.
        if saved.contains(where: { $0.types.contains(Self.concealed) }) {
            let count = board.changeCount
            DispatchQueue.main.asyncAfter(deadline: .now() + passwordStays) { [board] in if board.changeCount == count { board.clearContents() } }
        }
        savedCount = -1; saved = []; ours = -1
    }
    /// A text is on its way through the clipboard.
    var isBusy: Bool { now != nil || settling }
    /// The app is ending. A text that nobody took stays on the clipboard; otherwise the old clipboard returns now.
    func finishNow() {
        guard isBusy, board.changeCount == ours else { return }
        round += 1
        if let job = now {
            switch job.what { case .text(let s): copy(s); case .file(let u): board.clearContents(); board.writeObjects([u as NSURL]) }
            now = nil
        } else { putBack() }
    }

    nonisolated static func commandV() {
        let source = CGEventSource(stateID: .privateState)
        let v = CGKeyCode(keyCode(for: "v") ?? 9)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: down)
            e?.flags = .maskCommand
            e?.setIntegerValueField(.eventSourceUserData, value: mark)
            e?.post(tap: .cgSessionEventTap)
        }
    }
    /// Where "v" sits on the keyboard layout in use.
    nonisolated private static func keyCode(for letter: String) -> Int? {
        guard Thread.isMainThread, let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { p in
            let layout = p.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
            for code in [9] + Array(0..<50) {
                var dead: UInt32 = 0, n = 0, ch = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &ch)
                if String(utf16CodeUnits: ch, count: n) == letter { return code }
            }
            return nil
        }
    }
}
