import SwiftUI

@main
struct LastByteApp: App {
    var body: some Scene {
        MenuBarExtra("LastByte", systemImage: "arrow.up.arrow.down.circle") {
            MenuContent()
        }
        .menuBarExtraStyle(.menu)
    }
}
