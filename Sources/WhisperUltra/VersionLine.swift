import AppKit
import WhisperUltraKit
import SwiftUI

/// Looks when the window is opened or clicked. A copy from the releases also looks every few hours and updates itself while nobody is at the Mac.
@MainActor @Observable final class VersionCheck {
    static let running = Bundle.main.infoDictionary.flatMap { d in
        (d["CFBundleShortVersionString"] as? String).map {
            let c = (d["WhisperUltraCommit"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return Version.Info(number: $0, build: d["CFBundleVersion"] as? String ?? "", commit: c)
        }
    }
    private static let bundle = Bundle.main.bundleURL
    var state = Version.State.checking
    @ObservationIgnored private var online: Result<Version.Info, Version.Problem>?
    @ObservationIgnored private var askedAt = Date.distantPast
    @ObservationIgnored private var asking = false

    func look(again: Bool = false) {
        guard let running = Self.running, state != .updating else { return }
        let installed = (try? Data(contentsOf: Self.bundle.appendingPathComponent("Contents/Info.plist"))).flatMap { Version.Info(plist: $0) }
        if let installed, installed != running { state = .reopen; return }
        if let online { state = Version.state(running: running, installed: installed, online: online, isRelease: Self.isRelease) }
        // GitHub hands out the same answer for 5 minutes anyway; after a failure the next click tries again.
        if !again, case .success = online, Date().timeIntervalSince(askedAt) < 300 { return }
        guard !asking else { return }
        asking = true; if online == nil || again { state = .checking }
        Task {
            let o = await Version.fetch(isRelease: Self.isRelease)
            online = o; askedAt = Date(); asking = false
            state = Version.state(running: running, installed: installed, online: o, isRelease: Self.isRelease)
        }
    }

    /// A copy from the releases can be replaced by the next one. One that was built on this Mac is built again, which the page explains.
    static let isRelease = Bundle.main.infoDictionary?["WhisperUltraRelease"] as? Bool == true
    /// The same script that installed it: downloads the new version, checks who signed it and puts it in place. This copy stays open until "Reopen".
    func update() {
        guard Self.isRelease, let script = Bundle.main.url(forResource: "get", withExtension: "sh") else { NSWorkspace.shared.open(Version.page); return }
        let p = Process(), said = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = ["-f", script.path, "--update", Self.bundle.path]
        p.standardOutput = FileHandle.nullDevice; p.standardError = said
        state = .updating
        p.terminationHandler = { p in
            let why = String(decoding: said.fileHandleForReading.availableData, as: UTF8.self).split(separator: "\n").last.map(String.init) ?? ""
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let me = AppState.shared.version
                Log.write("version: update \(p.terminationStatus == 0 ? "installed" : "failed: \(why)")")
                me.state = .checking
                if p.terminationStatus == 0 { me.look() } else { me.state = .failed(why) }
            } }
        }
        do { try p.run() } catch { Log.write("version: update could not start: \(error)"); state = .failed("") }
    }
    /// Called once a minute. `away`: nobody is using the Mac, and nothing would be lost if the app closed now.
    func tick(on: Bool, away: @autoclosure () -> Bool) {
        guard Self.isRelease, on else { return }
        switch Version.next(state, asked: Date().timeIntervalSince(askedAt), away: away) {
        case .wait: break
        case .look: look()
        case .update: Log.write("version: updating by itself"); update()
        case .reopen: Log.write("version: starting the new one"); reopen(window: false)
        }
    }
    /// Waits until this copy has closed, then opens the one in Applications, with its window when a person asked for it.
    func reopen(window: Bool = true) {
        do { try Self.reopener(pid: getpid(), app: Self.bundle.path, window: window).run() }
        catch { Log.write("version: reopening failed: \(error.localizedDescription)"); return }
        NSApp.terminate(nil)
    }
    static func reopener(pid: Int32, app: String, window: Bool = true) -> Process {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; shift; exec /usr/bin/open \"$@\"", "sh", String(pid), app] + (window ? ["--args", "--show"] : [])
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
            case .checking: Text(L("Checking the version…")).foregroundStyle(.secondary)
            case .latest(let v): Label(L("Latest version ({1})", v), systemImage: "checkmark.circle.fill").foregroundStyle(green)
            case .local(let v): Label(L("Local build ({1})", v), systemImage: "hammer.circle.fill").foregroundStyle(.secondary)
            case .reopen:
                Label(L("Not the latest version: the new one is installed, but the old one is still open"), systemImage: "exclamationmark.circle.fill").foregroundStyle(red)
                Button(L("Reopen")) { check.reopen() }
            case .outdated(let have, let new):
                Label(L("Not the latest version: you have {1}, {2} is out", have, new), systemImage: "exclamationmark.circle.fill").foregroundStyle(red)
                Button(VersionCheck.isRelease ? L("Update") : L("How to update")) { check.update() }
            case .updating: ProgressView().controlSize(.mini); Text(L("Downloading the new version…")).foregroundStyle(.secondary)
            case .failed(let why):
                Label(why.hasPrefix("This account may not") ? L("This account may not change apps on this Mac. Ask whoever manages it to open Whisper Ultra and update it") : L("The update did not work. Check the internet connection and the free space on this Mac"), systemImage: "exclamationmark.circle.fill").foregroundStyle(red)
                Button(L("Try Again")) { check.update() }
            case .unknown(let have, let why):
                Text(L("Version {1}. Couldn't check for a newer one: {2}", have, L(why))).foregroundStyle(.secondary)
                Button(L("Try Again")) { check.look(again: true) }
            }
        }
        .font(.callout.weight(.medium)).controlSize(.small)
        .frame(maxWidth: .infinity, minHeight: 22).padding(.horizontal, 16).padding(.top, 8)
        .accessibilityElement(children: .contain)
    }
}
