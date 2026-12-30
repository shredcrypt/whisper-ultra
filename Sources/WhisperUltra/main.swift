import AppKit
import WhisperUltraKit
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var item: NSStatusItem!
    private var window: NSWindow?
    private var poll: Timer?
    private let app = AppState.shared

    func applicationDidFinishLaunching(_ n: Notification) {
        Log.write("start: Whisper Ultra \(VersionCheck.running?.number ?? "?") (\(VersionCheck.running?.build ?? "?"))")
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        app.onChange = { [weak self] in self?.drawIcon() }
        app.start(); drawIcon()
        watchPermissions()
        // Only opens by itself when something has to be done first.
        if !CommandLine.arguments.contains("--quiet"), !app.isReady || app.handyRunning || app.formerRunning || CommandLine.arguments.contains("--show") { openWindow() }
        watchForHandy()
        if VersionCheck.isRelease {
            let t = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { if let self { self.app.version.tick(on: self.app.settings.updatesItself, away: self.isAway) } }
            }
            t.tolerance = 30
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppState.shared.refreshPermissions(); AppState.shared.engine.thread.run {} }
        }
        // Accessibility was switched on or off for some app, maybe this one. The list is only right a moment later.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(allowed), name: .init("com.apple.accessibility.api"), object: nil, suspensionBehavior: .deliverImmediately)
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(back), name: n, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(unlocked), name: .init("com.apple.screenIsUnlocked"), object: nil, suspensionBehavior: .deliverImmediately)
        // Nobody is there any more: the microphone goes off, and nothing is typed into the lock screen.
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(away), name: n, object: nil)
        }
        // Without `deliverImmediately` it would only come when this app is in front.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(away), name: .init("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
    }
    /// Three minutes without a key or the mouse, the window is closed, and nothing is being said, typed, played or corrected.
    private var isAway: Bool {
        window == nil && !app.isDictating && !app.isWorking && !app.isTesting && !app.paster.isBusy && app.playing == nil && app.drafts.isEmpty && app.puttingBack.isEmpty
            && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 180
    }
    @objc private func away(_ n: Notification) { app.setAside(n.name.rawValue) }
    @objc private func allowed(_ n: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MainActor.assumeIsolated { AppState.shared.refreshPermissions(); self.watchPermissions() } }
    }
    @objc private func unlocked(_ n: Notification) { app.back() }
    /// Awake, but usually still locked: then `unlocked` comes later.
    @objc private func back(_ n: Notification) {
        guard (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool != true else { return }
        app.back()
    }
    /// Handy may start later, for example after a restart. Both would type then.
    private func watchForHandy() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier.map({ [AppState.handy, AppState.former].contains($0) }) == true else { return }
            MainActor.assumeIsolated { Log.write("start: another dictation app was opened too"); AppState.shared.refreshPermissions(); self?.openWindow() }
        }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { openWindow(); return true }
    /// What was said until now still gets into the history. That takes a fraction of a second.
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard app.isWorking || app.paster.isBusy else { return .terminateNow }
        app.setAside("quitting", quitting: true)
        let end = nowMs() + 5000, app = app
        func look() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { MainActor.assumeIsolated {
                if app.isWorking || app.paster.isBusy, nowMs() < end { look(); return }
                // Its text may still be on the way to the main thread.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { NSApp.reply(toApplicationShouldTerminate: true) } }
            } }
        }
        look()
        return .terminateLater
    }
    func applicationWillTerminate(_ n: Notification) {
        app.engine.cancelPendingANEAttempt()            // clean quit mid-warm-up must not falsely rest ANE
        app.paster.finishNow()                          // the old clipboard is back
        app.commitDrafts()                              // learned from now, or at the next start
        app.edits.finishNow()                           // an edit made just now still counts
        app.dictation?.keptNow()                        // no text yet: its sound is read at the next start
        app.mic.restoreVolume(); app.voices.queue.sync {}; History.flush(); Log.flush()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }

    private func drawIcon() {
        let name: String, help: String
        if !app.isReady { name = "exclamationmark.bubble"; help = L("Whisper Ultra needs your permission. Click to see what to do.") }
        else if case .failed = app.modelState { name = "exclamationmark.bubble"; help = L("The speech model is not working. Click to see what to do.") }
        else { name = app.isDictating ? "waveform.circle.fill" : "waveform"; help = "Whisper Ultra" }
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: help)
        item.button?.toolTip = help
    }

    /// Never seen, but text fields need the usual ⌘C, ⌘V and ⌘W.
    static func buildMenu() {
        let bar = NSMenu(), a = NSMenuItem(), e = NSMenuItem()
        a.submenu = NSMenu(); a.submenu!.addItem(withTitle: L("Quit Whisper Ultra"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        e.submenu = NSMenu(title: L("Edit"))
        for (t, s, k) in [(L("Undo"), "undo:", "z"), (L("Cut"), "cut:", "x"), (L("Copy"), "copy:", "c"), (L("Paste"), "paste:", "v"), (L("Select All"), "selectAll:", "a"), (L("Close"), "performClose:", "w")] {
            e.submenu!.addItem(withTitle: t, action: Selector((s)), keyEquivalent: k)
        }
        bar.addItem(a); bar.addItem(e); NSApp.mainMenu = bar
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        app.refreshPermissions()
        m.removeAllItems()
        func add(_ title: String, _ action: Selector? = nil, _ key: String = "") { let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.target = self; m.addItem(i) }
        switch app.modelState {
        case _ where !app.isReady: add(L("Finish setting up…"), #selector(open))
        case .downloading(let p): add(L("Downloading the speech model, {1}%", Int(p * 100)))
        case .loading, .missing: add(L("Getting the speech model ready…"))
        case .failed: add(L("The speech model is not working…"), #selector(open))
        case .ready, .asleep: add(L("Hold {1} and speak", app.settings.shortcutKey.short))
        }
        m.addItem(.separator())
        if let last = app.history.first(where: { !$0.text.isEmpty }) {
            add(L("Copy last text"), #selector(copyLast))
            let i = NSMenuItem(title: "“" + last.text.prefix(48) + (last.text.count > 48 ? "…" : "") + "”", action: nil, keyEquivalent: ""); m.addItem(i)
            if app.history.first.map(app.canPutBack) == true { add(L("That was me"), #selector(thatWasMe)) }
            m.addItem(.separator())
        }
        let left = app.givenUp()
        if !left.isEmpty {
            add(L("{1} s could not be turned into text. Try again", max(1, left.map(KeptSounds.count).reduce(0, +) / 16_000)), #selector(tryKeptAgain))
            m.addItem(.separator())
        }
        add(L("Only my voice"), #selector(ownVoice)); m.items.last?.state = app.settings.onlyMyVoice ? .on : .off
        add(L("Settings and history…"), #selector(open), ",")
        add(L("Quit Whisper Ultra"), #selector(quit), "q")
    }
    @objc private func copyLast() { if let t = app.history.first(where: { !$0.text.isEmpty })?.text { app.paster.copy(t) } }
    @objc private func thatWasMe() { if let h = app.history.first { app.thatWasMe(h.id) } }
    @objc private func tryKeptAgain() { app.tryKeptAgain() }
    @objc private func ownVoice() { app.toggleOwnVoice() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func open() { openWindow() }

    func openWindow() {
        if window == nil {
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 620, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Whisper Ultra"; w.isReleasedWhenClosed = false; w.delegate = self; w.center()
            w.contentView = NSHostingView(rootView: MainView(app: app))
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil); NSApp.activate()
        app.refreshPermissions()
        watchPermissions()
    }
    /// macOS does not say when a permission was given, so look once a second while the window is open or something is still missing.
    private func watchPermissions() {
        poll?.invalidate()
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                AppState.shared.refreshPermissions()
                if let self, self.window == nil, AppState.shared.isReady, AppState.shared.hotkey.isRunning { self.poll?.invalidate(); self.poll = nil }
            }
        }
    }
    func windowDidBecomeKey(_ n: Notification) { app.version.look() }
    func windowWillClose(_ n: Notification) {
        app.stopTest(); app.stopPlaying(); app.commitDrafts()
        window?.contentView = nil; window = nil         // gives its memory back
        watchPermissions()                              // stops by itself once everything is allowed
        NSApp.setActivationPolicy(.accessory)
    }
}

let args = CommandLine.arguments
if args.contains("--warm-up") {
    // Used by the install script: macOS prepares the model for this app once, which takes a while. Nothing is shown.
    var s = Settings.load()
    _ = s.migrateIfNeeded()
    let e = SpeechEngine(), done = DispatchSemaphore(value: 0), t = nowMs()
    e.onState = { switch $0 { case .ready, .failed: done.signal(); default: break } }
    e.prepare(s); done.wait(); e.settle(120)
    if s.onlyMyVoice { VoiceFilter.warmUp() }
    print(String(format: "model \(e.state) after %.1f s, memory %.0f MB", (nowMs() - t) / 1000, Memory.footprintMB()))
    exit(e.state == .ready ? 0 : 1)
}
if args.contains("--check-version") || args.contains("--check-paste") || args.contains("--check-history") || args.contains("--check-pictures") {
    MainActor.assumeIsolated { AppChecks.run(args) }
} else {
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        NSApp.setActivationPolicy(.accessory)
        AppDelegate.buildMenu()
        withExtendedLifetime(delegate) { NSApp.run() }
    }
}
