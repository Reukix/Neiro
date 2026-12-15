import SwiftUI
import YTMKit

/// The rows a song menu is about, on the account's own playlist: what its Move and Remove items act on.
struct PlaylistRowShaping {
    let songs: PlaylistSongs
    let chosen: [Track]
    /// A right-click menu shows the table's keys beside its items; the row's "…" pop-up can't: AppKit would take
    /// them as the window's own, ⌫ included, whatever has the keyboard.
    var showsKeys = false
}

extension EnvironmentValues {
    @Entry var playlistRowShaping: PlaylistRowShaping?
}

/// Move Up ⌥⌘↑, Move Down ⌥⌘↓, Move to Top, Move to Bottom: in a song menu on the account's own playlist.
struct PlaylistMoveItems: View {
    let shaping: PlaylistRowShaping

    var body: some View {
        let (songs, chosen) = (shaping.songs, shaping.chosen)
        Button("Move Up", systemImage: "arrow.up") { songs.moveUp(chosen) }
            .keyboardShortcut(shaping.showsKeys ? KeyboardShortcut(.upArrow, modifiers: [.option, .command]) : nil)
            .disabled(!songs.canMoveUp(chosen))
        Button("Move Down", systemImage: "arrow.down") { songs.moveDown(chosen) }
            .keyboardShortcut(shaping.showsKeys ? KeyboardShortcut(.downArrow, modifiers: [.option, .command]) : nil)
            .disabled(!songs.canMoveDown(chosen))
        Button("Move to Top", systemImage: "arrow.up.to.line") { songs.moveToTop(chosen) }
            .disabled(!songs.canMoveUp(chosen))
        Button("Move to Bottom", systemImage: "arrow.down.to.line") { songs.moveToBottom(chosen) }
            .disabled(!songs.canMoveDown(chosen))
    }
}

/// Remove from Playlist ⌫, last in the menu.
struct PlaylistRemoveItem: View {
    let shaping: PlaylistRowShaping

    var body: some View {
        Button("Remove from Playlist", systemImage: "minus.circle") { shaping.songs.remove(shaping.chosen) }
            .keyboardShortcut(shaping.showsKeys ? KeyboardShortcut(.delete, modifiers: []) : nil)
    }
}
