import Foundation

/// One plain log: ~/Library/Logs/Whisper Ultra/whisper-ultra.log. Never holds what was said, only times and counts.
public enum Log {
    /// The checks (WHISPER_ULTRA_HOME) write into their own folder, so this log only tells about real use.
    public static let url = ProcessInfo.processInfo.environment["WHISPER_ULTRA_HOME"].map { URL(fileURLWithPath: $0).appendingPathComponent("whisper-ultra.log") }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Whisper Ultra/whisper-ultra.log")
    private static let queue = DispatchQueue(label: "whisper-ultra.log", qos: .utility)
    private static let stamp: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"; return f }()

    public static func write(_ text: String) {
        let now = Date()
        queue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 2_000_000 {
                let old = url.appendingPathExtension("old")
                try? fm.removeItem(at: old); try? fm.moveItem(at: url, to: old)
            }
            if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
            guard let h = try? FileHandle(forWritingTo: url) else { return }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: Data("\(stamp.string(from: now)) \(text)\n".utf8))
            try? h.close()
        }
    }
    public static func flush() { queue.sync {} }
}

@inline(__always) public func nowMs() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e6 }
