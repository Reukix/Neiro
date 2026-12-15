import SwiftUI
import YTMKit

/// Save to Playlist, as in the design: the song (or "4 Songs" over their covers), a field to find a playlist,
/// the account's own playlists (Recent first, then All Playlists) with a checkmark on those that have the song
/// (every one of the songs), and New Playlist…. The rows show at once; the checkmarks come when YouTube says
/// which playlists hold it.
struct SaveToPlaylistPopover: View {
    let songs: [QueueItem]
    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// Recent as it was when the popover opened, so a row doesn't move from under the pointer.
    @State private var recentIDs: [String]?

    var body: some View {
        let saver = account.saver
        let recents = RecentPlaylists(recentIDs ?? saver.recents.ids)
        let (recent, rest) = recents.split(account.playlists.filter(\.isEditable))
        VStack(alignment: .leading, spacing: 0) {
            header
            PlaylistFindField(text: $query)
                .padding(.horizontal, 2)
                .padding(.bottom, 2)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PlaylistSection(title: "Recent", playlists: recent.filter(matches), songs: songs)
                    PlaylistSection(title: "All Playlists", playlists: rest.filter(matches), songs: songs)
                    if !(recent + rest).contains(where: matches) {
                        Text(query.isEmpty ? "No playlists of your own yet" : "No playlists match")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 360)
            Divider().padding(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
            NewPlaylistFooter(songs: songs) { dismiss() }
        }
        .padding(8)
        .frame(width: 340)
        .onAppear { recentIDs = saver.recents.ids }
        .task { await saver.loadHoldings(of: songs) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            cover
                .frame(width: 40, height: 40)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 1) {
                if let song = songs.first, songs.count == 1 {
                    Text(song.title).fontWeight(.semibold)
                    Text(song.artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    Text("^[\(songs.count) Song](inflect: true)").fontWeight(.semibold)
                }
            }
            .lineLimit(1)
        }
        .padding(EdgeInsets(top: 4, leading: 6, bottom: 10, trailing: 6))
        .accessibilityElement(children: .combine)
    }

    /// The song's cover; for several, four of their covers in a square, or the first where there aren't four.
    @ViewBuilder private var cover: some View {
        let covers = songs.compactMap(\.artworkURL).uniqued(by: \.self)
        if covers.count >= 4 {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { tile(covers[0]); tile(covers[1]) }
                GridRow { tile(covers[2]); tile(covers[3]) }
            }
        } else {
            ArtworkView(url: songs.first?.artworkURL)
        }
    }

    private func tile(_ url: URL) -> some View {
        ArtworkView(url: url).frame(width: 20, height: 20).clipped()
    }

    private func matches(_ playlist: PlaylistCard) -> Bool {
        let typed = query.trimmingCharacters(in: .whitespaces)
        return typed.isEmpty || playlist.title.localizedStandardContains(typed)
    }
}
