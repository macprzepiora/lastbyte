// swift-tools-version: 6.0
// Throwaway spike (see the project's decision record, "Spike plan"). Not production code.
import PackageDescription

let package = Package(
    name: "LastByteSpike",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "LastByteSpike", path: "Sources/LastByteSpike")
    ],
    swiftLanguageModes: [.v5]
)
