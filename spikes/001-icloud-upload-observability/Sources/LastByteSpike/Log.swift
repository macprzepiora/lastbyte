import Foundation

/// Appends timestamped lines to ~/Library/Logs/LastByteSpike/<variant>.log
/// (inside the app container when sandboxed) and mirrors them to the unified log.
final class Log {
    static let shared = Log()

    let url: URL
    private let handle: FileHandle?
    private let queue = DispatchQueue(label: "app.lastbyte.spike.log")
    private let formatter: ISO8601DateFormatter

    private init() {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/LastByteSpike", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let variant = (Bundle.main.bundleIdentifier ?? "spike").components(separatedBy: ".").last ?? "spike"
        url = dir.appendingPathComponent("\(variant).log")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: url)
        handle?.seekToEndOfFile()
        formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func write(_ category: String, _ message: String) {
        let line = "\(formatter.string(from: Date())) [\(category)] \(message)\n"
        queue.async { [handle] in
            if let data = line.data(using: .utf8) { handle?.write(data) }
        }
        NSLog("[%@] %@", category, message)
    }
}
