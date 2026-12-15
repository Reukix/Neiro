import SwiftUI
import YTMKit

/// A song that could go in the playlist, under Add songs: Preview plays it, + adds it, and once it's in, the ✓
/// takes it out again.
struct PlaylistSuggestionRow: View {
    let track: Track
    let isAdded: Bool
    let toggle: () -> Void
    @Environment(Player.self) private var player

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: track.thumbnails.url(atLeast: 72))
                .frame(width: 36, height: 36)
                .clipShape(.rect(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title).fontWeight(.medium)
                Text(track.artists.map(\.name).formatted()).font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(track.album?.name ?? "")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(track.duration.map { Duration.seconds(Int($0)).formatted(.time(pattern: .minuteSecond)) } ?? "")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
            Button("Preview \(track.title)", systemImage: "play.fill") {
                TrackActions.play([track], from: track, on: player)
            }
            .help("Preview")
            Button(isAdded ? "Remove \(track.title)" : "Add \(track.title)",
                   systemImage: isAdded ? "checkmark" : "plus", action: toggle)
                .help(isAdded ? "Added" : "Add to Playlist")
                .contentTransition(.symbolEffect(.replace))
        }
        .lineLimit(1)
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .padding(.horizontal, 10)
        .frame(height: 50)
        .contentShape(.rect)
        .songDrag { [track] }
    }
}
