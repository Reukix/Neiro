import SwiftUI

/// The time played and the time left, under the mini player's scrubber; LIVE for a live stream. Its own
/// view, so only it redraws on Player's 0.1 s ticks.
struct MiniPlayerTimes: View {
    @Environment(Player.self) private var player

    var body: some View {
        HStack {
            if player.isLive {
                LiveTag()
            } else {
                Text(timeText(player.position))
            }
            Spacer()
            if !player.isLive {
                Text("−\(timeText(max(0, player.duration - player.position)))")
            }
        }
        .font(.system(size: 11).monospacedDigit())
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)   // the scrubber says the same
    }
}
