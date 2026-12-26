import AppKit
import WhisperUltraKit
import SwiftUI

/// Looks when the window is opened or clicked, never in the background.
@MainActor @Observable final class VersionCheck {
    static let running = Bundle.main.infoDictionary.flatMap { d in
        (d["CFBundleShortVersionString"] as? String).map { Version.Info(number: $0, build: d["CFBundleVersion"] as? String ?? "") }
    }
    private static let bundle = Bundle.main.bundleURL
    var state = Version.State.checking
    @ObservationIgnored private var online: Result<Version.Info, Version.Problem>?
    @ObservationIgnored private var askedAt = Date.distantPast
    @ObservationIgnored private var asking = false

    func look(again: Bool = false) {
        guard let running = Self.running else { return }
        let installed = (try? Data(contentsOf: Self.bundle.appendingPathComponent("Contents/Info.plist"))).flatMap { Version.Info(plist: $0) }
        if let installed, installed != running { state = .reopen; return }
        if let online { state = Version.state(running: running, installed: installed, online: online) }
        // GitHub hands out the same answer for 5 minutes anyway; after a failure the next click tries again.
        if !again, case .success = online, Date().timeIntervalSince(askedAt) < 300 { return }
        guard !asking else { return }
        asking = true; if online == nil || again { state = .checking }
        Task {
            let o = await Version.fetch()
            online = o; askedAt = Date(); asking = false
            state = Version.state(running: running, installed: installed, online: o)
        }
    }

    /// Waits until this copy has closed, then opens the one in Applications with its window.
    func reopen() {
        do { try Self.reopener(pid: getpid(), app: Self.bundle.path).run() }
        catch { Log.write("version: reopening failed: \(error.localizedDescription)"); return }
        NSApp.terminate(nil)
    }
    static func reopener(pid: Int32, app: String) -> Process {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\" --args --show", "sh", String(pid), app]
        return p
    }
}

struct VersionLine: View {
    let check: VersionCheck
    @Environment(\.colorScheme) private var scheme
    // The system green is too pale to read on white.
    private var green: Color { scheme == .dark ? .green : Color(red: 0.05, green: 0.47, blue: 0.16) }
    private var red: Color { scheme == .dark ? Color(red: 1, green: 0.42, blue: 0.4) : Color(red: 0.78, green: 0.08, blue: 0.08) }
    var body: some View {
        HStack(spacing: 8) {
            switch check.state {
            case .checking: Text("Checking the version…").foregroundStyle(.secondary)
            case .latest(let v): Label("Latest version (\(v))", systemImage: "checkmark.circle.fill").foregroundStyle(green)
            case .reopen:
                Label("Not the latest version: the new one is installed, but the old one is still open", systemImage: "exclamationmark.circle.fill").foregroundStyle(red)
                Button("Reopen") { check.reopen() }
            case .outdated(let have, let new):
                Label("Not the latest version: you have \(have), \(new) is out", systemImage: "exclamationmark.circle.fill").foregroundStyle(red)
                Button("How to update") { NSWorkspace.shared.open(Version.page) }
            case .unknown(let have, let why):
                Text("Version \(have). Couldn't check for a newer one: \(why)").foregroundStyle(.secondary)
                Button("Try Again") { check.look(again: true) }
            }
        }
        .font(.callout.weight(.medium)).controlSize(.small)
        .frame(maxWidth: .infinity, minHeight: 22).padding(.horizontal, 16).padding(.top, 8)
        .accessibilityElement(children: .contain)
    }
}
