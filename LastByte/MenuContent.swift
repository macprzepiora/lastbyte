import SwiftUI

struct MenuContent: View {
    var body: some View {
        Text(AppVersion.label)
            .disabled(true)
        Divider()
        Button("Quit LastByte") {
            NSApplication.shared.terminate(nil)
        }
    }
}
