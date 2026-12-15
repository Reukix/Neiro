import AVKit
import SwiftUI
import YTMKit

/// Immersive full-screen Now Playing sheet with ambient artwork color backdrop, interactive
/// scrubber, synced bilingual lyrics mode, Up Next queue, AirPlay picker, and sleep timer.
struct NowPlayingSheet: View {
    enum PanelMode: String, CaseIterable {
        case artwork
        case lyrics
        case queue
    }

    @Environment(PlayerEngine.self) private var player
    @Environment(AccountStore.self) private var account
    @Environment(LyricsStore.self) private var lyrics
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(ThemeStore.self) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var mode: PanelMode = .artwork
    @State private var backdropColor = Color(red: 0.14, green: 0.13, blue: 0.18)
    @State private var isScrubbing = false
    @State private var scrubValue: TimeInterval = 0

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [backdropColor, NeiroTheme.deepBackdrop],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.6), value: backdropColor)

            VStack(spacing: 0) {
                topBar

                if let song = player.current {
                    switch mode {
                    case .artwork:
                        artworkView(song: song)
                    case .lyrics:
                        VStack(spacing: 0) {
                            compactHeader(song: song)
                            LyricsView()
                        }
                    case .queue:
                        VStack(spacing: 0) {
                            compactHeader(song: song)
                            QueueSheetView()
                        }
                    }

                    if mode == .artwork {
                        controlsBlock(song: song)
                    } else {
                        compactControlsBlock
                    }

                    bottomModeBar
                } else {
                    Spacer()
                    ContentUnavailableView("Nothing Playing", systemImage: "music.note")
                    Spacer()
                }
            }
            .foregroundStyle(.white)
            .preferredColorScheme(.dark)
        }
        .task(id: player.current?.artworkURL) {
            backdropColor = await NeiroTheme.dominantColor(from: player.current?.artworkURL)
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.headline.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")

            Spacer()

            Capsule()
                .fill(.white.opacity(0.3))
                .frame(width: 36, height: 5)

            Spacer()

            Menu {
                sleepTimerMenu
            } label: {
                Image(systemName: player.sleepTimerOption == .off ? "moon" : "moon.fill")
                    .font(.headline)
                    .foregroundStyle(player.sleepTimerOption == .off ? .white : theme.accent)
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .accessibilityLabel("Sleep Timer")
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private func artworkView(song: QueueItem) -> some View {
        VStack(spacing: 24) {
            Spacer(minLength: 8)
            ArtworkView(url: song.artworkURL, cornerRadius: 18, pixelSize: 1080)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 340)
                .scaleEffect(player.isPlaying ? 1.0 : 0.92)
                .animation(.spring(response: 0.45, dampingFraction: 0.78), value: player.isPlaying)
                .shadow(color: .black.opacity(0.42), radius: 26, y: 14)
                .padding(.horizontal, 28)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.title)
                        .font(.title3.bold())
                        .lineLimit(2)
                    Text(song.artist)
                        .font(.body)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if account.isSignedIn {
                    let liked = account.isLiked(song.videoID)
                    Button {
                        Task {
                            await account.toggleLike(videoID: song.videoID)
                            player.syncNowPlaying()
                        }
                    } label: {
                        Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                            .font(.title3)
                            .foregroundStyle(liked ? theme.accent : .white.opacity(0.85))
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        coordinator.playlistPickerTrack = Track(
                            videoID: song.videoID,
                            title: song.title,
                            artists: [BrowseLink(name: song.artist, browseID: song.artistID)],
                            album: song.album.map { BrowseLink(name: $0, browseID: song.albumID) },
                            duration: song.duration,
                            thumbnails: song.artworkURL.map { [Thumbnail(url: $0, width: 544, height: 544)] } ?? [],
                            isExplicit: song.isExplicit
                        )
                    } label: {
                        Image(systemName: "text.badge.plus")
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            Spacer(minLength: 8)
        }
    }

    private func compactHeader(song: QueueItem) -> some View {
        HStack(spacing: 12) {
            ArtworkView(url: song.smallArtworkURL ?? song.artworkURL, cornerRadius: 8)
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(song.artist)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer()
            if account.isSignedIn {
                let liked = account.isLiked(song.videoID)
                Button {
                    Task {
                        await account.toggleLike(videoID: song.videoID)
                        player.syncNowPlaying()
                    }
                } label: {
                    Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                        .foregroundStyle(liked ? theme.accent : .white.opacity(0.8))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func controlsBlock(song: QueueItem) -> some View {
        VStack(spacing: 18) {
            if let errorMessage = player.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .padding(.horizontal, 24)
            }

            // Scrubber
            VStack(spacing: 6) {
                let maxDur = max(player.duration, 1)
                Slider(
                    value: Binding(
                        get: { isScrubbing ? scrubValue : min(player.position, maxDur) },
                        set: { scrubValue = $0 }
                    ),
                    in: 0...maxDur,
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if !editing {
                            player.seek(to: scrubValue)
                        }
                    }
                )
                .tint(theme.accent)
                .disabled(player.isLive || player.duration <= 0)

                HStack {
                    if player.isLive {
                        Label("LIVE", systemImage: "dot.radiowaves.left.and.right")
                            .font(.caption2.bold())
                            .foregroundStyle(.red)
                        Spacer()
                    } else {
                        Text(NeiroTheme.formatTime(isScrubbing ? scrubValue : player.position))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.68))
                        Spacer()
                        let remaining = max(0, player.duration - (isScrubbing ? scrubValue : player.position))
                        Text("-\(NeiroTheme.formatTime(remaining))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.68))
                    }
                }
            }
            .padding(.horizontal, 24)

            // Main transport row
            HStack(spacing: 28) {
                Button {
                    player.shuffleEnabled.toggle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(player.shuffleEnabled ? theme.accent : .white.opacity(0.65))
                }
                .buttonStyle(.plain)

                Button {
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.title)
                }
                .buttonStyle(.plain)

                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Circle()
                            .fill(.white)
                            .frame(width: 68, height: 68)
                        if player.isLoading {
                            ProgressView()
                                .tint(.black)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title)
                                .foregroundStyle(.black)
                                .offset(x: player.isPlaying ? 0 : 2)
                        }
                    }
                }
                .buttonStyle(.plain)

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.title)
                }
                .buttonStyle(.plain)

                Button {
                    player.repeatMode = player.repeatMode.next
                } label: {
                    Image(systemName: player.repeatMode.systemImage)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.65) : theme.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 6)
        }
    }

    private var compactControlsBlock: some View {
        HStack(spacing: 36) {
            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.title3)
            }
            .buttonStyle(.plain)

            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 46))
            }
            .buttonStyle(.plain)

            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.title3)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
    }

    private var bottomModeBar: some View {
        HStack {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    mode = mode == .lyrics ? .artwork : .lyrics
                }
            } label: {
                Image(systemName: "quote.bubble")
                    .font(.headline)
                    .foregroundStyle(mode == .lyrics ? theme.onAccent : .white.opacity(0.85))
                    .frame(width: 44, height: 34)
                    .background(mode == .lyrics ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.clear), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Lyrics")

            Spacer()

            AirPlayRoutePicker(activeTint: theme.accentUIColor)
                .frame(width: 44, height: 34)

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    mode = mode == .queue ? .artwork : .queue
                }
            } label: {
                Image(systemName: "list.bullet")
                    .font(.headline)
                    .foregroundStyle(mode == .queue ? theme.onAccent : .white.opacity(0.85))
                    .frame(width: 44, height: 34)
                    .background(mode == .queue ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.clear), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Up Next")
        }
        .padding(.horizontal, 36)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var sleepTimerMenu: some View {
        if let remaining = player.sleepTimerRemaining {
            Text("Remaining: \(NeiroTheme.formatTime(remaining))")
        }
        Button("Off") { player.setSleepTimer(.off) }
        Button("15 Minutes") { player.setSleepTimer(.minutes(15)) }
        Button("30 Minutes") { player.setSleepTimer(.minutes(30)) }
        Button("45 Minutes") { player.setSleepTimer(.minutes(45)) }
        Button("60 Minutes") { player.setSleepTimer(.minutes(60)) }
        Button("End of Current Song") { player.setSleepTimer(.endOfTrack) }
    }
}

private struct AirPlayRoutePicker: UIViewRepresentable {
    let activeTint: UIColor

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = UIColor.white.withAlphaComponent(0.85)
        picker.activeTintColor = activeTint
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.activeTintColor = activeTint
    }
}
