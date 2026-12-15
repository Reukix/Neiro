import SwiftUI

/// How far the song has played, as a thin line you can't click: under the mini player's cover at
/// rest and along its strip. Its own view, so only it redraws on Player's 0.1 s ticks.
struct ProgressLine: View {
    var thickness: CGFloat
    @Environment(Player.self) private var player

    var body: some View {
        let fraction = player.isLive ? 1 : player.duration > 0 ? min(1, player.position / player.duration) : 0
        Rectangle()
            .fill(.white.opacity(0.92))
            .scaleEffect(x: fraction, anchor: .leading)
            .background(.black.opacity(0.35))
            .frame(height: thickness)
            .accessibilityHidden(true)
    }
}
