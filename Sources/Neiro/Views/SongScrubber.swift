import SwiftUI

/// The song display's second line under the pointer (the design's option A): time played, the line with
/// its playhead, time left. The playhead and the times follow a drag; the song jumps once, when you let go.
/// A click jumps there. ScrubberMouse takes the drag, so it never moves the window instead.
struct SongScrubber: View {
    /// Whether a drag is on, so the song display keeps the scrubber when the pointer strays off it.
    @Binding var isDragging: Bool
    @Environment(Player.self) private var player
    /// Where a drag would land, in seconds; nil when none is on.
    @State private var dragTo: Double?

    var body: some View {
        let duration = player.duration
        let at = dragTo ?? min(player.position, duration)
        HStack(spacing: 6) {
            // Each time is as wide as the widest it can be, so the line doesn't shift as the digits change.
            Text(timeText(duration)).hidden()
                .overlay(alignment: .leading) { Text(timeText(at)) }
                .foregroundStyle(dragTo == nil ? HierarchicalShapeStyle.secondary : .primary)
            ScrubberLine(fraction: duration > 0 ? at / duration : 0)
                .overlay { ScrubberMouse(onChange: drag, onEnd: release) }
            Text("−\(timeText(duration))").hidden()
                .overlay(alignment: .trailing) { Text("−\(timeText(max(0, duration - at)))") }
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11).monospacedDigit())
        .playbackPositionAccessibility(player)
        .onDisappear { isDragging = false }
    }

    private func drag(to fraction: Double) {
        dragTo = player.duration * fraction
        isDragging = true
    }

    private func release(at fraction: Double) {
        if player.duration > 0 { player.seek(to: player.duration * fraction) }
        dragTo = nil
        isDragging = false
    }
}
