import SwiftUI
import YTMKit

/// One of Save to Playlist's sections, Recent or All Playlists: a heading over its rows, nothing when empty.
struct PlaylistSection: View {
    let title: LocalizedStringKey
    let playlists: [PlaylistCard]
    let songs: [QueueItem]

    var body: some View {
        if !playlists.isEmpty {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(EdgeInsets(top: 8, leading: 8, bottom: 3, trailing: 8))
                .accessibilityAddTraits(.isHeader)
            ForEach(playlists, id: \.browseID) { playlist in
                PlaylistToggleRow(playlist: playlist, songs: songs)
            }
        }
    }
}
