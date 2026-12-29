// swift-tools-version: 6.0
import PackageDescription

// FluidAudio at commit 7e73ea3 (Apache-2.0), speech recognition only, plus Sources/FluidAudio/Bridge/FastTdt.swift.
let package = Package(
    name: "FluidAudio",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "FluidAudio", targets: ["FluidAudio"])],
    targets: [
        .target(name: "FluidAudio", dependencies: ["FastClusterWrapper", "MachTaskSelfWrapper"],
                path: "Sources/FluidAudio", exclude: ["ASR/Parakeet/Unified/benchmark.md"]),
        .target(name: "FastClusterWrapper", path: "Sources/FastClusterWrapper", publicHeadersPath: "include"),
        .target(name: "MachTaskSelfWrapper", path: "Sources/MachTaskSelfWrapper", publicHeadersPath: "include"),
    ],
    cxxLanguageStandard: .cxx17
)
