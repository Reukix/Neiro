import SwiftUI

/// The mini player's strip, for a corner of the screen: the cover, the song, Play and Next, with a
/// hairline of progress along the bottom. Under the pointer it adds Save to Playlist, Like, Previous and ⋯.
struct MiniPlayerStrip: View {
    @Environment(Player.self) private var player
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var hovering = false
    /// Save to Playlist is open: the + it hangs from stays.
    @State private var saving = false

    var body: some View {
        let showsMore = hovering || saving || voiceOver || switchControl
        HStack(spacing: 8) {
            ArtworkView(url: player.current?.artworkURL)
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 1) {
                Text(player.current?.title ?? "Nothing playing")
                    .font(.system(size: 13, weight: .semibold))
                if let artist = player.current?.artist {
                    Text(artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 2)
            if showsMore {
                SaveToPlaylistButton(song: player.current, isOpen: $saving)
                    .buttonStyle(GlyphButtonStyle(size: 28))
                LikeButton(videoID: player.current?.videoID)
                    .buttonStyle(GlyphButtonStyle(size: 28))
                Button("Previous", systemImage: "backward.fill", action: player.previous)
                    .disabled(player.current == nil)
            }
            Button(player.isPlaying ? "Pause" : "Play",
                   systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                   action: player.togglePlay)
                .font(.system(size: 20))
                .contentTransition(.symbolEffect(.replace))
                .buttonStyle(GlyphButtonStyle(size: 34))
                .disabled(player.current == nil)
            Button("Next", systemImage: "forward.fill", action: player.next)
                .disabled(player.current == nil)
            if showsMore {
                MiniPlayerOptionsButton(size: 28, onGlass: false)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(GlyphButtonStyle(size: 32))
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            ProgressLine(thickness: 2)
                .clipShape(.capsule)
                .padding(.horizontal, 14)
        }
        .contentShape(.rect)
        .onHover { hovering = $0 }
    }
}
