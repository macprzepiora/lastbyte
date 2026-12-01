import Foundation

/// Appends timestamped lines to ~/Library/Logs/LastByteSpike002/probe.log
/// and mirrors them to the unified log.
final class Log {
    static let shared = Log()

    let url: URL
    private let handle: FileHandle?
    private let queue = DispatchQueue(label: "app.lastbyte.spike002.log")
    private let formatter: ISO8601DateFormatter

    private init() {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/LastByteSpike002", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("probe.log")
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
