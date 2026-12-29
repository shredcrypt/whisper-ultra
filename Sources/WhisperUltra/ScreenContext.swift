import AppKit
import ApplicationServices
import Foundation
import WhisperUltraKit

/// Thin macOS Accessibility snapshot captured at key down.
/// Supplies dynamic on-screen vocabulary, cursor-aware spacing/casing, and post-paste edit auto-learning.
/// Nothing captured here is ever logged or written to disk.
@MainActor final class ScreenContext {
    let id = UUID()
    let appBundleID: String
    let windowTitle: String
    let textBeforeCursor: String
    let textAfterCursor: String
    let cursorLocation: Int?
    let extraTerms: [String]
    let focusedElement: AXUIElement?

    private init(
        appBundleID: String,
        windowTitle: String,
        textBeforeCursor: String,
        textAfterCursor: String,
        cursorLocation: Int?,
        extraTerms: [String],
        focusedElement: AXUIElement?
    ) {
        self.appBundleID = appBundleID
        self.windowTitle = windowTitle
        self.textBeforeCursor = textBeforeCursor
        self.textAfterCursor = textAfterCursor
        self.cursorLocation = cursorLocation
        self.extraTerms = extraTerms
        self.focusedElement = focusedElement
    }

    private static var enabledManualAX: Set<pid_t> = []

    /// Enables Electron/Chromium lazy Accessibility (`AXManualAccessibility`) once per PID when focused element is absent.
    private static func focusedElementWithElectronFallback(for appEl: AXUIElement, pid: pid_t) -> AXUIElement? {
        if let el = copyElement(appEl, kAXFocusedUIElementAttribute as CFString) { return el }
        guard !enabledManualAX.contains(pid) else { return nil }
        if enabledManualAX.count > 64 { enabledManualAX.removeAll() }
        enabledManualAX.insert(pid)
        AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        return copyElement(appEl, kAXFocusedUIElementAttribute as CFString)
    }

    /// Captures the frontmost window title and text around the cursor (< 3 ms, bounded by a 50 ms AX timeout).
    static func capture() -> ScreenContext? {
        guard AXIsProcessTrusted() else { return nil }
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        let bundleID = front.bundleIdentifier ?? ""
        let pid = front.processIdentifier
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.025)

        let rawFocused = focusedElementWithElectronFallback(for: appEl, pid: pid)

        var winTitle = ""
        if let win = copyElement(appEl, kAXFocusedWindowAttribute as CFString) {
            AXUIElementSetMessagingTimeout(win, 0.025)
            winTitle = copyString(win, kAXTitleAttribute as CFString) ?? ""
        }
        var focused: AXUIElement?
        var before = "", after = "", surrounding = ""
        var cursorLoc: Int?

        if let el = rawFocused {
            AXUIElementSetMessagingTimeout(el, 0.025)
            // Never read or observe password / secure text fields.
            let subrole = copyString(el, kAXSubroleAttribute as CFString)
            if subrole != (kAXSecureTextFieldSubrole as String) {
                focused = el
                if let value = copyString(el, kAXValueAttribute as CFString), !value.isEmpty {
                    let ns = value as NSString
                    if let range = copyRange(el, kAXSelectedTextRangeAttribute as CFString),
                       range.location >= 0, range.location <= ns.length {
                        let loc = range.location
                        let end = min(ns.length, loc + max(0, range.length))
                        cursorLoc = loc
                        let bStart = max(0, loc - 240)
                        before = ns.substring(with: NSRange(location: bStart, length: loc - bStart))
                        let aLen = min(120, ns.length - end)
                        after = ns.substring(with: NSRange(location: end, length: aLen))
                        let sStart = max(0, loc - 900)
                        let sLen = min(1800, ns.length - sStart)
                        surrounding = ns.substring(with: NSRange(location: sStart, length: sLen))
                    } else {
                        surrounding = ns.length > 1600 ? ns.substring(to: 1600) : value
                    }
                }
            }
        }

        let terms = ContextPolish.extractTerms(windowTitle: winTitle, surroundingText: surrounding)
        return ScreenContext(
            appBundleID: bundleID,
            windowTitle: winTitle,
            textBeforeCursor: before,
            textAfterCursor: after,
            cursorLocation: cursorLoc,
            extraTerms: terms,
            focusedElement: focused
        )
    }

    /// Text boxes that take a single line only, and terminals.
    static func isOneLine(_ el: AXUIElement?) -> Bool {
        if let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, terminals.contains(app) { return true }
        guard let el, let role = copyString(el, kAXRoleAttribute as CFString) else { return false }
        return role == kAXTextFieldRole || role == kAXComboBoxRole
    }
    private static let terminals: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty",
                                                 "com.github.wez.wezterm", "org.alacritty", "co.zeit.hyper", "org.tabby"]

    /// Fresh lightweight cursor snapshot right before pasting (in case the user moved the cursor while speaking).
    struct CursorSnapshot {
        let textBeforeCursor: String
        let textAfterCursor: String
        let cursorLocation: Int?
        /// Behind what is selected.
        let end: Int
        let value: String
        let focusedElement: AXUIElement
    }

    static func captureCursor() -> CursorSnapshot? {
        guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = front.processIdentifier
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.025)
        guard let el = focusedElementWithElectronFallback(for: appEl, pid: pid) else { return nil }
        AXUIElementSetMessagingTimeout(el, 0.025)
        if copyString(el, kAXSubroleAttribute as CFString) == (kAXSecureTextFieldSubrole as String) { return nil }
        guard let value = copyString(el, kAXValueAttribute as CFString) else { return nil }
        let ns = value as NSString
        guard let range = copyRange(el, kAXSelectedTextRangeAttribute as CFString),
              range.location >= 0, range.location <= ns.length else { return nil }
        let loc = range.location
        let end = min(ns.length, loc + max(0, range.length))
        let bStart = max(0, loc - 240)
        let before = ns.substring(with: NSRange(location: bStart, length: loc - bStart))
        let aLen = min(120, ns.length - end)
        let after = ns.substring(with: NSRange(location: end, length: aLen))
        return CursorSnapshot(textBeforeCursor: before, textAfterCursor: after, cursorLocation: loc, end: end, value: value, focusedElement: el)
    }
    /// The cursor is certainly in no text box: a list of files or a button has it. Most apps that cannot be asked do have one.
    static func isInNoBox() -> Bool {
        guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        guard let el = copyElement(app, kAXFocusedUIElementAttribute as CFString), let role = copyString(el, kAXRoleAttribute as CFString) else { return false }
        return [kAXListRole, kAXOutlineRole, kAXBrowserRole, kAXButtonRole, kAXImageRole].contains(role)
    }

    /// The app, and with `closely` the box and the window that the cursor is in.
    static func place(closely: Bool) -> Place? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        guard closely, AXIsProcessTrusted() else { return Place(pid: pid) }
        // Real ones only: our own ⌘V is not among them.
        func ago(_ t: CGEventType) -> Double { nowMs() - CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: t) * 1000 }
        let click = ago(.leftMouseDown), acted = max(click, ago(.keyDown))
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.025)
        guard let box = copyElement(app, kAXFocusedUIElementAttribute as CFString), let window = copyElement(app, kAXFocusedWindowAttribute as CFString) else { return Place(pid: pid, actedAt: acted) }
        AXUIElementSetMessagingTimeout(window, 0.025)
        AXUIElementSetMessagingTimeout(box, 0.025)
        var p = Place(pid: pid, box: box, window: window, title: copyString(window, kAXTitleAttribute as CFString))
        var all: CFArray?
        if AXUIElementCopyMultipleAttributeValues(box, [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute] as CFArray, [], &all) == .success, let all = all as? [AnyObject], all.count == 3 {
            p.role = all[0] as? String
            var at = CGPoint.zero, size = CGSize.zero
            if CFGetTypeID(all[1]) == AXValueGetTypeID(), CFGetTypeID(all[2]) == AXValueGetTypeID(), AXValueGetValue(all[1] as! AXValue, .cgPoint, &at), AXValueGetValue(all[2] as! AXValue, .cgSize, &size) { p.frame = CGRect(origin: at, size: size) }
        }
        p.actedAt = acted; p.clickedAt = click; p.pointer = CGEvent(source: nil)?.location
        p.isTerminal = NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(terminals.contains) == true
        return p
    }
    /// This app does not answer at all right now: it is busy, and will take the text when it is done.
    static func isStuck(_ pid: pid_t?) -> Bool {
        guard AXIsProcessTrusted(), let pid, pid != getpid() else { return false }
        let app = AXUIElementCreateApplication(pid); var ref: CFTypeRef?
        AXUIElementSetMessagingTimeout(app, 0.2)
        return AXUIElementCopyAttributeValue(app, kAXRoleAttribute as CFString, &ref) == .cannotComplete
    }

    /// Reads the current value of the previously focused element (if it still responds).
    nonisolated static func readFieldValue(of element: AXUIElement, wait: Float = 0.025) -> String? {
        AXUIElementSetMessagingTimeout(element, wait)
        return copyString(element, kAXValueAttribute as CFString)
    }

    /// Where the cursor stands in it.
    nonisolated static func cursor(in element: AXUIElement) -> Int? { AXUIElementSetMessagingTimeout(element, 0.025); return copyRange(element, kAXSelectedTextRangeAttribute as CFString).map { $0.location + $0.length } }

    private static func copyElement(_ el: AXUIElement, _ attr: CFString) -> AXUIElement? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr, &ref) == .success, let ref else { return nil }
        guard CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        return (ref as! AXUIElement)
    }

    nonisolated private static func copyString(_ el: AXUIElement, _ attr: CFString) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr, &ref) == .success, let s = ref as? String else { return nil }
        return s
    }

    nonisolated private static func copyRange(_ el: AXUIElement, _ attr: CFString) -> CFRange? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr, &ref) == .success, let ref else { return nil }
        guard CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        let axVal = ref as! AXValue
        guard AXValueGetType(axVal) == .cfRange else { return nil }
        var range = CFRange()
        return AXValueGetValue(axVal, .cfRange, &range) ? range : nil
    }
}

/// Where a text belongs.
struct Place {
    let pid: pid_t
    var box: AXUIElement? = nil, window: AXUIElement? = nil, title: String? = nil, at = nowMs()
    var role: String? = nil, frame: CGRect? = nil
    /// The last click or key of the person.
    var actedAt = -Double.infinity
    var clickedAt = -Double.infinity, pointer: CGPoint? = nil, isTerminal = false

    @MainActor static func now(closely: Bool) -> Place? { ScreenContext.place(closely: closely) }
    /// Another app, or another box in another window or tab. Some apps make their boxes anew all the time, so that alone says nothing,
    /// and neither does a title that only counts something. What is not known counts as the same.
    /// When somebody clicked or typed since, less is enough: another chat may well be in the same box, or another box in the same window.
    func isSame(as o: Place) -> Bool {
        guard pid == o.pid else { return false }
        // An app that does not say where the cursor is: it may be anywhere once somebody has clicked or typed.
        guard let box, let window, let b = o.box, let w = o.window else { return actedAt <= o.at }
        let sameBox = CFEqual(box, b)
        if actedAt > o.at {
            // The title of a terminal is what runs in it.
            if sameBox, isTerminal { return true }
            // Another chat has been picked from the list at its side, in an app that does not say so.
            if clickedAt > o.at, let p = pointer, let f = frame, !f.insetBy(dx: -40, dy: -40).contains(p) { return false }
            guard CFEqual(window, w), Self.exact(title) == Self.exact(o.title) else { return false }
            guard !sameBox, let f = frame, let g = o.frame else { return true }
            // One that was made anew is where the old one was. It may have grown, up or down.
            return role == o.role && abs(f.minX - g.minX) < 3 && (abs(f.minY - g.minY) < 3 || abs(f.maxY - g.maxY) < 3)
        }
        return sameBox || CFEqual(window, w) && Self.plain(title) == Self.plain(o.title)
    }
    /// "(3) Inbox •" is still "Inbox".
    static func plain(_ t: String?) -> String { String((t ?? "").lowercased().filter(\.isLetter)) }
    /// "Ticket 1041" is not "Ticket 1042", but "(3) Anna" is "Anna", and so is one that has only been saved.
    static func exact(_ t: String?) -> String {
        let t = (t ?? "").lowercased().replacing(#/[(\[]\d+\+?[)\]]/#, with: "").replacing(#/\b\d+\+? (new|unread)( (item|message|notification|email|mention|chat|reply|replie)s?)?\b/#, with: "")
        return t.split { !$0.isLetter && !$0.isNumber }.filter { !["edited", "saved", "saving", "autosaved", "unsaved", "modified"].contains($0) }.joined(separator: " ")
    }
}
