import SwiftUI
import YTMKit

/// Songs as a numbered chart, two across, as the design's Top songs.
struct ChartShelf: View {
    let shelf: Shelf
    @Environment(Player.self) private var player

    var body: some View {
        let tracks = shelf.items.compactMap(\.track)
        VStack(alignment: .leading, spacing: 6) {
            if let title = shelf.title { Text(title).font(.system(size: 22, weight: .bold)) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())], spacing: 0) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { n, track in
                    Button { play(track, in: tracks) } label: {
                        HStack(spacing: 6) {
                            Text(n + 1, format: .number)
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 24, alignment: .trailing)
                            TrackRow(track: track)
                        }
                    }
                    .buttonStyle(.plain)
                    .modifier(TrackActions(tracks: tracks, start: track))
                }
            }
        }
    }

    private func play(_ track: Track, in tracks: [Track]) {
        TrackActions.play(tracks, from: track, on: player, source: shelf.title)
    }
}
