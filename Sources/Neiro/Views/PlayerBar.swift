import SwiftUI

/// Style B, as in the design: a floating bar along the bottom of the content. The song (with its
/// like) on the left, the transport over the progress line in the middle, Lyrics, Up Next, AirPlay
/// and the volume on the right.
struct PlayerBar: View {
    @Binding var showsUpNext: Bool
    let cover: Namespace.ID
    @Environment(Player.self) private var player
    @Environment(\.showsNowPlaying) private var showsNowPlaying

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 12) {
                Button(action: openNowPlaying) {
                    FlyingCover(cover: cover, cornerRadius: 9)
                }
                .frame(width: 50, height: 50)
                .buttonStyle(.plain)
                .accessibilityLabel("Open Now Playing")
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.current?.title ?? "Nothing playing").fontWeight(.semibold)
                    Text(player.lastError ?? player.current?.artist ?? "")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                SaveToPlaylistButton(song: player.current, arrowEdge: .top,
                                     answersShortcut: showsNowPlaying?.wrappedValue != true)
                LikeButton(videoID: player.current?.videoID)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 2) {
                HStack(spacing: 8) { TransportButtons(prominentPlay: true) }
                PlaybackTimeline(thickness: 4)
            }
            .frame(minWidth: 280, maxWidth: 400)

            // The slider while there's room for it; in a narrow window, the speaker and its popover.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) {
                    LyricsButton()
                    UpNextToggle(showsUpNext: $showsUpNext)
                    MiniPlayerButton()
                    AirPlayButton()
                    InlineVolume().padding(.horizontal, 4)
                }
                HStack(spacing: 2) {
                    LyricsButton()
                    UpNextToggle(showsUpNext: $showsUpNext)
                    MiniPlayerButton()
                    AirPlayButton()
                    VolumeButton()
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .buttonStyle(GlyphButtonStyle())
        .toggleStyle(GlyphToggleStyle())
        .labelStyle(.iconOnly)
        .padding(.horizontal, 14)
        .frame(height: 76)
        .modifier(PlayerSurface(cornerRadius: 28))
        .padding(12)
    }

    private func openNowPlaying() { showsNowPlaying?.wrappedValue = true }
}
