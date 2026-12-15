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
    @State private var isOpeningLink = false
    @State private var linkErrorMessage: String?
    @State private var errorMessage: String?
    @State private var suggestTask: Task<Void, Never>?

    private var detectedYouTubeLink: YouTubeLink? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return YouTubeLink(trimmed)
    }

    var body: some View {
        Group {
            if submittedQuery.isEmpty {
                suggestionsOrHistoryView
            } else {
                searchResultsView
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Songs, artists, albums, or YouTube links")
        .onSubmit(of: .search) {
            if let link = detectedYouTubeLink {
                openDirectLink(link)
            } else {
                runSearch(query, filter: filter)
            }
        }
        .alert("Couldn't Open Link", isPresented: Binding(
            get: { linkErrorMessage != nil },
            set: { if !$0 { linkErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { linkErrorMessage = nil }
        } message: {
            Text(linkErrorMessage ?? "")
        }
        .onChange(of: query) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                submittedQuery = ""
                results = nil
                suggestions = nil
                suggestTask?.cancel()
                return
            }
            if trimmed != submittedQuery {
                submittedQuery = ""
                scheduleSuggestions(for: trimmed)
            }
        }
    }

    @ViewBuilder
    private var suggestionsOrHistoryView: some View {
        if let link = detectedYouTubeLink {
            List {
                Section("YouTube Link Detected") {
                    Button {
                        openDirectLink(link)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "link.circle.fill")
                                .font(.title2)
                                .foregroundStyle(theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Open in Neiro")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(query.trimmingCharacters(in: .whitespacesAndNewlines))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if isOpeningLink {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(isOpeningLink)
                }
            }
            .listStyle(.insetGrouped)
        } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let suggestions {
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
                List {
                    if let topResult = results.topResult {
                        Section("Top Result") {
                            searchItemRow(topResult)
                        }
                    }

                    ForEach(results.sections) { section in
                        Section(section.title ?? "") {
                            let tracks = section.items.compactMap { if case .track(let t) = $0 { t } else { nil } }
                            ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                                if case .track(let track) = item {
                                    TrackRowView(
                                        track: track,
                                        onPlay: {
                                            if let idx = tracks.firstIndex(of: track) {
                                                player.play(tracks, startingAt: idx)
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
                                searchItemRow(item)
                            }
                        }
                    }

                    if continuation != nil {
                        HStack {
                            Spacer()
                            ProgressView()
                                .task { await loadMore() }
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

    private func openDirectLink(_ link: YouTubeLink) {
        guard !isOpeningLink else { return }
        isOpeningLink = true
        linkErrorMessage = nil
        let raw = query
        Task {
            defer { isOpeningLink = false }
            do {
                _ = try await NeiroLinkHandler.openText(raw, ytm: ytm, player: player, coordinator: coordinator)
                query = ""
            } catch {
                linkErrorMessage = error.localizedDescription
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
        submittedQuery = trimmed
        coordinator.recordSearch(trimmed)
        isSearching = true
        errorMessage = nil
        results = nil
        extraItems = []
        continuation = nil

        Task {
            do {
                let fetched = try await ytm.search(trimmed, filter: filter)
                results = fetched
                continuation = fetched.continuation
            } catch {
                errorMessage = error.localizedDescription
            }
            isSearching = false
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let more = try? await ytm.search(continuation: token) {
            extraItems.append(contentsOf: more.sections.flatMap(\.items))
            continuation = more.continuation
        } else {
            continuation = nil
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
