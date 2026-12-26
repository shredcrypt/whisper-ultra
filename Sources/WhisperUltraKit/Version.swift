import Foundation

/// Is the copy that is open the newest one? Looks at the copy in Applications and at the version number on GitHub.
public enum Version {
    public enum State: Equatable, Sendable {
        case checking
        case latest(String)
        case reopen                                     // a newer copy is installed, the old one is still open
        case outdated(have: String, new: String)
        case unknown(have: String, why: String)
    }
    /// What Info.plist says: `number` is the version people see, `build` is different for every install.
    public struct Info: Equatable, Sendable {
        public var number: String, build: String
        public init(number: String, build: String) { self.number = number; self.build = build }
        public init?(plist: Data) {
            guard let d = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
                  let n = d["CFBundleShortVersionString"] as? String, n.first?.isNumber == true else { return nil }
            self.init(number: n, build: d["CFBundleVersion"] as? String ?? "")
        }
    }
    public static let page = URL(string: "https://github.com/shredcrypt/whisper-ultra#install")!
    static let online = URL(string: "https://raw.githubusercontent.com/shredcrypt/whisper-ultra/main/Info.plist")!

    public static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    /// `installed` is nil when the app was moved or deleted while open; that alone is no reason for an alarm.
    public static func state(running: Info, installed: Info?, online: Result<Info, Problem>) -> State {
        if let installed, installed != running { return .reopen }
        switch online {
        case .success(let o): return isNewer(o.number, than: running.number) ? .outdated(have: running.number, new: o.number) : .latest(running.number)
        case .failure(let p): return .unknown(have: running.number, why: p.why)
        }
    }
    public struct Problem: Error, Equatable { public let why: String; public init(_ why: String) { self.why = why } }

    /// Only fetches a small public file. Nothing about the person or this Mac is sent along.
    public static func fetch() async -> Result<Info, Problem> {
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 10; c.timeoutIntervalForResource = 15
        let s = URLSession(configuration: c); defer { s.finishTasksAndInvalidate() }
        do {
            let (data, answer) = try await s.data(from: online)
            let code = (answer as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200, let i = Info(plist: data) else { Log.write("version: GitHub answered \(code)"); return .failure(Problem("GitHub gave no answer")) }
            return .success(i)
        } catch {
            Log.write("version: \(error.localizedDescription)")
            let offline = [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains((error as? URLError)?.code)
            return .failure(Problem(offline ? "no internet" : "GitHub can't be reached"))
        }
    }
}
