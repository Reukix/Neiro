import SwiftUI
import YTMKit

/// A video in an artist's latest: its 16:9 picture with the length in the corner when YouTube gives
/// it, the title over up to two lines, and who it's by.
struct VideoRow: View {
    let track: Track
    @Environment(Player.self) private var player

    var body: some View {
        let isCurrent = player.current?.videoID == track.videoID
        HStack(spacing: 10) {
            ArtworkView(url: URL(string: "https://i.ytimg.com/vi/\(track.videoID)/mqdefault.jpg"))
                .frame(width: 112, height: 63)
                .playingBars(isCurrent, isPlaying: player.isPlaying)
                .overlay(alignment: .bottomTrailing) {
                    if let duration = track.duration {
                        Text(timeText(duration))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.black.opacity(0.65), in: .rect(cornerRadius: 5))
                            .padding(4)
                    }
                }
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .fontWeight(.semibold)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .lineLimit(2)
                Text(track.artists.map(\.name).joined(separator: ", "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .contentShape(.rect)
        .modifier(RowHighlight(isCurrent: isCurrent, cornerRadius: 10))
    }
}
