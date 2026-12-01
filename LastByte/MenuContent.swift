import SwiftUI

struct MenuContent: View {
    let updater: Updater

    var body: some View {
        Text(AppVersion.label)
            .disabled(true)
        CheckForUpdatesButton(updater: updater)
        Divider()
        Button("Quit LastByte") {
            NSApplication.shared.terminate(nil)
        }
    }
}
