import SwiftUI

/// The mini player's cover, as in the design: at rest only the album art and a hairline of progress;
/// under the pointer, Close, Open Neiro and ⋯ along the top, Previous, Play and Next in the middle,
/// and the song, Like and the scrubber along the bottom. With VoiceOver or Switch Control on, they stay.
struct MiniPlayerCover: View {
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var hovering = false
    /// Save to Playlist is open: the controls stay, or the + it hangs from would go with them.
    @State private var saving = false
    @State private var showsInfo = false
    @Environment(SongExtras.self) private var extras

    var body: some View {
        let song = player.current
        let showsControls = hovering || saving || voiceOver || switchControl || song == nil
        // The art behind, so a wide one (a live set's video still) fills the square without widening it.
        Color.clear
            .frame(width: 280, height: 280)
            .background { ArtworkView(url: song?.artworkURL?.artwork(size: 560), fallback: song?.artworkURL) }
            .overlay {
                if showsInfo && song != nil {
                    ArtworkInfoSheet(extras: extras, systemColorScheme: systemColorScheme,
                                     isPresented: showsInfo, compact: true, cornerRadius: 0) {
                        showsInfo = false
                    }
                    .transition(.opacity)
                } else if showsControls {
                    controls.transition(.opacity)
                } else {
                    ProgressLine(thickness: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(.opacity)
                }
            }
            .clipped()
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.2), value: showsControls)
        .animation(.easeInOut(duration: 0.2), value: showsInfo)
        .environment(\.colorScheme, .dark)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button("Close Mini Player", systemImage: "xmark") { dismissWindow(id: MiniPlayer.id) }
                Spacer()
                if player.current != nil {
                    Button("Track Info", systemImage: "info") { showsInfo = true }
                        .help("Show track, album, and artist details")
                }
                Button("Open Neiro", systemImage: "arrow.up.left.and.arrow.down.right") {
                    MainWindow.show(openWindow)
                }
                MiniPlayerOptionsButton()
            }
            .font(.system(size: 11, weight: .semibold))
            .buttonStyle(GlyphButtonStyle(size: 24, onGlass: true))
            Spacer(minLength: 0)
            transport
            Spacer(minLength: 0)
            songAndTime
        }
        .labelStyle(.iconOnly)
        .padding(8)
        .background {
            LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0),
                                   .init(color: .clear, location: 0.28),
                                   .init(color: .clear, location: 0.42),
                                   .init(color: .black.opacity(0.78), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private var transport: some View {
        HStack(spacing: 16) {
            Button("Previous", systemImage: "backward.fill", action: player.previous)
                .font(.system(size: 22))
            Button(player.isPlaying ? "Pause" : "Play",
                   systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                   action: player.togglePlay)
                .font(.system(size: 32))
                .contentTransition(.symbolEffect(.replace))
                .buttonStyle(GlyphButtonStyle(size: 56))
            Button("Next", systemImage: "forward.fill", action: player.next)
                .font(.system(size: 22))
        }
        .buttonStyle(GlyphButtonStyle(size: 40))
        .disabled(player.current == nil)
        .padding(.top, 8)
    }

    private var songAndTime: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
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
                SaveToPlaylistButton(song: player.current, arrowEdge: .top, isOpen: $saving)
                    .font(.system(size: 15))
                    .buttonStyle(GlyphButtonStyle(size: 28))
                LikeButton(videoID: player.current?.videoID)
                    .font(.system(size: 15))
                    .buttonStyle(GlyphButtonStyle(size: 28))
            }
            SeekBar(thickness: 3, height: 13)
            MiniPlayerTimes()
        }
        .padding(.horizontal, 4)
    }
}
