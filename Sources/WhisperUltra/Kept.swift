import SwiftUI

/// SwiftUI's own `State`, by another name: the newest SDK turns the word `@State` into a macro that only the full Xcode has.
/// With this the app also builds with just the command line tools.
typealias Kept = SwiftUI.State
