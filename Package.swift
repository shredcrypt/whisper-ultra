// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WhisperUltra",
    platforms: [.macOS("26.0"), .iOS("26.0")],
    products: [.library(name: "WhisperUltraKit", targets: ["WhisperUltraKit"])],
    dependencies: [
        .package(path: "Vendor/FluidAudio"),
    ],
    targets: [
        .target(name: "WhisperUltraMath", cSettings: [.unsafeFlags(["-O3", "-mcpu=apple-m1"], .when(platforms: [.macOS])), .unsafeFlags(["-O3"], .when(platforms: [.iOS]))]),
        .target(
            name: "WhisperUltraKit",
            dependencies: ["WhisperUltraMath", .product(name: "FluidAudio", package: "FluidAudio")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(name: "WhisperUltraCheck", dependencies: ["WhisperUltraKit", .product(name: "FluidAudio", package: "FluidAudio")], swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-Onone"])]),  // thousands of sentences as plain lists: minutes to optimize, nothing gained
        .executableTarget(name: "WhisperUltra", dependencies: ["WhisperUltraKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
