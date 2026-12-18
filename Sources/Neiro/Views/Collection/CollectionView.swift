import SwiftUI
import YTMKit

/// An album's or a playlist's page: its head, then its songs; a long playlist's rest loads in
/// behind the first hundred.
struct CollectionView: View {
    let browseID: String
    @State private var page: CollectionPage?
    @State private var songs = PlaylistSongs()
    @State private var error: String?
    @State private var selection = RowSelection<SongRow.ID>()
    @FocusState private var searchingSongs: Bool
    /// Set while songs are dragged over the empty playlist.
    @State private var dropTarget: String?
    @Environment(Account.self) private var account
    @Environment(Player.self) private var player
    @Environment(\.page) private var pageShown

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let page {
                        CollectionHeader(kicker: kicker(page), title: page.title,
                                         by: page.isAlbum || isPodcast ? page.artists : [],
                                         art: page.thumbnails.url(atLeast: 400),
                                         summary: songs.canShape ? songs.tracks.summary : dotted(page.summary ?? ""),
                                         tracks: songs.tracks, source: page.title,
                                         download: downloadItem(page), own: songs.card != nil ? songs : nil,
                                         addSongs: songs.card == nil ? nil : { addSongs(scroller) })
                            .padding(.bottom, 16)
                        if songs.tracks.isEmpty && songs.card != nil {
                            noSongs
                        } else {
                            SongTable(tracks: songs.tracks, source: page.title, numbered: page.isAlbum,
                                      selection: $selection, shaping: songs.canShape ? songs : nil)
                        }
                        if let card = songs.card {
                            PlaylistAddSongs(songs: songs, playlist: card, suggestions: page.suggestions,
                                             focus: $searchingSongs)
                                .padding(.top, songs.tracks.isEmpty ? 28 : 4)   // the table keeps room for drops
                                .id(Self.addSongsID)
                        }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 24)
            }
        }

        .contentShape(.rect)
        .onTapGesture { selection.clear() }   // the page around the table, as in Finder
        .pageStatus {
            if let error {
                ContentUnavailableView("Couldn't load this page", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if page == nil {
                ProgressView()
            }
        }
        .navigationTitle(page?.title ?? "")
        .environment(\.playOrigin, page.map(card))
        // Again after a song is saved to it or taken out from Save to Playlist, it's sorted, or a change here was
        // refused; the old page stays up meanwhile.
        .task(id: "\(browseID) \(account.saver.revision(of: browseID)) \(songs.reloads)") { await load() }
    }

    private static let addSongsID = "add songs"

    /// The account's own playlist with nothing in it yet.
    private var noSongs: some View {
        ContentUnavailableView {
            Label("No songs yet", systemImage: "music.note.list")
        } description: {
            Text("""
                Search below, add a suggestion, or drag songs here from anywhere in Neiro. \
                ⇧⌘S saves the song that’s playing.
                """)
        }
        .padding(.vertical, -12)
        .background(.tint.opacity(dropTarget == nil ? 0 : 0.12), in: .rect(cornerRadius: 12))
        .onDrop(of: [SongDrag.type], delegate: PlaylistSongDrop(playlist: songs.card, target: $dropTarget) {
            songs.add($0, before: nil)
        })
    }

    /// Add Songs: down to the search, ready to type in.
    private func addSongs(_ scroller: ScrollViewProxy) {
        withAnimation { scroller.scrollTo(Self.addSongsID, anchor: .top) }
        searchingSongs = true
    }

    /// Its card in Recently played: "Album • Marsh", "Playlist • its owner".
    private func card(_ page: CollectionPage) -> ShelfItem {
        let kind = page.subtitle.split(separator: " • ").first.map(String.init) ?? ""
        let subtitle = ([kind] + page.artists.map(\.name)).filter { !$0.isEmpty }.joined(separator: " • ")
        guard page.isAlbum else {
            return .playlist(PlaylistCard(browseID: browseID, title: page.title, subtitle: subtitle,
                                          thumbnails: page.thumbnails))
        }
        return .album(AlbumCard(browseID: browseID, title: page.title, subtitle: subtitle, artists: page.artists,
                                thumbnails: page.thumbnails, isExplicit: false))
    }

    private func load() async {
        do {
            let first = try await ytm.collection(browseID)
            page = first
            error = nil   // a load that failed before, now fine
            var tracks = first.tracks, token = first.continuation
            songs.show(tracks, of: first, browseID: browseID, account: account, complete: token == nil)
            // ponytail: up to 50 more pages (~5,000 songs), one after another; load on scroll if
            // bigger playlists show up.
            for _ in 0..<50 {
                guard let next = token else { break }
                let more = try await ytm.collection(continuation: next)
                tracks += more.tracks
                token = more.continuation
                songs.show(tracks, of: first, browseID: browseID, account: account, complete: token == nil)
            }
        } catch is CancellationError {
        } catch YTMError.gone {
            GonePage(player: player, account: account, page: pageShown).leave(browseID)
        } catch where page == nil {
            self.error = error.localizedDescription
        } catch {}   // the first songs show; the rest stay unloaded
    }

    /// Its row in Downloads; the songs are filled in as it downloads.
    private func downloadItem(_ page: CollectionPage) -> DownloadItem {
        DownloadItem(id: browseID, kind: page.isAlbum ? .album : .playlist, title: page.title,
                     subtitle: page.artists.map(\.name).joined(separator: ", "),
                     artworkURL: page.thumbnails.url(atLeast: 400), videoIDs: [])
    }

    /// YouTube Music's "Album • 2018" as the design writes it: "Album · 2018".
    /// The account's own playlist says whose it is; who sees it is beside its count, not here again.
    private func kicker(_ page: CollectionPage) -> String {
        if page.isEditable { return String(localized: "Playlist · by you") }
        return isPodcast && page.subtitle.isEmpty ? String(localized: "Podcast") : dotted(page.subtitle)
    }

    /// A podcast's page (`MPSP…`): its head names its channel, as an album's names its artist.
    private var isPodcast: Bool { browseID.hasPrefix("MPSP") }

    private func dotted(_ s: String) -> String {
        s.replacingOccurrences(of: " • ", with: " · ")
    }
}
