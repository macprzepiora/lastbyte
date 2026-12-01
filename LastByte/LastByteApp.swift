import SwiftUI

@main
struct LastByteApp: App {
    @StateObject private var updater = Updater()

    var body: some Scene {
        MenuBarExtra("LastByte", systemImage: "arrow.up.arrow.down.circle") {
            MenuContent(updater: updater)
        }
        .menuBarExtraStyle(.menu)
    }
}
