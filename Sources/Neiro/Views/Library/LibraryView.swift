import SwiftUI
import YTMKit

/// Library › Albums or Artists, as in the design: a heading, Sort by, and a grid of cards (round,
/// centred ones for artists). The first page shows while the rest loads in behind it.
struct LibraryView: View {
    let section: LibrarySection
    let title: LocalizedStringResource
    @Environment(Account.self) private var account
    /// The first page: how it can be sorted, and how it is.
    @State private var page: LibraryPage?
    @State private var items: [ShelfItem] = []
    /// What Sort by shows: the page's own order once it has loaded, then the one picked.
    @State private var sort: LibrarySort?
    /// The order to load; nil for YouTube Music's.
    @State private var requested: LibrarySort?
    @State private var error: String?
    /// The order last picked here, by its title; empty for YouTube Music's own. The page opens in
    /// it: YouTube Music doesn't reliably keep a pick (it can keep a stray one instead).
    @AppStorage private var picked: String

    init(section: LibrarySection, title: LocalizedStringResource) {
        self.section = section
        self.title = title
        _picked = AppStorage(wrappedValue: "", "librarySort." + section.rawValue)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(.system(size: 28, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                if let sorts = page?.sorts, !sorts.isEmpty {
                    LibrarySortPicker(sorts: sorts, selection: $sort)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 18)], alignment: .leading,
                          spacing: 22) {
                    ForEach(items) { item in
                        PageLink(item: item) { CardView(item: item, alignment: item.isArtist ? .center : .leading) }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .pageStatus {
            if !account.isSignedIn {
                ContentUnavailableView("Sign in to see your library", systemImage: "person.crop.circle",
                                       description: Text("Use the account button in the toolbar."))
            } else if let error {
                ContentUnavailableView("Couldn't load this page", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if page == nil {
                ProgressView()
            } else if items.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: "music.note")
            }
        }
        .navigationTitle(title)
        .task(id: requested) { await load() }
        .onChange(of: sort, resort)
    }

    /// A sort picked in the menu loads the page in it; the page naming its own order, or the one
    /// already loading, doesn't.
    private func resort() {
        guard let sort, sort != (requested ?? page?.sort) else { return }
        picked = sort.title
        requested = sort
    }

    private func load() async {
        guard account.isSignedIn else { return }
        let first: LibraryPage
        do {
            first = try await ytm.library(section, sort: requested)
        } catch {
            guard !Task.isCancelled else { return }   // another sort took over
            page = nil
            items = []
            self.error = error.localizedDescription
            return
        }
        if requested == nil, let wanted = first.sorts.first(where: { $0.title == picked }), wanted != first.sort {
            requested = wanted   // reloads in the order picked last time
            return
        }
        page = first
        sort = first.sort
        items = first.items
        var token = first.continuation
        // ponytail: up to 50 more pages, one after another, as CollectionView; load on scroll if
        // bigger libraries show up. One failing leaves what came.
        for _ in 0..<50 {
            guard let next = token, let more = try? await ytm.library(continuation: next), !Task.isCancelled
            else { break }
            items += more.items
            token = more.continuation
        }
    }
}
