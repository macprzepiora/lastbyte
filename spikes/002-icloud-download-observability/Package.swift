// swift-tools-version: 6.0
// Throwaway spike 002 (docs/spikes/002-icloud-download-observability.md). Not production code.
import PackageDescription

let package = Package(
    name: "LastByteSpike002",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "LastByteSpike002", path: "Sources/LastByteSpike002")
    ],
    swiftLanguageModes: [.v5]
)
