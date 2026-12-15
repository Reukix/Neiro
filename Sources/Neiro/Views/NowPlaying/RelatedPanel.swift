import SwiftUI
import YTMKit

/// Now Playing's Related tab: songs, playlists and artists like this one.
struct RelatedPanel: View {
    let extras: SongExtras
    @Environment(Player.self) private var player

    var body: some View {
        let videoID = player.current?.videoID
        let related = extras.related(for: videoID)
        let shelves: [Shelf] = if case .success(let page?)? = related { page.shelves } else { [] }
        ScrollView {
            if !shelves.isEmpty {
                VStack(alignment: .leading, spacing: 24) {   // not lazy round the shelves' lazy grids, as Search
                    ForEach(shelves) { RelatedShelf(shelf: $0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)   // the width a lazy stack took
                .padding(14)
            }
        }
        .contentMargins(.top, 46, for: .scrollIndicators)
        .contentMargins(.bottom, 44, for: .scrollIndicators)
        .frame(maxWidth: .infinity, maxHeight: .infinity)   // the whole panel, so its messages are too
        .overlay {
            switch related {
            case .success? where !shelves.isEmpty:
                EmptyView()
            case .failure(let error)?:
                ContentUnavailableView("Couldn't load Related", systemImage: "wifi.exclamationmark",
                                       description: Text(error.localizedDescription))
            case nil where videoID != nil:
                ProgressView()
            default:
                ContentUnavailableView("Nothing related", systemImage: "square.grid.2x2",
                                       description: Text("Songs and artists like this one show here."))
            }
        }
        .task(id: videoID) { await extras.loadRelated(for: player.current) }   // its own shelves left out
    }
}
