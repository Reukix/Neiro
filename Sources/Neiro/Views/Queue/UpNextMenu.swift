import SwiftUI

/// Up Next's ⋯: Save Queue as Playlist…, as in Controls, for every song in the queue.
struct UpNextMenu: View {
    var onGlass = false
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account
    @Environment(\.newPlaylist) private var newPlaylist

    var body: some View {
        Menu {
            Button("Save Queue as Playlist…", systemImage: "text.badge.plus", action: saveQueue)
                .disabled(newPlaylist == nil || player.queue.isEmpty || !account.isSignedIn)
            Divider()
            Button("Clear Queue", systemImage: "trash", role: .destructive) { player.clearUpcoming() }
                .disabled((player.index ?? -1) + 1 >= player.queue.count)
        } label: {
            Label("Up Next Options", systemImage: "ellipsis")
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(GlyphButtonStyle(size: 28, onGlass: onGlass))
        .help("Up Next Options")
    }

    private func saveQueue() { newPlaylist?.wrappedValue = .queue(player.queue, source: player.source) }
}
