import SwiftUI

extension FocusedValues {
    /// The window's ⇧⌘S: its `saveToPlaylistRequest`.
    @Entry var saveToPlaylist: Binding<Bool>?
    /// A song table with the keyboard and rows chosen: ⇧⌘S saves those, from the first of them.
    @Entry var saveSelectedSongs: Binding<Bool>?
}

/// File's New Playlist… (⌘N), in New Window's place (the main window is one, brought back by ⌘0), and Save to
/// Playlist… (⇧⌘S): the rows chosen in a song table with the keyboard, otherwise the playing song, from the + of
/// the player on screen.
struct SaveToPlaylistCommands: Commands {
    let player: Player
    let account: Account
    @FocusedValue(\.saveToPlaylist) private var request
    @FocusedValue(\.saveSelectedSongs) private var saveSelected
    @FocusedValue(\.newPlaylist) private var newPlaylist

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Playlist…", action: makePlaylist)
                .keyboardShortcut("n")
                .disabled(newPlaylist == nil || !account.isSignedIn)
            Button("Save to Playlist…", action: save)
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!account.isSignedIn || saveSelected == nil && (request == nil || player.current == nil))
        }
    }

    private func makePlaylist() { newPlaylist?.wrappedValue = NewPlaylistRequest() }

    private func save() {
        if let saveSelected { saveSelected.wrappedValue = true } else { request?.wrappedValue = true }
    }
}
