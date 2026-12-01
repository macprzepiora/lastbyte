import AppKit
import SwiftUI

@main
struct SpikeApp: App {
    @StateObject private var probe = Probe()

    var body: some Scene {
        MenuBarExtra {
            Text("Variant: \(probe.variantName)")
            Text(probe.status)
            Text("Folder: \(probe.rootPath ?? "not chosen")")
            Divider()
            Button("Choose iCloud Drive folder…") { probe.chooseRoot() }
            if !probe.isSandboxed {
                Button("Use default iCloud Drive folder") { probe.useDefault() }
            }
            Button(probe.running ? "Stop probes" : "Start probes") {
                probe.running ? probe.stop() : probe.start()
            }
            Button(probe.keepAwake ? "Release keep-awake" : "Keep Mac awake (idle sleep only)") {
                probe.toggleKeepAwake()
            }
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
            Image(systemName: probe.isSandboxed ? "s.circle" : "u.circle")
        }
    }
}
