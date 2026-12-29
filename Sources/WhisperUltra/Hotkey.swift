import AppKit
import Synchronization
import WhisperUltraKit

/// Watches one key everywhere on the Mac. Runs on its own thread, so a busy window never delays the key.
final class Hotkey: @unchecked Sendable {
    var onDown: ((Double) -> Void)?, onUp: ((Double) -> Void)?, onEscape: (() -> Void)?, onOther: (() -> Void)?
    /// Any key at all; true for Return.
    var onKey: ((Bool) -> Void)?
    /// Asked on the keyboard thread.
    var isActive: () -> Bool = { false }
    private let lock = NSLock()
    private var _key = ShortcutKey.rightOption
    var key: ShortcutKey { get { lock.withLock { _key } } set { lock.withLock { _key = newValue } } }
    private var _tap: CFMachPort?, loop: CFRunLoop?
    private var tap: CFMachPort? { get { lock.withLock { _tap } } set { lock.withLock { _tap = newValue } } }
    private var down = false, downAt = 0.0, escapeDown = false
    private(set) var isRunning = false
    private let forget = Atomic<Bool>(false)
    /// The screen was locked or the Mac goes to sleep: nobody will see the key come up. Without this it would count as held, and the next press as nothing.
    func letGo() { forget.store(true, ordering: .relaxed) }

    /// False when macOS has not allowed it yet (Accessibility).
    func start() -> Bool {
        if isRunning { return true }
        guard AXIsProcessTrusted() else { return false }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(mask),
                                          callback: { _, type, event, ref in Unmanaged<Hotkey>.fromOpaque(ref!).takeUnretainedValue().handle(type, event) }, userInfo: me) else {
            Log.write("shortcut: macOS refused to share the keyboard"); return false
        }
        self.tap = tap
        let t = Thread { [self] in
            lock.withLock { loop = CFRunLoopGetCurrent() }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()
            CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap)
            if down { down = false; onUp?(nowMs()) }        // nobody will see the key come up
        }
        t.name = "whisper-ultra.keyboard"; t.qualityOfService = .userInteractive; t.start()
        isRunning = true
        Log.write("shortcut: listening for \(key.rawValue)")
        return true
    }

    /// The permission was taken away: the link is dead, also when it is given back.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        let l = lock.withLock { defer { loop = nil; _tap = nil }; return loop }
        if let l { CFRunLoopStop(l) }
        Log.write("shortcut: no longer listening")
    }
    var isAlive: Bool { tap.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false }

    static func isKey(_ c: Int64, _ key: ShortcutKey) -> Bool { c == Int64(code(key)) }
    static func code(_ key: ShortcutKey) -> CGKeyCode { ([.rightOption: 61, .rightCommand: 54, .rightControl: 62, .rightShift: 60, .function: 63] as [ShortcutKey: CGKeyCode])[key]! }
    static func isHeld(_ flags: UInt64, _ key: ShortcutKey) -> Bool {
        flags & ([.rightOption: 0x40, .rightCommand: 0x10, .rightControl: 0x2000, .rightShift: 0x04, .function: 0x800000] as [ShortcutKey: UInt64])[key]! != 0
    }

    func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Without the permission this would only hold up the keyboard.
            guard AXIsProcessTrusted() else {
                DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.refreshPermissions() } }
                return pass
            }
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // The key may have come up while nobody was looking. When it is still held, somebody is still talking.
            if down, !CGEventSource.keyState(.hidSystemState, key: Self.code(key)) { down = false; onUp?(nowMs()) }
            Log.write("shortcut: macOS paused the keyboard link, switched it on again")
            return pass
        }
        if forget.exchange(false, ordering: .relaxed) { down = false }
        let code = event.getIntegerValueField(.keyboardEventKeycode), key = key
        if type == .flagsChanged {
            guard Self.isKey(code, key) else { return pass }
            let held = Self.isHeld(event.flags.rawValue, key)
            if held, !down { down = true; downAt = nowMs(); onDown?(downAt) } else if !held, down { down = false; onUp?(nowMs()) }
            return nil      // other apps never see this key
        }
        if type == .keyDown, event.getIntegerValueField(.eventSourceUserData) != Paster.mark { onKey?(code == 36 || code == 76) }
        if code == 53 {
            if type == .keyDown, isActive() { escapeDown = true; onEscape?(); return nil }
            if type == .keyUp, escapeDown { escapeDown = false; return nil }
            return pass
        }
        // Another key while ours is held right at the start: this was a shortcut such as ⌥E, not speech.
        if type == .keyDown, down, nowMs() - downAt < 700, event.getIntegerValueField(.eventSourceUserData) != Paster.mark { onOther?() }
        return pass
    }
}
