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
    @State private var errorMessage: String?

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
                List {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        if case .artist(let artist) = item {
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

                    if continuation != nil {
                        HStack {
                            Spacer()
                            ProgressView().task { await loadMore() }
                            Spacer()
                        }
                        .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
                .contentMargins(.bottom, player.current != nil ? 80 : 0, for: .scrollContent)
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 18) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            gridItemView(item)
                        }
                    }
                    .padding(.horizontal, DuoLayout.horizontalMargin(isWide: isWide))
                    .padding(.top, 12)
                    .padding(.bottom, player.current != nil ? 92 : 24)

                    if continuation != nil {
                        ProgressView()
                            .padding(.bottom, 24)
                            .task { await loadMore() }
                    }
                }
                .refreshable {
                    await load(sort: selectedSort)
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
                                selectedSort = sort
                                Task { await load(sort: sort) }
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
        .task {
            await load(sort: nil)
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

    private func load(sort: LibrarySort?) async {
        isLoading = true
        errorMessage = nil
        do {
            let page = try await ytm.library(section, sort: sort)
            items = page.items
            if !page.sorts.isEmpty { sorts = page.sorts }
            selectedSort = page.sort ?? sort
            continuation = page.continuation
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let more = try? await ytm.library(continuation: token) {
            items.append(contentsOf: more.items)
            continuation = more.continuation
        } else {
            continuation = nil
        }
    }
}
