import AppKit
import SwiftUI

@main
struct SpikeApp: App {
    @StateObject private var probe = Probe()

    var body: some Scene {
        MenuBarExtra {
            Text("Spike 002: downloads (unsandboxed)")
            Text(probe.status)
            Text("Opt-out (process): \(probe.optOut)")
            Divider()
            Button(probe.running ? "Stop probes" : "Start probes") {
                probe.running ? probe.stop() : probe.start()
            }
            Divider()
            Button("Evict test files") { probe.evictTestFiles() }
            Button("Scan test folder (opt-out)") { probe.scan() }
            Button("Evict run-a folder") { probe.evictFolder() }
            Divider()
            Button("Reveal log in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([Log.shared.url])
            }
            Button("Copy log path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Log.shared.url.path, forType: .string)
            }
            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: "d.circle")
        }
    }
}
