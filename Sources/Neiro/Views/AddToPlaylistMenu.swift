import SwiftUI
import YTMKit

/// The song menu's Add to Playlist ("Add 4 Songs to Playlist" for several rows): the account's own playlists,
/// those used last first (Recent), then New Playlist…. Saved ones and mixes aren't listed: songs can't be
/// added to them. An add goes the way Save to Playlist's do, so it shows the banner and can be undone.
struct AddToPlaylistMenu: View {
    let tracks: [Track]
    @Environment(Account.self) private var account
    @Environment(\.newPlaylist) private var newPlaylist

    var body: some View {
        let (recent, rest) = account.saver.recents.split(account.playlists.filter(\.isEditable))
        let title: LocalizedStringKey = tracks.count == 1 ? "Add to Playlist" : "Add \(tracks.count) Songs to Playlist"
        Menu(title, systemImage: "text.badge.plus") {
            if !recent.isEmpty {
                Section("Recent") { ForEach(recent, id: \.browseID, content: item) }
            }
            if !rest.isEmpty {
                Section { ForEach(rest, id: \.browseID, content: item) }
            }
            if newPlaylist != nil {
                Section {
                    Button("New Playlist…", systemImage: "plus", action: makePlaylist)
                }
            }
        }
    }

    private func item(_ playlist: PlaylistCard) -> some View {
        Button(playlist.title) { add(to: playlist) }
    }

    private func makePlaylist() { newPlaylist?.wrappedValue = NewPlaylistRequest(songs: tracks.map(QueueItem.init)) }

    private func add(to playlist: PlaylistCard) {
        let saver = account.saver, songs = tracks.map(QueueItem.init)
        Task { await saver.add(songs, to: playlist) }
    }
}
