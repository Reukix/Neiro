import SwiftUI
import YTMKit

struct SearchTabView: View {
    let ytm: YTMClient
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(ThemeStore.self) private var theme

    @State private var query = ""
    @State private var submittedQuery = ""
    @State private var filter: SearchFilter?
    @State private var suggestions: SearchSuggestions?
    @State private var results: SearchResults?
    @State private var extraItems: [ShelfItem] = []
    @State private var continuation: String?
    @State private var isSearching = false
    @State private var isLoadingMore = false
    @State private var loadMoreFailed = false
    @State private var errorMessage: String?
    @State private var suggestTask: Task<Void, Never>?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        Group {
            if submittedQuery.isEmpty {
                suggestionsOrHistoryView
            } else {
                searchResultsView
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Songs, artists, albums")
        .onSubmit(of: .search) {
            runSearch(query, filter: filter)
        }
        .onChange(of: query) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                searchTask?.cancel()
                searchTask = nil
                submittedQuery = ""
                results = nil
                extraItems = []
                continuation = nil
                isSearching = false
                loadMoreFailed = false
                suggestions = nil
                suggestTask?.cancel()
                return
            }
            if trimmed != submittedQuery {
                searchTask?.cancel()
                searchTask = nil
                isSearching = false
                submittedQuery = ""
                scheduleSuggestions(for: trimmed)
            }
        }
    }

    @ViewBuilder
    private var suggestionsOrHistoryView: some View {
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let suggestions {
            List {
                if !suggestions.queries.isEmpty {
                    Section("Suggestions") {
                        ForEach(suggestions.queries, id: \.self) { suggestion in
                            Button {
                                query = suggestion
                                runSearch(suggestion, filter: filter)
                            } label: {
                                Label(suggestion, systemImage: "magnifyingglass")
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
                if !suggestions.hits.isEmpty {
                    Section("Top Matches") {
                        ForEach(Array(suggestions.hits.enumerated()), id: \.offset) { _, hit in
                            searchItemRow(hit)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .contentMargins(.bottom, player.current != nil ? 80 : 0, for: .scrollContent)
        } else if !coordinator.recentSearches.isEmpty {
            List {
                Section {
                    ForEach(coordinator.recentSearches, id: \.self) { recent in
                        Button {
                            query = recent
                            runSearch(recent, filter: nil)
                        } label: {
                            Label(recent, systemImage: "clock.arrow.circlepath")
                                .foregroundStyle(.primary)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                coordinator.removeRecentSearch(recent)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Recent Searches")
                        Spacer()
                        Button("Clear") { coordinator.clearRecentSearches() }
                            .font(.caption)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.bottom, player.current != nil ? 80 : 0, for: .scrollContent)
        } else {
            ContentUnavailableView(
                "Search YouTube Music",
                systemImage: "magnifyingglass",
                description: Text("Find songs, artists, albums, and playlists.")
            )
        }
    }

    private var searchResultsView: some View {
        VStack(spacing: 0) {
            filterChipBar
                .padding(.vertical, 8)
            Divider()

            if isSearching && results == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, results == nil {
                ContentUnavailableView {
                    Label("Search Failed", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { runSearch(submittedQuery, filter: filter) }
                        .buttonStyle(.borderedProminent)
                }
            } else if let results {
                let combinedTracks: [Track] = results.sections.flatMap(\.items).compactMap {
                    if case .track(let t) = $0 { t } else { nil }
                } + extraItems.compactMap {
                    if case .track(let t) = $0 { t } else { nil }
                }
                List {
                    if let topResult = results.topResult {
                        Section("Top Result") {
                            searchItemRow(topResult)
                        }
                    }

                    ForEach(results.sections) { section in
                        Section(section.title ?? "") {
                            let sectionTracks = section.items.compactMap { if case .track(let t) = $0 { t } else { nil } }
                            let playbackPool = (filter == .songs || filter == .videos) ? combinedTracks : sectionTracks
                            ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                                if case .track(let track) = item {
                                    TrackRowView(
                                        track: track,
                                        onPlay: {
                                            if let idx = playbackPool.firstIndex(of: track) {
                                                player.play(playbackPool, startingAt: idx)
                                            } else {
                                                player.play(track)
                                            }
                                        },
                                        onNavigate: onNavigate
                                    )
                                } else {
                                    searchItemRow(item)
                                }
                            }
                        }
                    }

                    if !extraItems.isEmpty {
                        Section {
                            ForEach(Array(extraItems.enumerated()), id: \.offset) { _, item in
                                if case .track(let track) = item {
                                    TrackRowView(
                                        track: track,
                                        onPlay: {
                                            if let idx = combinedTracks.firstIndex(of: track) {
                                                player.play(combinedTracks, startingAt: idx)
                                            } else {
                                                player.play(track)
                                            }
                                        },
                                        onNavigate: onNavigate
                                    )
                                } else {
                                    searchItemRow(item)
                                }
                            }
                        }
                    }

                    if let token = continuation {
                        HStack {
                            Spacer()
                            if loadMoreFailed {
                                Button("Retry") {
                                    loadMoreFailed = false
                                    Task { await loadMore() }
                                }
                                .buttonStyle(.bordered)
                            } else {
                                ProgressView()
                                    .task(id: token) { await loadMore() }
                            }
                            Spacer()
                        }
                        .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
                .contentMargins(.bottom, player.current != nil ? 80 : 0, for: .scrollContent)
            }
        }
    }

    private var filterChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterPill(title: String(localized: "All"), target: nil)
                ForEach(SearchFilter.allCases, id: \.self) { option in
                    filterPill(title: filterLabel(option), target: option)
                }
            }
            .duoHorizontalCarouselPadding(base: 16)
        }
    }

    private func filterPill(title: String, target: SearchFilter?) -> some View {
        let active = filter == target
        return Button {
            filter = target
            runSearch(submittedQuery, filter: target)
        } label: {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    active ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary.opacity(0.14)),
                    in: Capsule()
                )
                .foregroundStyle(active ? theme.onAccent : .primary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func searchItemRow(_ item: ShelfItem) -> some View {
        switch item {
        case .track(let track):
            TrackRowView(track: track, onPlay: { player.play(track) }, onNavigate: onNavigate)
        case .album(let album):
            Button {
                onNavigate(.collection(browseID: album.browseID, title: album.title))
            } label: {
                HStack(spacing: 12) {
                    ArtworkView(url: album.thumbnails.last?.url, cornerRadius: 6)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.title).foregroundStyle(.primary).lineLimit(1)
                        Text(album.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        case .playlist(let playlist):
            Button {
                onNavigate(.collection(browseID: playlist.browseID, title: playlist.title))
            } label: {
                HStack(spacing: 12) {
                    ArtworkView(url: playlist.thumbnails.last?.url, cornerRadius: 6)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playlist.title).foregroundStyle(.primary).lineLimit(1)
                        Text(playlist.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        case .artist(let artist):
            Button {
                onNavigate(.artist(browseID: artist.browseID, name: artist.name))
            } label: {
                HStack(spacing: 12) {
                    ArtworkView(url: artist.thumbnails.last?.url, isCircular: true)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(artist.name).foregroundStyle(.primary).lineLimit(1)
                        Text(artist.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        case .button(let button):
            Button(button.title) {
                onNavigate(.browse(browseID: button.browseID, params: button.params, title: button.title))
            }
        }
    }

    private func scheduleSuggestions(for input: String) {
        suggestTask?.cancel()
        suggestTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            suggestions = try? await ytm.searchSuggestions(input)
        }
    }

    private func runSearch(_ rawQuery: String, filter: SearchFilter?) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchTask?.cancel()
        submittedQuery = trimmed
        coordinator.recordSearch(trimmed)
        isSearching = true
        loadMoreFailed = false
        errorMessage = nil
        results = nil
        extraItems = []
        continuation = nil

        searchTask = Task {
            do {
                let fetched = try await ytm.search(trimmed, filter: filter)
                guard !Task.isCancelled, submittedQuery == trimmed, self.filter == filter else { return }
                results = fetched
                continuation = fetched.continuation
                isSearching = false
            } catch {
                guard !Task.isCancelled, submittedQuery == trimmed, self.filter == filter else { return }
                errorMessage = error.localizedDescription
                isSearching = false
            }
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        let activeQuery = submittedQuery
        let activeFilter = filter
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let more = try await ytm.search(continuation: token)
            guard !Task.isCancelled, submittedQuery == activeQuery, filter == activeFilter else { return }
            extraItems.append(contentsOf: more.sections.flatMap(\.items))
            continuation = more.continuation
            loadMoreFailed = false
        } catch {
            guard !Task.isCancelled, submittedQuery == activeQuery, filter == activeFilter else { return }
            loadMoreFailed = true
        }
    }

    private func filterLabel(_ filter: SearchFilter) -> String {
        switch filter {
        case .songs: String(localized: "Songs")
        case .videos: String(localized: "Videos")
        case .albums: String(localized: "Albums")
        case .artists: String(localized: "Artists")
        case .playlists: String(localized: "Playlists")
        case .podcasts: String(localized: "Podcasts")
        }
    }
}
