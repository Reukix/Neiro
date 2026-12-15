import SwiftUI
import YTMKit

/// An artist's Top songs, with See all opening every song of theirs as a playlist.
struct ArtistTopSongs: View {
    let tracks: [Track]
    /// Every song of theirs (`VL…`).
    let allSongs: String?
    let source: String
    @Environment(Player.self) private var player
    @Environment(\.playOrigin) private var origin
    @Environment(\.page) private var page

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Top songs").font(.system(size: 17, weight: .bold))
                Spacer()
                if allSongs != nil {
                    Button(action: seeAll) {
                        Text("See all").font(.callout.weight(.semibold)).padding(.horizontal, 12)
                    }
                    .buttonStyle(GlyphButtonStyle(size: 28, onGlass: true))
                }
            }
            ForEach(tracks) { track in
                Button { play(track) } label: { ArtistSongRow(track: track) }
                    .buttonStyle(.plain)
                    .modifier(TrackActions(tracks: tracks, start: track))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func seeAll() {
        if let allSongs { page?.wrappedValue = .collection(allSongs) }
    }

    private func play(_ track: Track) {
        TrackActions.play(tracks, from: track, on: player, source: source, origin: origin)
    }
}
