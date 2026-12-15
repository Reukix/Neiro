import SwiftUI

/// SongScrubber's line, as in the system's video player: a thin track, played in the secondary style and
/// the rest quaternary, and a slim playhead standing across it at the play head.
struct ScrubberLine: View {
    let fraction: Double

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                Rectangle().fill(.secondary).scaleEffect(x: fraction, anchor: .leading)
            }
            .frame(height: 3)
            .clipShape(.capsule)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(.primary)
                    .frame(width: 3, height: 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .visualEffect { content, proxy in
                        content.offset(x: (proxy.size.width - 3) * fraction)
                    }
            }
            .frame(maxHeight: .infinity)
    }
}
