import SwiftUI
import YTMKit

struct LikedSongsView: View {
    let ytm: YTMClient
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player

    @State private var tracks: [Track] = []
    @State private var filterText = ""
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var filteredTracks: [Track] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return tracks }
        return tracks.filter { track in
            track.title.localizedCaseInsensitiveContains(query)
                || track.artists.contains { $0.name.localizedCaseInsensitiveContains(query) }
                || (track.album?.name.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        Group {
            if isLoading && tracks.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, tracks.isEmpty {
                ContentUnavailableView {
                    Label("Couldn't Load Liked Songs", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    if !filteredTracks.isEmpty {
                        Section {
                            HStack(spacing: 12) {
                                Button {
                                    player.play(filteredTracks, startingAt: 0)
                                } label: {
                                    Label("Play", systemImage: "play.fill")
                                        .fontWeight(.semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.borderedProminent)

                                Button {
                                    player.playShuffled(filteredTracks)
                                } label: {
                                    Label("Shuffle", systemImage: "shuffle")
                                        .fontWeight(.semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.bordered)
                            }
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        }
                    }

                    Section {
                        ForEach(Array(filteredTracks.enumerated()), id: \.element.videoID) { idx, track in
                            TrackRowView(
                                track: track,
                                onPlay: { player.play(filteredTracks, startingAt: idx) },
                                onNavigate: onNavigate
                            )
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
        .navigationTitle("Liked Songs")
        .searchable(text: $filterText, prompt: "Filter songs")
        .task {
            await load()
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            tracks = try await ytm.likedSongs()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
