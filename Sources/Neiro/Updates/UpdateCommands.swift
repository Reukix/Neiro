import SwiftUI

/// Neiro › Check for Updates…, after About: looks now and answers in the update window.
struct UpdateCommands: Commands {
    let updates: UpdateChecker
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…", action: checkForUpdates)
                .disabled(updates.currentVersion == nil)
        }
    }

    private func checkForUpdates() {
        if updates.available == nil { Task { await updates.check(userAsked: true) } }
        UpdateWindow.show(openWindow)
    }
}
