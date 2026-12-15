import SwiftUI
import YTMKit

/// Explore, and the pages its buttons open (New releases, Charts, Moods & genres, one mood or
/// genre), as in the design: a heading, Explore's own buttons three across, songs as a numbered
/// chart two across, moods and genres as coloured chips, everything else as shelves.
struct BrowseView: View {
    let browseID: String
    var params: String?
    /// The heading, where the page has none of its own (Explore).
    var title: String?
    @State private var page: BrowsePage?
    @State private var error: String?
    @State private var columns = 6

    var body: some View {
        ScrollView {
            // Not lazy: a page of a few shelves, as Search's. A lazy stack round the shelves' lazy grids can
            // relay itself out without end (Search did, for "argy").
            VStack(alignment: .leading, spacing: 24) {
                if let heading = title ?? page?.title {
                    Text(heading).font(.system(size: 28, weight: .heavy))
                }
                ForEach(page?.shelves ?? []) { shelf in
                    VStack(alignment: .leading) {
                        switch shelf.look {
                        case .buttons: ButtonShelf(shelf: shelf)
                        case .chart: ChartShelf(shelf: shelf)
                        case .cards: ShelfView(shelf: shelf, columns: columns)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)   // the width a lazy stack took: the columns go by it
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .shelfColumns($columns)
        .pageStatus {
            if let error {
                ContentUnavailableView("Couldn't load this page", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if page == nil {
                ProgressView()
            } else if page?.shelves.isEmpty == true {
                ContentUnavailableView("Nothing here yet", systemImage: "music.note")
            }
        }
        .task(id: [browseID, params]) { await load() }
    }

    private func load() async {
        error = nil
        do {
            page = try await ytm.browse(browseID, params: params)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension Shelf {
    enum Look { case buttons, chart, cards }

    /// Buttons as chips, songs as a chart; videos, albums and the rest as cards.
    var look: Look {
        if items.allSatisfy({ $0.button != nil }) { return .buttons }
        let tracks = items.compactMap(\.track)
        return tracks.count == items.count && !tracks.allSatisfy(\.isVideo) ? .chart : .cards
    }
}
