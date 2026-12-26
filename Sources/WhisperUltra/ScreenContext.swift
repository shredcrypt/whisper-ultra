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
        return CursorSnapshot(textBeforeCursor: before, textAfterCursor: after, cursorLocation: loc, focusedElement: el)
    }

    /// Reads the current value of the previously focused element (if it still responds).
    nonisolated static func readFieldValue(of element: AXUIElement, wait: Float = 0.025) -> String? {
        AXUIElementSetMessagingTimeout(element, wait)
        return copyString(element, kAXValueAttribute as CFString)
    }

    /// Where the cursor stands in it.
    nonisolated static func cursor(in element: AXUIElement) -> Int? { copyRange(element, kAXSelectedTextRangeAttribute as CFString).map { $0.location + $0.length } }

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
