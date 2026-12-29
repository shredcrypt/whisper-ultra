import Foundation

/// Where Whisper Ultra keeps its things. On the iPhone the app and its keyboard share one folder.
public enum Places {
    public static let group = "group.io.github.shredcrypt.whisper-ultra"
    /// The person's own folder on the Mac, the shared one on the iPhone.
    public static let home: URL = {
        #if os(macOS)
        FileManager.default.homeDirectoryForCurrentUser
        #else
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) ?? URL(fileURLWithPath: NSHomeDirectory())
        #endif
    }()
}
