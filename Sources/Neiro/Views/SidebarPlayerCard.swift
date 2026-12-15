import SwiftUI

/// Style C, as in the design: a card docked at the bottom of the sidebar. The song and its like,
/// the progress line between its times, the transport, then Lyrics, Up Next, AirPlay and Volume.
struct SidebarPlayerCard: View {
    let cover: Namespace.ID
    @Binding var showsUpNext: Bool
    @Environment(Player.self) private var player
    @Environment(\.showsNowPlaying) private var showsNowPlaying

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button(action: openNowPlaying) {
                    FlyingCover(cover: cover, cornerRadius: 8)
                }
                .frame(width: 46, height: 46)
                .buttonStyle(.plain)
                .accessibilityLabel("Open Now Playing")
                VStack(alignment: .leading, spacing: 1) {
                    Text(player.current?.title ?? "Nothing playing")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(player.lastError ?? player.current?.artist ?? "")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                SaveToPlaylistButton(song: player.current, arrowEdge: .top,
                                     answersShortcut: showsNowPlaying?.wrappedValue != true)
                    .buttonStyle(GlyphButtonStyle(size: 28))
                LikeButton(videoID: player.current?.videoID)
                    .buttonStyle(GlyphButtonStyle(size: 28))
            }
            PlaybackTimeline(thickness: 3)
            HStack(spacing: 0) {
                TransportButtons(prominentPlay: true).frame(maxWidth: .infinity)
            }
            HStack(spacing: 0) {
                PlayerExtras(showsUpNext: $showsUpNext).frame(maxWidth: .infinity)
            }
            .foregroundStyle(.secondary)
        }
        .buttonStyle(GlyphButtonStyle())
        .toggleStyle(GlyphToggleStyle())
        .labelStyle(.iconOnly)
        .padding(10)
        .modifier(PlayerSurface(cornerRadius: 16))
        .padding(8)
    }

    private func openNowPlaying() { showsNowPlaying?.wrappedValue = true }
}
