// swift-tools-version: 6.0
// Throwaway spike (docs/spikes/001-icloud-upload-observability.md). Not production code.
import PackageDescription

let package = Package(
    name: "LastByteSpike",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "LastByteSpike", path: "Sources/LastByteSpike")
    ],
    swiftLanguageModes: [.v5]
)
