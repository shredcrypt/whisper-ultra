import Foundation

/// Is the copy that is open the newest one? Looks at the copy in Applications and at the version number on GitHub.
public enum Version {
    public enum State: Equatable, Sendable {
        case checking
        case latest(String)
        case local(String)                              // built from local source, not an official GitHub release
        case reopen                                     // a newer copy is installed, the old one is still open
        case outdated(have: String, new: String)
        case updating
        case failed(String)                             // the update; the version is still the old one
        case unknown(have: String, why: String)
    }
    /// What Info.plist says: `number` is the version people see, `build` is different for every install.
    public struct Info: Equatable, Sendable {
        public var number: String, build: String, commit: String?
        public init(number: String, build: String, commit: String? = nil) { self.number = number; self.build = build; self.commit = commit }
        public init?(plist: Data) {
            guard let d = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
                  let n = d["CFBundleShortVersionString"] as? String, n.first?.isNumber == true else { return nil }
            let c = (d["WhisperUltraCommit"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            self.init(number: n, build: d["CFBundleVersion"] as? String ?? "", commit: c)
        }
    }
    public static let page = URL(string: "https://github.com/shredcrypt/whisper-ultra#install")!
    /// A copy from the releases looks at the newest release, one that was built from the code at the code: each at what it can really get.
    public static func source(isRelease: Bool) -> URL {
        URL(string: isRelease ? "https://github.com/shredcrypt/whisper-ultra/releases/latest/download/version.plist" : "https://raw.githubusercontent.com/shredcrypt/whisper-ultra/main/Info.plist")!
    }

    public static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    /// `installed` is nil when the app was moved or deleted while open; that alone is no reason for an alarm.
    public static func state(running: Info, installed: Info?, online: Result<Info, Problem>, isRelease: Bool = true) -> State {
        if let installed, installed != running { return .reopen }
        switch online {
        case .success(let o):
            if isNewer(o.number, than: running.number) { return .outdated(have: running.number, new: o.number) }
            if o.number == running.number, !o.build.isEmpty, !running.build.isEmpty, isNewer(o.build, than: running.build) {
                return .outdated(have: "\(running.number) (\(running.build))", new: "\(o.number) (\(o.build))")
            }
            if !isRelease { return .local(running.commit.map { "\(running.number) · \($0)" } ?? running.number) }
            return .latest(running.number)
        case .failure(let p): return .unknown(have: running.number, why: p.why)
        }
    }
    public enum Step: Equatable, Sendable { case wait, look, update, reopen }
    /// What a copy that updates itself does now. `asked`: seconds since GitHub last answered, or didn't. It only changes anything while nobody is at the Mac.
    public static func next(_ state: State, asked: Double, away: () -> Bool) -> Step {
        switch state {
        case .updating: return .wait
        case .reopen: return away() ? .reopen : .wait
        case .outdated: return away() ? .update : .wait
        case .unknown, .failed: return asked > 3600 ? .look : .wait
        case .checking, .latest, .local: return asked > 6 * 3600 ? .look : .wait
        }
    }
    public struct Problem: Error, Equatable { public let why: String; public init(_ why: String) { self.why = why } }

    /// Only fetches a small public file. Nothing about the person or this Mac is sent along.
    public static func fetch(isRelease: Bool) async -> Result<Info, Problem> {
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 10; c.timeoutIntervalForResource = 15
        let s = URLSession(configuration: c); defer { s.finishTasksAndInvalidate() }
        do {
            let (data, answer) = try await s.data(from: source(isRelease: isRelease))
            let code = (answer as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200, let i = Info(plist: data) else { Log.write("version: GitHub answered \(code)"); return .failure(Problem(later("GitHub can't be reached"))) }
            return .success(i)
        } catch {
            Log.write("version: \(error.localizedDescription)")
            let offline = [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains((error as? URLError)?.code)
            return .failure(Problem(offline ? later("no internet") : later("GitHub can't be reached")))
        }
    }
}
