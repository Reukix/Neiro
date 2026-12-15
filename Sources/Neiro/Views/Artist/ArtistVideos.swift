import SwiftUI
import YTMKit

/// An artist's or a channel's Videos, as in the design (A). Under Top songs, with the newest beside them: the next
/// four as 16:9 cards in a row. With no Top songs: the newest big, the next four two by two beside it. See all opens
/// every one of them.
struct ArtistVideos: View {
    let shelf: Shelf
    let source: String
    /// The newest is beside Top songs, so only the next ones are here.
    let besideSongs: Bool
    @Environment(Player.self) private var player
    @Environment(\.playOrigin) private var origin
    @Environment(\.page) private var page

    var body: some View {
        let videos = shelf.items.compactMap(\.track)
        let next = Array(videos.dropFirst().prefix(4))
        if besideSongs {
            if !next.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    header(shelf.title ?? "Videos")
                    cards(next, in: videos, across: 4)
                }
            }
        } else {
            HStack(alignment: .top, spacing: 24) {
                LatestVideo(videos: videos, source: source, startsRadio: shelf.playsAlone,
                            heading: .system(size: 22, weight: .bold))
                    .frame(maxWidth: .infinity)
                if !next.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        header(shelf.title ?? "Videos")
                        cards(next, in: videos, across: 2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func header(_ title: String) -> some View {
        HStack {
            Text(title).font(.system(size: 22, weight: .bold))
            Spacer()
            if shelf.fullList != nil {
                Button(action: seeAll) {
                    Text("See all").font(.callout.weight(.semibold)).padding(.horizontal, 12)
                }
                .buttonStyle(GlyphButtonStyle(size: 28, onGlass: true))
                .controlSize(.small)
            }
        }
    }

    private func cards(_ next: [Track], in videos: [Track], across: Int) -> some View {
        Grid(horizontalSpacing: 14, verticalSpacing: 14) {
            ForEach(0..<(next.count + across - 1) / across, id: \.self) { row in
                let cells = Array(next.dropFirst(row * across).prefix(across))
                GridRow(alignment: .top) {
                    ForEach(cells) { video in
                        Button { play(video, in: videos) } label: {
                            CardView(item: .track(video), aspectRatio: 16 / 9)
                        }
                        .buttonStyle(.plain)
                        .modifier(TrackActions(tracks: videos, start: video))
                    }
                    ForEach(cells.count..<across, id: \.self) { _ in   // a short row keeps the cards' width
                        Color.clear.gridCellUnsizedAxes(.vertical)
                    }
                }
            }
        }
    }

    private func seeAll() {
        if let all = shelf.fullList { page?.wrappedValue = .collection(all) }
    }

    private func play(_ video: Track, in videos: [Track]) {
        if shelf.playsAlone {
            TrackActions.playRadio(from: video, on: player)
        } else {
            TrackActions.play(videos, from: video, on: player, source: source, origin: origin)
        }
    }
}
