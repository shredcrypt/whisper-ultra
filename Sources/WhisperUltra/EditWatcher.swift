import AppKit
import WhisperUltraKit

/// Notices when a text is changed in the app it was typed into, so that Whisper Ultra can learn from it.
/// Reads only the box it typed into, only for a few minutes, never a password box, and keeps nothing of it except the dictated
/// sentence itself. Everything happens on its own background queue; while somebody dictates it rests.
final class EditWatcher: @unchecked Sendable {
    /// A text box somewhere. `value` is nil when it cannot be read right now.
    struct Box { let same: (Box) -> Bool; let element: AXUIElement?; let value: () -> String?; var cursor: () -> Int? = { nil } }
    var onEdit: (UUID, _ pasted: String, _ edited: String, _ early: Bool) -> Void = { _, _, _, _ in }      // on the main thread
    private let queue = DispatchQueue(label: "whisper-ultra.edits", qos: .utility)
    private var trail = EditTrail(), box: Box?, until = 0.0, missingSince = 0.0, cost = 0.0, resting = false
    private var next: DispatchWorkItem?, soon: DispatchWorkItem?
    private var readAt = 0.0, returnAt = 0.0
    private let lock = NSLock()
    private var _watching = false, _keyAt = 0.0, _pressedAt = 0.0          // keys count from when they went down, not from when this queue gets to them
    private var watching: Bool { get { lock.withLock { _watching } } set { lock.withLock { _watching = newValue } } }
    static let minutes = 4.0

    static func box(_ el: AXUIElement) -> Box {
        Box(same: { $0.element.map { CFEqual($0, el) } ?? false }, element: el, value: { ScreenContext.readFieldValue(of: el, wait: 0.25) }, cursor: { ScreenContext.cursor(in: el) })     // a busy app may take its time, nobody waits for this
    }

    /// The other app took the text. It needs a moment until it stands in the box.
    func pasted(_ id: UUID, _ text: String, in b: Box, at location: Int) { queue.async { [self] in find(id, text, b, location, 0) } }
    private func find(_ id: UUID, _ text: String, _ b: Box, _ location: Int, _ round: Int) {
        next?.cancel()
        if let old = box, !old.same(b) { hand(trail.end()) }
        box = b
        if let v = b.value(), trail.add(id, text, near: location, in: v, at: nowMs()) {
            until = nowMs() + Self.minutes * 60_000; missingSince = 0; watching = true; plan(); return
        }
        guard round < 6 else { Log.write("dictionary: the pasted text was not found in the text box, so edits to it cannot be noticed"); if trail.parts.isEmpty { finish() } else { plan() }; return }
        queue.asyncAfter(deadline: .now() + 0.12 * Double(round + 1)) { [self] in find(id, text, b, location, round + 1) }
    }
    /// A key went down somewhere. Which one is not looked at, except whether it was Return, which sends a message.
    func key(isReturn: Bool) {
        guard watching else { return }
        let t = nowMs()
        lock.withLock { if isReturn { _pressedAt = t } else { _keyAt = t } }
        queue.async { [self] in
            if isReturn { returnAt = nowMs(); look(); return }       // not `t`: a very busy Mac may come to it late
            soon?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.look() }
            soon = w; queue.asyncAfter(deadline: .now() + max(0.06, cost * 3 / 1000), execute: w)       // an app that is slow to answer is asked less often
        }
    }
    /// Somebody starts speaking: one last look, then quiet until the text is out.
    func rest(_ on: Bool) { queue.async { [self] in if on, !resting { look() }; resting = on; plan() } }
    /// At the end of the app, on the main thread: what was changed is written down at once.
    func finishNow() {
        let left = queue.sync { () -> [EditTrail.Part] in let p = trail.end(); finish(); return p }
        for p in left { onEdit(p.id, p.pasted, p.text, false) }
    }

    private func finish() { hand(trail.end()); box = nil; next?.cancel(); soon?.cancel(); watching = false }
    private func plan() {
        next?.cancel()
        guard box != nil, !trail.parts.isEmpty, !resting else { if !resting, trail.parts.isEmpty { watching = false; box = nil }; return }
        let w = DispatchWorkItem { [weak self] in self?.look(); self?.plan() }
        next = w; queue.asyncAfter(deadline: .now() + max(0.4, cost * 50 / 1000), execute: w)      // never more than 2 % of one core
    }
    private func look() {
        guard let box, !resting, !trail.parts.isEmpty else { return }
        let t = nowMs(), v = box.value()
        cost = nowMs() - t
        guard let v else {
            if missingSince == 0 { missingSince = t }
            if t - missingSince > 20_000 { Log.write("dictionary: the text box could not be read any longer"); finish() }
            return
        }
        missingSince = 0
        // Whole only if the box was read after the last letter, before Return emptied it.
        let (keyAt, pressedAt) = lock.withLock { (_keyAt, _pressedAt) }
        let sent = t - max(returnAt, pressedAt) < 1500 && readAt > keyAt + 40
        hand(trail.read(v, at: t, sent: sent, cursor: box.cursor))
        readAt = t
        if t > until, t - trail.changedAt > 30_000 { finish() }
    }
    private func hand(_ parts: [EditTrail.Part]) {
        for p in parts { DispatchQueue.main.async { [onEdit] in onEdit(p.id, p.pasted, p.text, p.early) } }
    }
}
