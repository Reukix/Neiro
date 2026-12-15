import SwiftUI
import YTMKit

/// A song in an artist's Top songs: cover, title, length.
struct ArtistSongRow: View {
    let track: Track
    @Environment(Player.self) private var player

    var body: some View {
        let isCurrent = player.current?.videoID == track.videoID
        HStack(spacing: 12) {
            ArtworkView(url: track.thumbnails.url(atLeast: 68))
                .frame(width: 34, height: 34)
                .playingBars(isCurrent, isPlaying: player.isPlaying)
                .clipShape(.rect(cornerRadius: 5))
            Text(track.title)
                .fontWeight(.medium)
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .lineLimit(1)
            Spacer(minLength: 8)
            if let duration = track.duration {
                Text(timeText(duration)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 46)
        .contentShape(.rect)
        .modifier(RowHighlight(isCurrent: isCurrent))
    }
}
