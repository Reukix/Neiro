import SwiftUI
import YTMKit

/// Displays a signed-in library section (Playlists, Albums, or Artists) with sort picker and pagination.
struct LibrarySectionView: View {
    let ytm: YTMClient
    let section: LibrarySection
    let title: String
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var items: [ShelfItem] = []
    @State private var sorts: [LibrarySort] = []
    @State private var selectedSort: LibrarySort?
    @State private var continuation: String?
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var loadMoreFailed = false
    @State private var errorMessage: String?
    @State private var sortError: String?
    @State private var sortTask: Task<Void, Never>?

    private var isWide: Bool { horizontalSizeClass == .regular }

    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: isWide ? 168 : 150), spacing: 16)]
    }

    var body: some View {
        Group {
            if isLoading && items.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, items.isEmpty {
                ContentUnavailableView {
                    Label("Couldn't Load \(title)", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { Task { await load(sort: selectedSort) } }
                        .buttonStyle(.borderedProminent)
                }
            } else if section == .artists {
                let rows = Self.stableRows(from: items)
                List {
                    ForEach(rows) { row in
                        if case .artist(let artist) = row.item {
                            Button {
                                onNavigate(.artist(browseID: artist.browseID, name: artist.name))
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkView(url: artist.thumbnails.last?.url, isCircular: true)
                                        .frame(width: 52, height: 52)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(artist.name).foregroundStyle(.primary)
                                        if !artist.subtitle.isEmpty {
                                            Text(artist.subtitle).font(.subheadline).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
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
                .refreshable {
                    _ = await load(sort: selectedSort)
                }
            } else {
                let rows = Self.stableRows(from: items)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        LazyVGrid(columns: gridColumns, spacing: 18) {
                            ForEach(rows) { row in
                                gridItemView(row.item)
                            }
                        }
                        .padding(.horizontal, DuoLayout.horizontalMargin(isWide: isWide))
                        .padding(.top, 12)
                        .padding(.bottom, continuation == nil ? (player.current != nil ? 92 : 24) : 16)

                        if let token = continuation {
                            Group {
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
                            }
                            .padding(.top, 8)
                            .padding(.bottom, player.current != nil ? 92 : 28)
                        }
                    }
                }
                .refreshable {
                    _ = await load(sort: selectedSort)
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            if !sorts.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(sorts, id: \.title) { sort in
                            Button {
                                let previousSort = selectedSort
                                selectedSort = sort
                                sortTask?.cancel()
                                sortTask = Task {
                                    let ok = await load(sort: sort, showAlertOnFailure: true)
                                    if !ok && !Task.isCancelled {
                                        selectedSort = previousSort
                                    }
                                }
                            } label: {
                                if sort == selectedSort {
                                    Label(sort.title, systemImage: "checkmark")
                                } else {
                                    Text(sort.title)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                }
            }
        }
        .task(id: section) {
            sortTask?.cancel()
            sortTask = nil
            items = []
            sorts = []
            selectedSort = nil
            continuation = nil
            loadMoreFailed = false
            errorMessage = nil
            _ = await load(sort: nil)
        }
        .onDisappear {
            sortTask?.cancel()
        }
        .alert("Couldn't Load \(title)", isPresented: Binding(
            get: { sortError != nil },
            set: { if !$0 { sortError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let sortError {
                Text(sortError)
            }
        }
    }

    @ViewBuilder
    private func gridItemView(_ item: ShelfItem) -> some View {
        switch item {
        case .album(let album):
            Button {
                onNavigate(.collection(browseID: album.browseID, title: album.title))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    ArtworkView(url: QueueItem.highResArtworkURL(from: album.thumbnails.last?.url), cornerRadius: 10)
                        .aspectRatio(1, contentMode: .fit)
                    Text(album.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                    Text(album.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .buttonStyle(.plain)
        case .playlist(let playlist):
            Button {
                onNavigate(.collection(browseID: playlist.browseID, title: playlist.title))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    ArtworkView(url: QueueItem.highResArtworkURL(from: playlist.thumbnails.last?.url), cornerRadius: 10)
                        .aspectRatio(1, contentMode: .fit)
                    Text(playlist.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                    Text(playlist.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .buttonStyle(.plain)
        default:
            EmptyView()
        }
    }

    @discardableResult
    private func load(sort: LibrarySort?, showAlertOnFailure: Bool = false) async -> Bool {
        isLoading = true
        errorMessage = nil
        loadMoreFailed = false
        do {
            let page = try await ytm.library(section, sort: sort)
            guard !Task.isCancelled else { return false }
            items = page.items
            if !page.sorts.isEmpty { sorts = page.sorts }
            selectedSort = page.sort ?? sort
            continuation = page.continuation
            isLoading = false
            return true
        } catch {
            guard !Task.isCancelled else { return false }
            if showAlertOnFailure && !items.isEmpty {
                sortError = error.localizedDescription
            } else {
                errorMessage = error.localizedDescription
            }
            isLoading = false
            return false
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        let activeSort = selectedSort
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let more = try await ytm.library(continuation: token)
            guard !Task.isCancelled, selectedSort == activeSort else { return }
            items.append(contentsOf: more.items)
            continuation = more.continuation
            loadMoreFailed = false
        } catch {
            guard !Task.isCancelled, selectedSort == activeSort else { return }
            loadMoreFailed = true
        }
    }

    private struct SectionRow: Identifiable {
        let id: String
        let item: ShelfItem
    }

    private static func stableRows(from items: [ShelfItem]) -> [SectionRow] {
        var seen = Set<String>()
        return items.enumerated().map { idx, item in
            let base: String = switch item {
            case .album(let a): "al_\(a.browseID)"
            case .playlist(let p): "pl_\(p.browseID)"
            case .artist(let a): "ar_\(a.browseID)"
            case .track(let t): "tr_\(t.videoID)"
            case .button(let b): "bt_\(b.browseID)_\(b.params ?? "")"
            }
            let id = seen.insert(base).inserted ? base : "\(base)#\(idx)"
            return SectionRow(id: id, item: item)
        }
    }
}
