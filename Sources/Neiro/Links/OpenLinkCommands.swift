import SwiftUI

/// File › Open Link… (⌘U), after New Playlist and Save to Playlist.
struct OpenLinkCommands: Commands {
    @FocusedValue(\.openLink) private var openLink

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open Link…", action: open)
                .keyboardShortcut("u")
                .disabled(openLink == nil)
        }
    }

    private func open() { openLink?.wrappedValue = OpenLinkRequest() }
}
