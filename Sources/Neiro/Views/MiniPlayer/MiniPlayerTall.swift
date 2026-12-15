import SwiftUI

/// The mini player's tall form: the cover, then Up Next or the lyrics, over the cover blurred.
struct MiniPlayerTall: View {
    @Environment(Player.self) private var player

    var body: some View {
        VStack(spacing: 0) {
            MiniPlayerCover()
            MiniPlayerPanel()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            ArtworkView(url: player.current?.artworkURL)
                .blur(radius: 40)
                .saturation(1.4)
                .overlay(.black.opacity(0.5))
                .scaleEffect(1.4)
        }
        .clipped()
    }
}
