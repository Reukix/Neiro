import SwiftUI
import YTMKit

/// Album or playlist detail view with a Telegram-style Dynamic Island merging cover header,
/// Play/Shuffle actions, pagination, and track rows.
struct CollectionDetailView: View {
    private enum LocalSort: String, CaseIterable {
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
    let browseID: String
    let initialTitle: String?
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(DownloadStore.self) private var downloads
    @Environment(ThemeStore.self) private var theme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dismiss) private var dismiss

    @State private var page: CollectionPage?
    @State private var tracks: [Track] = []
    @State private var continuation: String?
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var isSorting = false
    @State private var localSort: LocalSort = .default
    @State private var errorMessage: String?
    @State private var sortError: String?
    @State private var actionError: String?
    @State private var headerState = ScrollHeaderState()
    @State private var containerSize: CGSize = CGSize(width: 393, height: 844)
    @State private var showEditPlaylist = false
    @State private var isPreparingEdit = false
    @State private var editedTitle: String?
    @State private var editedDescription: String?

    private var displayedTracks: [Track] {
        guard page?.sorts.isEmpty != false, page?.isAlbum == false else { return tracks }
        switch localSort {
        case .default:
            return tracks
        case .title:
            return tracks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist:
            return tracks.sorted {
                let a = $0.artists.map(\.name).joined(separator: ", ")
                let b = $1.artists.map(\.name).joined(separator: ", ")
                let cmp = a.localizedCaseInsensitiveCompare(b)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .duration:
            return tracks.sorted { ($0.duration ?? 0) < ($1.duration ?? 0) }
        }
    }

    private var isWide: Bool {
        DuoLayout.isWide(width: containerSize.width, horizontalSizeClass: horizontalSizeClass)
    }

    private var artworkSize: CGFloat {
        DuoLayout.isShortHeight(containerSize.height) ? 176 : 204
    }
    private let artworkTopGap: CGFloat = 6

    var body: some View {
        ZStack(alignment: .top) {
            contentView

            if let page, !isWide {
                DynamicIslandMergeOverlay(
                    artworkURL: page.thumbnails.last?.url ?? page.thumbnails.first?.url,
                    baseSize: artworkSize,
                    baseCornerRadius: 16,
                    isCircular: false,
                    state: headerState,
                    topGap: artworkTopGap
                )
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            if size.width > 0 && size.height > 0 {
                containerSize = size
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .toolbarBackground((isWide || headerState.isNavBarRevealed) ? .automatic : .hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                ScrollRevealNavTitle(
                    title: editedTitle ?? page?.title ?? initialTitle ?? "",
                    state: headerState,
                    artworkSize: artworkSize,
                    topGap: artworkTopGap,
                    isWide: isWide
                )
            }
            if let page {
                if !page.sorts.isEmpty || (!page.isAlbum && !tracks.isEmpty) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if !page.sorts.isEmpty {
                                ForEach(page.sorts, id: \.self) { option in
                                    Button {
                                        Task { await applyPlaylistSort(option) }
                                    } label: {
                                        if option.isSelected {
                                            Label(option.title, systemImage: "checkmark")
                                        } else {
                                            Text(option.title)
                                        }
                                    }
                                    .disabled(isSorting)
                                }
                            } else {
                                ForEach(LocalSort.allCases, id: \.self) { option in
                                    Button {
                                        localSort = option
                                    } label: {
                                        if localSort == option {
                                            Label(option.label, systemImage: "checkmark")
                                        } else {
                                            Text(option.label)
                                        }
                                    }
                                }
                            }
                        } label: {
                            if isSorting {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "arrow.up.arrow.down")
                            }
                        }
                        .accessibilityLabel("Sort")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if !displayedTracks.isEmpty {
                            Button {
                                downloads.downloadAll(displayedTracks)
                            } label: {
                                Label("Download All", systemImage: "arrow.down.circle")
                            }
                        }

                        if page.isEditable {
                            Button {
                                Task { await openEditPlaylist() }
                            } label: {
                                Label("Edit Playlist", systemImage: "pencil")
                            }
                            .disabled(isPreparingEdit)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More Options")
                }
            }
        }
        .alert("Sort", isPresented: Binding(get: { sortError != nil }, set: { if !$0 { sortError = nil } })) {
            Button("OK", role: .cancel) { sortError = nil }
        } message: {
            Text(sortError ?? "")
        }
        .alert("Couldn't Load", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
        .sheet(isPresented: $showEditPlaylist) {
            if let page {
                PlaylistEditSheet(
                    browseID: browseID,
                    ytm: ytm,
                    initialTitle: editedTitle ?? page.title,
                    initialDescription: editedDescription ?? page.description ?? "",
                    initialPrivacy: page.privacy,
                    initialTracks: tracks,
                    sorts: page.sorts,
                    onSaved: { newTitle, newDesc, reordered in
                        editedTitle = newTitle
                        editedDescription = newDesc
                        tracks = reordered
                        Task { await load() }
                    },
                    onDeleted: {
                        dismiss()
                    }
                )
                .tint(theme.accent)
            }
        }
        .task(id: browseID) {
            page = nil
            tracks = []
            continuation = nil
            editedTitle = nil
            editedDescription = nil
            localSort = .default
            errorMessage = nil
            await load()
        }
    }

    @ViewBuilder
    private var contentView: some View {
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
            let hPad = DuoLayout.horizontalMargin(isWide: isWide)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if isWide {
                        wideHeader(for: page)
                            .padding(.horizontal, hPad)
                            .padding(.top, 12)
                            .padding(.bottom, 22)
                    } else {
                        headerMetadata(for: page)
                            .padding(.horizontal, hPad)
                            .padding(.bottom, 18)
                    }

                    let activeTracks = displayedTracks
                    let rows = Self.numberedRows(activeTracks)
                    ForEach(rows) { row in
                        VStack(spacing: 0) {
                            TrackRowView(
                                track: row.track,
                                index: page.isAlbum ? row.index : nil,
                                onPlay: { player.play(activeTracks, startingAt: row.index) },
                                onNavigate: onNavigate,
                                onRemoveFromPlaylist: page.isEditable ? {
                                    Task { await removeTrack(row.track) }
                                } : nil
                            )
                            .padding(.horizontal, hPad)
                            .padding(.vertical, 8)

                            if row.index + 1 < activeTracks.count {
                                Divider()
                                    .padding(.leading, hPad + (page.isAlbum ? 36 : 60))
                            }
                        }
                    }

                    if let token = continuation {
                        ProgressView()
                            .padding(.vertical, 20)
                            .task(id: token) { await loadMore() }
                    }
                }
                .padding(.bottom, player.current != nil ? 96 : 28)
            }
            .onScrollGeometryChange(for: ScrollMetrics.self) { geo in
                ScrollMetrics(
                    offset: geo.contentOffset.y + geo.contentInsets.top,
                    topInset: geo.contentInsets.top
                )
            } action: { _, metrics in
                headerState.update(
                    offset: metrics.offset,
                    topInset: metrics.topInset,
                    artworkSize: artworkSize,
                    topGap: artworkTopGap,
                    isWide: isWide
                )
            }
            .refreshable {
                await load()
            }
        }
    }

    /// Side-by-side Apple Music-style album/playlist hero tailored for unfolded iPhone Duo & iPad.
    private func wideHeader(for page: CollectionPage) -> some View {
        HStack(alignment: .bottom, spacing: 24) {
            ArtworkView(
                url: page.thumbnails.last?.url ?? page.thumbnails.first?.url,
                cornerRadius: 18,
                pixelSize: 1080
            )
            .frame(width: 210, height: 210)
            .shadow(color: .black.opacity(0.26), radius: 18, y: 10)

            VStack(alignment: .leading, spacing: 10) {
                Text(editedTitle ?? page.title)
                    .font(.largeTitle.bold())
                    .lineLimit(2)

                if let primaryArtist = page.artists.first {
                    if let artistID = primaryArtist.browseID {
                        Button {
                            onNavigate(.artist(browseID: artistID, name: primaryArtist.name))
                        } label: {
                            Text(page.artists.map(\.name).joined(separator: ", "))
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(theme.accent)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(page.artists.map(\.name).joined(separator: ", "))
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }

                let meta = [page.subtitle, page.summary].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                let activeDesc = editedDescription ?? page.description
                if let desc = activeDesc, !desc.isEmpty {
                    Text(desc)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                HStack(spacing: 12) {
                    Button {
                        player.play(displayedTracks, startingAt: 0)
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .fontWeight(.semibold)
                            .frame(minWidth: 132)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(displayedTracks.isEmpty)

                    Button {
                        player.playShuffled(displayedTracks)
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .fontWeight(.semibold)
                            .frame(minWidth: 132)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.bordered)
                    .disabled(displayedTracks.isEmpty)
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func headerMetadata(for page: CollectionPage) -> some View {
        VStack(spacing: 14) {
            // Space occupied by the floating `DynamicIslandMergeOverlay` artwork at rest.
            Color.clear
                .frame(height: artworkTopGap + artworkSize)

            VStack(spacing: 5) {
                Text(editedTitle ?? page.title)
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

                let activeDesc = editedDescription ?? page.description
                if let desc = activeDesc, !desc.isEmpty {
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
                    player.play(displayedTracks, startingAt: 0)
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.borderedProminent)
                .disabled(displayedTracks.isEmpty)

                Button {
                    player.playShuffled(displayedTracks)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.bordered)
                .disabled(displayedTracks.isEmpty)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let fetched = try await ytm.collection(browseID)
            guard !Task.isCancelled else { return }
            page = fetched
            tracks = fetched.tracks
            continuation = fetched.continuation
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let more = try? await ytm.collection(continuation: token) {
            guard !Task.isCancelled else { return }
            tracks.append(contentsOf: more.tracks)
            continuation = more.continuation
        } else {
            continuation = nil
        }
    }

    private func removeTrack(_ track: Track) async {
        do {
            try await ytm.removePlaylistEntries(browseID, [track])
            if let sid = track.setVideoID {
                tracks.removeAll { $0.setVideoID == sid }
            } else {
                tracks.removeAll { $0.videoID == track.videoID }
            }
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func applyPlaylistSort(_ option: PlaylistSort) async {
        guard !option.isSelected, !isSorting else { return }
        isSorting = true
        defer { isSorting = false }
        do {
            try await ytm.sortPlaylist(option)
            await load()
        } catch {
            sortError = error.localizedDescription
        }
    }

    private func openEditPlaylist() async {
        guard !isPreparingEdit else { return }
        isPreparingEdit = true
        defer { isPreparingEdit = false }
        // Wait if scroll pagination is already in flight, then load remaining pages so
        // drag-reordering operates on the full playlist.
        var pages = 0
        while continuation != nil, pages < 50 {
            if isLoadingMore {
                try? await Task.sleep(for: .milliseconds(50))
                continue
            }
            pages += 1
            await loadMore()
        }
        showEditPlaylist = true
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

private struct ScrollMetrics: Equatable {
    let offset: CGFloat
    let topInset: CGFloat
}
