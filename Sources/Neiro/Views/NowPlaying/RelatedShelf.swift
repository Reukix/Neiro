import SwiftUI
import YTMKit

/// One of Related's shelves as cards two across, as in the design: songs play, the rest open their page.
struct RelatedShelf: View {
    let shelf: Shelf
    @Environment(Player.self) private var player

    var body: some View {
        let tracks = shelf.items.compactMap(\.track)
        VStack(alignment: .leading, spacing: 10) {
            if let title = shelf.title {
                Text(title).font(.headline)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2),
                      alignment: .leading, spacing: 14) {
                ForEach(shelf.items.prefix(6)) { item in   // three rows: an artist's shelf can hold 45
                    VStack {   // one view per item, whichever kind: keeps the lazy grid's fast path
                        if let track = item.track {
                            Button { play(track) } label: { CardView(item: item) }
                                .buttonStyle(.plain)
                                .modifier(TrackActions(tracks: tracks, start: track))
                        } else {
                            PageLink(item: item) { CardView(item: item) }
                        }
                    }
                }
            }
        }
    }

    private func play(_ track: Track) {
        TrackActions.play(shelf.items.compactMap(\.track), from: track, on: player, source: shelf.title)
    }
}
