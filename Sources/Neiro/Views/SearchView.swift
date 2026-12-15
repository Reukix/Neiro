import SwiftUI
import YTMKit

/// Search results: filter chips, the top result, then the results.
struct SearchView: View {
    let query: String
    @Environment(Player.self) private var player
    @State private var filter: SearchFilter?
    @State private var results: SearchResults?
    @State private var error: String?

    var body: some View {
        ScrollView {
            // Not lazy: a few sections, and a lazy stack round the shelves' lazy grids never settled for some
            // results ("argy"): the page relaid itself out without end, the app spinning at full CPU.
            VStack(alignment: .leading, spacing: 24) {
                Picker("Show", selection: $filter) {
                    Text("All").tag(SearchFilter?.none)
                    ForEach(SearchFilter.allCases, id: \.self) { Text($0.localizedTitle).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                if let top = results?.topResult {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Top result").font(.title2.bold())
                        if let track = top.track {
                            Button { TrackActions.play([track], from: track, on: player) } label: {
                                CardView(item: top, size: 180)
                            }
                                .buttonStyle(.plain)
                                .modifier(TrackActions(tracks: [track], start: track))
                        } else {
                            PageLink(item: top) { CardView(item: top, size: 180) }
                        }
                    }
                }
                ForEach(results?.sections ?? []) { section in
                    VStack(alignment: .leading) {
                        if section.items.allSatisfy({ $0.track != nil }) {
                            trackList(section)
                        } else {
                            ShelfView(shelf: section)
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .pageStatus {
            if let error {
                ContentUnavailableView("Search failed", systemImage: "magnifyingglass", description: Text(error))
            } else if results == nil {
                ProgressView()
            } else if results?.sections.isEmpty == true && results?.topResult == nil {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle(query)
        .task(id: [query, filter?.rawValue]) { await load() }
    }

    private func trackList(_ section: Shelf) -> some View {
        let tracks = section.items.compactMap(\.track)
        return VStack(alignment: .leading, spacing: 4) {
            if let title = section.title { Text(title).font(.title2.bold()).padding(.bottom, 6) }
            ForEach(tracks) { track in
                Button { TrackActions.play(tracks, from: track, on: player) } label: { TrackRow(track: track) }
                    .buttonStyle(.plain)
                    .modifier(TrackActions(tracks: tracks, start: track))
                Divider()
            }
        }
    }

    private func load() async {
        error = nil
        results = nil
        do {
            results = try await ytm.search(query, filter: filter)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension SearchFilter {
    var localizedTitle: LocalizedStringKey {
        switch self {
        case .songs: "Songs"
        case .videos: "Videos"
        case .albums: "Albums"
        case .artists: "Artists"
        case .playlists: "Playlists"
        case .podcasts: "Podcasts"
        }
    }
}
