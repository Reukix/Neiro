import SwiftUI

/// The playing song's cover where the player shows it (the toolbar, the floating bar or the
/// sidebar card): Now Playing's big cover flies out of it and back. Gone while Now Playing shows,
/// so there's one cover to fly.
struct FlyingCover: View {
    let cover: Namespace.ID
    let cornerRadius: CGFloat
    @Environment(Player.self) private var player
    @Environment(\.showsNowPlaying) private var showsNowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if showsNowPlaying?.wrappedValue != true {
            Color.clear
                .overlay { ArtworkView(url: player.current?.artworkURL) }
                .clipShape(.rect(cornerRadius: cornerRadius))
                .matchedGeometryEffect(id: "cover", in: cover, properties: reduceMotion ? [] : .frame)
        }
    }
}
