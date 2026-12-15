import SwiftUI
import YTMKit

/// Album or playlist detail view with hero artwork, Play/Shuffle actions, pagination, and track rows.
struct CollectionDetailView: View {
    let ytm: YTMClient
    let browseID: String
    let initialTitle: String?
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme

    @State private var page: CollectionPage?
    @State private var tracks: [Track] = []
    @State private var continuation: String?
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading && page == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, page == nil {
                ContentUnavailableView {
                    Label("Couldn't Load", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else if let page {
                List {
                    Section {
                        headerView(for: page)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
                    }

                    Section {
                        ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
                            TrackRowView(
                                track: track,
                                index: page.isAlbum ? idx : nil,
                                onPlay: { player.play(tracks, startingAt: idx) },
                                onNavigate: onNavigate
                            )
                            .swipeActions(edge: .trailing) {
                                if page.isEditable {
                                    Button(role: .destructive) {
                                        Task { await removeTrack(track) }
                                    } label: {
                                        Label("Remove", systemImage: "trash")
                                    }
                                }
                            }
                        }

                        if continuation != nil {
                            HStack {
                                Spacer()
                                ProgressView().task { await loadMore() }
                                Spacer()
                            }
                            .listRowSeparator(.hidden)
                        }
                    }
                }
                .listStyle(.plain)
                .contentMargins(.bottom, player.current != nil ? 80 : 0, for: .scrollContent)
                .refreshable {
                    await load()
                }
            }
        }
        .navigationTitle(page?.title ?? initialTitle ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
    }

    private func headerView(for page: CollectionPage) -> some View {
        VStack(spacing: 14) {
            ArtworkView(url: QueueItem.highResArtworkURL(from: page.thumbnails.last?.url), cornerRadius: 14)
                .frame(width: 220, height: 220)
                .shadow(color: .black.opacity(0.25), radius: 16, y: 8)

            VStack(spacing: 5) {
                Text(page.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)

                if let primaryArtist = page.artists.first {
                    if let artistID = primaryArtist.browseID {
                        Button {
                            onNavigate(.artist(browseID: artistID, name: primaryArtist.name))
                        } label: {
                            Text(page.artists.map(\.name).joined(separator: ", "))
                                .font(.headline)
                                .foregroundStyle(theme.accent)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(page.artists.map(\.name).joined(separator: ", "))
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                }

                let meta = [page.subtitle, page.summary].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if let desc = page.description, !desc.isEmpty {
                    Text(desc)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                        .padding(.top, 2)
                }
            }

            HStack(spacing: 12) {
                Button {
                    player.play(tracks, startingAt: 0)
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.borderedProminent)
                .disabled(tracks.isEmpty)

                Button {
                    player.playShuffled(tracks)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.bordered)
                .disabled(tracks.isEmpty)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let fetched = try await ytm.collection(browseID)
            page = fetched
            tracks = fetched.tracks
            continuation = fetched.continuation
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let more = try? await ytm.collection(continuation: token) {
            tracks.append(contentsOf: more.tracks)
            continuation = more.continuation
        } else {
            continuation = nil
        }
    }

    private func removeTrack(_ track: Track) async {
        do {
            try await ytm.removeFromPlaylist(browseID, videoID: track.videoID)
            tracks.removeAll { $0.videoID == track.videoID }
        } catch {}
    }
}
