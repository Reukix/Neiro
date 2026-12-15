import SwiftUI

/// One song in the queue: cover, title, artist; bars on the playing one, a drag handle on the rest;
/// Autoplay's picks dimmed and marked.
struct QueueRow: View {
    let item: QueueItem
    var isCurrent = false
    var showsHandle = false
    @Environment(Player.self) private var player

    var body: some View {
        HStack(spacing: 10) {
            ArtworkView(url: item.artworkURL)
                .frame(width: isCurrent ? 36 : 34, height: isCurrent ? 36 : 34)
                .clipShape(.rect(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).fontWeight(isCurrent ? .semibold : .medium)
                Text(item.isAutoplay ? "\(item.artist) · Autoplay" : item.artist)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if isCurrent {
                EqualizerBars(isPlaying: player.isPlaying)
            } else if showsHandle {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(6)
        .opacity(item.isAutoplay && !isCurrent ? 0.6 : 1)   // Autoplay's picks, softer than the listener's
        .contentShape(.rect)
        .modifier(RowHighlight(isCurrent: isCurrent))
    }
}
