import SwiftUI
import YTMKit

struct LikedSongsView: View {
    private enum SortOption: String, CaseIterable {
        case `default`
        case title
        case artist
        case duration

        var label: String {
            switch self {
            case .default: String(localized: "Default")
            case .title: String(localized: "Title")
            case .artist: String(localized: "Artist")
            case .duration: String(localized: "Duration")
            }
        }
    }

    let ytm: YTMClient
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player

    @State private var tracks: [Track] = []
    @State private var filterText = ""
    @State private var sortOption: SortOption = .default
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var filteredTracks: [Track] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: [Track]
        if query.isEmpty {
            base = tracks
        } else {
            base = tracks.filter { track in
                track.title.localizedCaseInsensitiveContains(query)
                    || track.artists.contains { $0.name.localizedCaseInsensitiveContains(query) }
                    || (track.album?.name.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
        switch sortOption {
        case .default:
            return base
        case .title:
            return base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist:
            return base.sorted {
                let a = $0.artists.map(\.name).joined(separator: ", ")
                let b = $1.artists.map(\.name).joined(separator: ", ")
                let cmp = a.localizedCaseInsensitiveCompare(b)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .duration:
            return base.sorted { ($0.duration ?? 0) < ($1.duration ?? 0) }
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
                        let rows = Self.numberedRows(filteredTracks)
                        ForEach(rows) { row in
                            TrackRowView(
                                track: row.track,
                                onPlay: { player.play(filteredTracks, startingAt: row.index) },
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
        .toolbar {
            if !tracks.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(SortOption.allCases, id: \.self) { option in
                            Button {
                                sortOption = option
                            } label: {
                                if sortOption == option {
                                    Label(option.label, systemImage: "checkmark")
                                } else {
                                    Text(option.label)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort")
                }
            }
        }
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

    private struct TrackRowEntry: Identifiable {
        let id: String
        let index: Int
        let track: Track
    }

    private static func numberedRows(_ tracks: [Track]) -> [TrackRowEntry] {
        var seen = Set<String>()
        return tracks.enumerated().map { idx, track in
            let base = track.setVideoID ?? track.videoID
            let id = seen.insert(base).inserted ? base : "\(base)#\(idx)"
            return TrackRowEntry(id: id, index: idx, track: track)
        }
    }
}
