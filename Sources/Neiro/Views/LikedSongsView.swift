import SwiftUI
import YTMKit

/// Library › Liked Songs: the account's Liked Music playlist, as a collection page.
struct LikedSongsView: View {
    @Environment(Account.self) private var account
    @Environment(Player.self) private var player
    @State private var error: String?
    @State private var selection = RowSelection<SongRow.ID>()

    var body: some View {
        let tracks = account.liked ?? []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                CollectionHeader(kicker: "Auto playlist", title: "Liked Songs",
                                 art: tracks.first?.thumbnails.url(atLeast: 400),
                                 summary: tracks.summary, tracks: tracks, source: "Liked Songs")
                    .padding(.bottom, 16)
                SongTable(tracks: tracks, source: "Liked Songs", selection: $selection)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .contentShape(.rect)
        .onTapGesture { selection.clear() }   // the page around the table, as in Finder
        .environment(\.playOrigin, .playlist(PlaylistCard(browseID: "VLLM", title: "Liked Songs",
                                                           subtitle: "Auto playlist",
                                                           thumbnails: tracks.first?.thumbnails ?? [])))
        .pageStatus {
            if !account.isSignedIn {
                ContentUnavailableView("Sign in to see your liked songs", systemImage: "hand.thumbsup",
                                       description: Text("Use the account button in the toolbar."))
            } else if let error, account.liked == nil {
                ContentUnavailableView("Couldn't load Liked Songs", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if account.liked == nil {
                ProgressView()
            } else if tracks.isEmpty {
                ContentUnavailableView("No liked songs yet", systemImage: "hand.thumbsup")
            }
        }
        .navigationTitle("Liked Songs")
        .task(id: account.identity) {
            error = nil
            guard account.isSignedIn else { return }
            do { try await account.loadLiked() } catch { self.error = error.localizedDescription }
        }
    }
}

extension [Track] {
    /// "212 songs · 13 hr, 4 min": Liked Songs', and the account's own playlist's as it changes here.
    var summary: String {
        let seconds = compactMap(\.duration).reduce(0, +)
        let length = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        // Inflection is an attributed string's: a plain String(localized:) keeps the markdown as it is.
        return String(AttributedString(localized: "^[\(count) song](inflect: true) · \(length)").characters)
    }
}

/// An album or playlist's head: the cover, what it is, its name, who made it, a summary, Play,
/// Shuffle and More.
struct CollectionHeader: View {
    let kicker: String
    let title: String
    /// The album's artists, in the accent; clicking opens the first one's page.
    var by: [BrowseLink] = []
    let art: URL?
    let summary: String
    let tracks: [Track]
    let source: String
    /// An album's or playlist's row in Downloads, for More › Download; nil where it can't be downloaded.
    var download: DownloadItem?
    /// The account's own playlist: who sees it, a pencil for Edit Details beside "…" (whose menu has it too, with
    /// Copy Link and Share), and YouTube Music's Sort menu at the row's end.
    var own: PlaylistSongs?
    /// The account's own playlist: Add Songs goes to the search under its songs.
    var addSongs: (() -> Void)?
    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads
    @Environment(\.page) private var page
    @Environment(\.playOrigin) private var origin
    /// Edit Details is open, from the pencil or the "…" menu.
    @State private var editingDetails = false
    @State private var confirmingDelete = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 24) {
            ArtworkView(url: art)
                .frame(width: 188, height: 188)
                .clipShape(.rect(cornerRadius: 10))
                .shadow(color: .black.opacity(0.3), radius: 20, y: 16)
            VStack(alignment: .leading, spacing: 4) {
                Text(kicker).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                if let own {
                    PlaylistDetails(songs: own, summary: summary)
                } else {
                    Text(title).font(.system(size: 32, weight: .heavy))
                }
                if !by.isEmpty {
                    Button(by.map(\.name).joined(separator: ", "), action: openArtist)
                        .buttonStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.tint)
                }
                if own == nil {
                    Text(summary).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Button("Play", systemImage: "play.fill", action: playAll)
                    .buttonStyle(.borderedProminent)
                    .disabled(tracks.isEmpty)
                    Button("Shuffle", systemImage: "shuffle", action: shuffleAll)
                    .buttonStyle(.bordered)
                    .tint(.primary)   // a plain pill, as in the design; the accent is Play's
                    .disabled(tracks.isEmpty)
                    if let addSongs {
                        Button("Add Songs", systemImage: "plus", action: addSongs)
                            .buttonStyle(.bordered)
                            .tint(.primary)
                    }
                    if let own {
                        Button("Edit Details", systemImage: "pencil") { editingDetails = true }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.circle)
                            .tint(.primary)
                            .labelStyle(.iconOnly)
                            .help("Edit Details")
                            .popover(isPresented: $editingDetails, arrowEdge: .bottom) {
                                PlaylistDetailsForm(songs: own)
                            }
                    }
                    Menu {
                        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                            player.playNext(tracks.map(QueueItem.init))
                        }
                        .disabled(tracks.isEmpty)
                        Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
                            player.addToQueue(tracks.map(QueueItem.init))
                        }
                        .disabled(tracks.isEmpty)
                        if let download {
                            let downloaded = downloads.contains(item: download.id)
                            Button(downloaded ? "Remove Download" : "Download",
                                   systemImage: downloaded ? "trash" : "arrow.down.circle", action: toggleDownload)
                                .disabled(!downloaded && tracks.isEmpty)
                        }
                        if let own, let link = own.link {
                            Divider()
                            Button("Edit Details…", systemImage: "pencil") { editingDetails = true }
                            Divider()
                            PlaylistLinkItems(link: link)
                            Divider()
                            Button("Delete Playlist…", systemImage: "trash", role: .destructive) {
                                confirmingDelete = true
                            }
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .menuIndicator(.hidden)
                    .labelStyle(.iconOnly)
                    .confirmsDeletion(of: own?.playlist ?? own?.card, isPresented: $confirmingDelete) { _ in
                        page?.wrappedValue = .home
                    }
                    if let own, !own.sorts.isEmpty {
                        Spacer()
                        Picker("Sort", selection: Bindable(own).sort) {
                            ForEach(own.sorts, id: \.self) { Text($0.title).tag(Optional($0)) }
                        }
                        .pickerStyle(.menu)
                        .fixedSize()
                        .controlSize(.regular)
                        .fontWeight(.regular)
                        .foregroundStyle(.secondary)
                    }
                }
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .fontWeight(.semibold)
                .padding(.top, 10)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func playAll() {
        let played = tracks.first.flatMap { origin?.played(starting: $0) }
        player.play(tracks.map(QueueItem.init), from: source, recording: played)
    }

    private func shuffleAll() {
        guard let start = tracks.indices.randomElement() else { return }
        player.isShuffled = true
        player.play(tracks.map(QueueItem.init), startingAt: start, from: source,
                    recording: origin?.played(starting: tracks[start]))
    }

    private func openArtist() {
        if let id = by.lazy.compactMap(\.browseID).first { page?.wrappedValue = .artist(id) }
    }

    private func toggleDownload() {
        guard let download else { return }
        if downloads.contains(item: download.id) {
            downloads.remove(download)
        } else {
            downloads.download(download, tracks: tracks)
        }
    }
}
