import SwiftUI
import YTMKit

/// A song in History: cover (with bars while it plays), title, artist and album, length. Clicking
/// plays it with the rest of its group; right-click gives the song menu and Remove from History.
struct HistoryRow: View {
    let item: HistoryItem
    /// Its group's songs: the queue it plays in.
    let group: [HistoryItem]
    let remove: (HistoryItem) -> Void
    @Environment(Player.self) private var player

    var body: some View {
        let track = item.track
        let isCurrent = player.current?.videoID == track.videoID
        Button(action: play) {
            HStack(spacing: 12) {
                ArtworkView(url: track.thumbnails.url(atLeast: 68))
                    .frame(width: 34, height: 34)
                    .playingBars(isCurrent, isPlaying: player.isPlaying)
                    .clipShape(.rect(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .fontWeight(.medium)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    Text(([track.artists.map(\.name).joined(separator: ", ")] + [track.album?.name].compactMap { $0 })
                            .joined(separator: " · "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if track.isExplicit {
                    Image(systemName: "e.square.fill").foregroundStyle(.secondary).accessibilityLabel("Explicit")
                }
                if let duration = track.duration {
                    Text(timeText(duration)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 46)
            .contentShape(.rect)
            .modifier(RowHighlight(isCurrent: isCurrent))
        }
        .buttonStyle(.plain)
        .songDrag { [track] }
        .contextMenu {
            SongMenu(track: track)
            if item.feedbackToken != nil {
                Divider()
                Button("Remove from History", systemImage: "clock.badge.xmark", action: removeFromHistory)
            }
        }
    }

    /// Clicking the song that's playing pauses or resumes it.
    private func play() {
        TrackActions.play(group.map(\.track), from: item.track, on: player, source: "History")
    }

    private func removeFromHistory() { remove(item) }
}
