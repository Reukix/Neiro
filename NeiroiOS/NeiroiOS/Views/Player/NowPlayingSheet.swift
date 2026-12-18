import AVKit
import SwiftUI
import UIKit
import YTMKit

/// Immersive full-screen Now Playing sheet with ambient artwork color backdrop, interactive
/// swipe-down dismissal, swipe-up lyrics gesture, scrubber, synced bilingual lyrics mode,
/// Up Next queue, AirPlay picker, and sleep timer.
struct NowPlayingSheet: View {
    enum PanelMode: String, CaseIterable {
        case artwork
        case lyrics
        case queue
    }

    private enum VerticalDragLock {
        case dismiss
        case openLyrics
        case collapsePanel
        case skipHorizontal
        case ignored
    }

    private static let dismissDistanceThreshold: CGFloat = 105
    private static let dismissVelocityThreshold: CGFloat = 240
    private static let swipeUpThreshold: CGFloat = 52
    private static let swipeUpVelocityThreshold: CGFloat = 130
    private static let collapsePanelThreshold: CGFloat = 48
    private static let horizontalSkipThreshold: CGFloat = 68

    private enum RightPaneTab: String, CaseIterable {
        case lyrics
        case queue
    }

    @Environment(PlayerEngine.self) private var player
    @Environment(AccountStore.self) private var account
    @Environment(LyricsStore.self) private var lyrics
    @Environment(DownloadStore.self) private var downloads
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(ThemeStore.self) private var theme
    @Environment(\.dismiss) private var dismiss

    private struct LyricSharePayload: Identifiable {
        let id = UUID()
        let song: QueueItem
        let lyrics: Lyrics
    }

    @State private var mode: PanelMode = .artwork
    @State private var rightPaneTab: RightPaneTab = .lyrics
    @State private var playlistPickerTrack: Track?
    @State private var commentSheetSong: QueueItem?
    @State private var lyricSharePayload: LyricSharePayload?
    @State private var showEqualizer = false
    @State private var isScrubbing = false
    @State private var lastViewportHeight: CGFloat = 844
    @State private var hingePosture: DuoHingePosture = .none
    @State private var dragOffset: CGFloat = 0
    @State private var upwardPull: CGFloat = 0
    @State private var panelCollapsePull: CGFloat = 0
    @State private var artworkSwipeX: CGFloat = 0
    @State private var dragLock: VerticalDragLock?
    @State private var hasTriggeredUpHaptic = false
    @State private var hasTriggeredSkipHaptic = false
    @State private var isDismissing = false

    private var sheetCornerRadius: CGFloat {
        guard dragOffset > 0 else { return 0 }
        return min(dragOffset * 0.45, 44)
    }

    private func sheetScale(for height: CGFloat) -> CGFloat {
        guard dragOffset > 0 else { return 1 }
        return max(0.94, 1 - (dragOffset / max(height, 600)) * 0.06)
    }

    private func dismissScrimOpacity(for height: CGFloat) -> Double {
        guard dragOffset > 0 else { return 0 }
        let progress = min(Double(dragOffset / max(height * 0.65, 360)), 1)
        return max(0, 0.42 * (1 - progress))
    }

    var body: some View {
        GeometryReader { viewport in
            let viewportSize = viewport.size
            let division = viewport.duoDivision
            let isShort = DuoLayout.isShortHeight(viewportSize.height)
            let isTabletop = hingePosture.isPartiallyOpen && (division?.isHorizontal == true)
            // Compute dual-pane strictly from the outer container's proposed width (never child width)
            // so rotating back to portrait always restores single-column layout with zero clipping.
            let isDualPane = !isTabletop && viewportSize.width >= 600

            ZStack {
                Color.black
                    .opacity(dismissScrimOpacity(for: viewportSize.height))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    topBar

                    if let song = player.current {
                        if isTabletop {
                            tabletopLayout(song: song, size: viewportSize, division: division)
                        } else if isDualPane {
                            dualPaneLayout(song: song, size: viewportSize, division: division, isShort: isShort)
                        } else {
                            compactLayout(song: song, size: viewportSize, isShort: isShort)
                        }
                    } else {
                        Spacer()
                        ContentUnavailableView("Nothing Playing", systemImage: "music.note")
                        Spacer()
                    }
                }
                .frame(width: viewportSize.width, height: viewportSize.height)
                .foregroundStyle(.white)
                .background {
                    AmbientArtworkBackdrop(
                        artworkURL: player.current?.artworkURL,
                        isPlaying: player.isPlaying && dragOffset == 0 && upwardPull == 0,
                        topCornerRadius: sheetCornerRadius
                    )
                }
                .shadow(color: .black.opacity(dragOffset > 0 ? 0.45 : 0), radius: 24, y: -6)
                .scaleEffect(sheetScale(for: viewportSize.height), anchor: .bottom)
                .offset(y: dragOffset)
            }
            .onChange(of: viewportSize.height, initial: true) { _, newHeight in
                if newHeight > 0 { lastViewportHeight = newHeight }
            }
        }
        .preferredColorScheme(.dark)
        .disableVerticalBarIfSupported()
        .observeDuoHinge { posture in
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                hingePosture = posture
            }
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .lyrics {
                rightPaneTab = .lyrics
            } else if newMode == .queue {
                rightPaneTab = .queue
            }
        }
        .onAppear {
            isDismissing = false
            dragOffset = 0
            upwardPull = 0
            panelCollapsePull = 0
            artworkSwipeX = 0
            dragLock = nil
            hasTriggeredUpHaptic = false
            hasTriggeredSkipHaptic = false
        }
        .sheet(item: $playlistPickerTrack) { track in
            AddToPlaylistSheet(track: track, ytm: player.ytm)
                .environment(account)
                .environment(theme)
                .tint(theme.accent)
        }
        .sheet(item: $commentSheetSong) { song in
            CommentsSheet(song: song, ytm: player.ytm)
                .environment(player)
                .environment(account)
                .environment(theme)
                .tint(theme.accent)
        }
        .sheet(item: $lyricSharePayload) { payload in
            LyricShareSheet(song: payload.song, lyrics: payload.lyrics)
                .environment(theme)
                .tint(theme.accent)
        }
        .sheet(isPresented: $showEqualizer) {
            EqualizerSheet()
                .environment(player)
                .environment(theme)
                .tint(theme.accent)
        }
    }

    @ViewBuilder
    private func compactLayout(song: QueueItem, size: CGSize, isShort: Bool) -> some View {
        Group {
            switch mode {
            case .artwork:
                artworkView(song: song, size: size, isShort: isShort)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            case .lyrics:
                VStack(spacing: 0) {
                    compactHeader(song: song)
                    LyricsView()
                }
                .offset(y: min(panelCollapsePull * 0.35, 36))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            case .queue:
                VStack(spacing: 0) {
                    compactHeader(song: song)
                    QueueSheetView()
                }
                .offset(y: min(panelCollapsePull * 0.35, 36))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }

        if mode == .artwork {
            controlsBlock(song: song, compact: isShort, enableArtworkGestures: true)
        } else {
            compactControlsBlock
        }

        bottomModeBar
    }

    /// Dual-pane Now Playing for unfolded iPhone Duo (`951×669` / `669×951`), iPhone landscape, and iPad:
    /// left pane hosts cover artwork + scrubber + transport controls; right pane hosts live synced
    /// bilingual lyrics & Up Next queue side by side, aligned around any vertical hinge division.
    private func dualPaneLayout(
        song: QueueItem,
        size: CGSize,
        division: DuoHingeDivision?,
        isShort: Bool
    ) -> some View {
        let verticalDivision = division?.isVertical == true ? division : nil
        let horizontalInset: CGFloat = 24
        let usableWidth = max(size.width - horizontalInset * 2, 480)
        let hingeGap: CGFloat
        let leftPaneWidth: CGFloat

        if let div = verticalDivision,
           div.frame.minX > 250,
           size.width - div.frame.maxX > 250 {
            hingeGap = max(div.frame.width + 16, 24)
            leftPaneWidth = max(240, div.frame.minX - horizontalInset - 8)
        } else {
            hingeGap = 24
            leftPaneWidth = min(max(usableWidth * 0.44, 260), 420)
        }

        let isUltraShort = size.height < 480
        let maxArtwork = isUltraShort
            ? min(112, max(86, size.height * 0.28))
            : min(leftPaneWidth - 40, max(150, size.height * 0.36))

        return HStack(alignment: .center, spacing: hingeGap) {
            // Left pane: Artwork + track info + scrubber + transport + AirPlay
            VStack(spacing: isUltraShort ? 8 : (isShort ? 12 : 18)) {
                Spacer(minLength: 2)

                if isUltraShort {
                    // Compact iPhone landscape left pane: artwork beside song info so controls breathe.
                    HStack(alignment: .center, spacing: 14) {
                        ArtworkView(url: song.artworkURL, cornerRadius: 14, pixelSize: 544)
                            .frame(width: maxArtwork, height: maxArtwork)
                            .scaleEffect(player.isPlaying ? 1.0 : 0.94)
                            .animation(.spring(response: 0.45, dampingFraction: 0.78), value: player.isPlaying)
                            .shadow(color: .black.opacity(0.42), radius: 14, y: 8)

                        VStack(alignment: .leading, spacing: 6) {
                            Text(song.title)
                                .font(.headline.bold())
                                .lineLimit(2)
                            Text(song.artist)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.74))
                                .lineLimit(1)
                            songTitleRow(song: song, horizontalPadding: 0, showText: false)
                        }
                    }
                    .padding(.horizontal, 8)
                } else {
                    ArtworkView(url: song.artworkURL, cornerRadius: 18, pixelSize: 1080)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: maxArtwork, maxHeight: maxArtwork)
                        .scaleEffect(player.isPlaying ? 1.0 : 0.93)
                        .animation(.spring(response: 0.45, dampingFraction: 0.78), value: player.isPlaying)
                        .shadow(color: .black.opacity(0.42), radius: 22, y: 12)

                    songTitleRow(song: song, horizontalPadding: 8)
                }

                controlsBlock(song: song, compact: true, horizontalPadding: 8)

                if !isUltraShort {
                    HStack {
                        AirPlayRoutePicker(activeTint: theme.accentUIColor)
                            .frame(width: 44, height: 32)
                        Spacer()
                    }
                    .padding(.horizontal, 4)
                }

                Spacer(minLength: 2)
            }
            .frame(width: leftPaneWidth)
            .contentShape(Rectangle())
            .simultaneousGesture(dismissOnlyVerticalGesture)

            // Right pane: Live Synced Lyrics / Up Next Queue simultaneously visible
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    rightPanePill(title: String(localized: "Lyrics"), icon: "quote.bubble", tab: .lyrics)
                    rightPanePill(title: String(localized: "Up Next"), icon: "list.bullet", tab: .queue)
                }
                .padding(4)
                .background(.white.opacity(0.1), in: Capsule())
                .padding(.top, 12)
                .padding(.bottom, 6)

                Group {
                    switch rightPaneTab {
                    case .lyrics:
                        LyricsView()
                    case .queue:
                        QueueSheetView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 0.75)
            )
            .padding(.bottom, 14)
        }
        .padding(.horizontal, horizontalInset)
        .padding(.top, 4)
    }

    /// Tabletop / Flex posture layout for partially open iPhone Duo rotated horizontally:
    /// top screen showcases cover art + live lyric line; bottom screen holds ergonomic playback deck.
    private func tabletopLayout(song: QueueItem, size: CGSize, division: DuoHingeDivision?) -> some View {
        let topAvailable = max(200, (division?.frame.minY ?? size.height * 0.48) - 56)
        let creaseGap = max(division?.frame.height ?? 16, 16)
        let coverSize = min(topAvailable - 48, 220)

        return VStack(spacing: 0) {
            // Top half (angled display): Showcase artwork + title + active live lyric
            HStack(spacing: 22) {
                ArtworkView(url: song.artworkURL, cornerRadius: 18, pixelSize: 1080)
                    .frame(width: coverSize, height: coverSize)
                    .shadow(color: .black.opacity(0.42), radius: 20, y: 10)

                VStack(alignment: .leading, spacing: 8) {
                    Text(song.title)
                        .font(.title2.bold())
                        .lineLimit(2)
                    Text(song.artist)
                        .font(.headline)
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(1)

                    TabletopActiveLyricView()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: topAvailable)

            // Crease safe gap
            Color.clear.frame(height: creaseGap)

            // Bottom half (flat deck): Scrubber + controls + actions
            VStack(spacing: 16) {
                Spacer(minLength: 4)
                songTitleRow(song: song, horizontalPadding: 28, showText: false)
                controlsBlock(song: song, compact: false, horizontalPadding: 28)
                HStack {
                    Spacer()
                    AirPlayRoutePicker(activeTint: theme.accentUIColor)
                        .frame(width: 44, height: 34)
                    Spacer()
                }
                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: "\(song.videoID)|\(lyrics.preference.rawValue)|\(lyrics.showTranslation)") {
            await lyrics.load(for: song, liveDuration: player.duration)
        }
    }

    private func rightPanePill(title: String, icon: String, tab: RightPaneTab) -> some View {
        let active = rightPaneTab == tab
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                rightPaneTab = tab
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(active ? theme.onAccent : .white.opacity(0.82))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(active ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.clear), in: Capsule())
        }
        .buttonStyle(.plain)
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
                moreActionsMenu
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "ellipsis")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.1), in: Circle())

                    if player.sleepTimerOption != .off || player.isEQActive || abs(player.playbackSpeed - 1.0) > 0.01 {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 8, height: 8)
                            .offset(x: -1, y: 1)
                    }
                }
            }
            .accessibilityLabel("More Options")
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .contentShape(Rectangle())
        .simultaneousGesture(dismissOnlyVerticalGesture)
    }

    private func artworkView(song: QueueItem, size: CGSize, isShort: Bool) -> some View {
        let maxArtworkWidth: CGFloat = isShort
            ? min(236, max(160, size.height * 0.34))
            : min(340, max(200, size.width - 56))

        return VStack(spacing: isShort ? 14 : 24) {
            Spacer(minLength: 4)
            ArtworkView(url: song.artworkURL, cornerRadius: 18, pixelSize: 1080)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: maxArtworkWidth, maxHeight: maxArtworkWidth)
                .scaleEffect(player.isPlaying ? 1.0 : 0.92)
                .animation(.spring(response: 0.45, dampingFraction: 0.78), value: player.isPlaying)
                .offset(x: artworkSwipeX)
                .rotationEffect(.degrees(Double(artworkSwipeX) * 0.045))
                .opacity(max(0.55, 1.0 - Double(abs(artworkSwipeX)) / 280.0))
                .shadow(color: .black.opacity(0.42), radius: 26, y: 14)
                .padding(.horizontal, 28)

            songTitleRow(song: song, horizontalPadding: 24)
            Spacer(minLength: 4)
        }
        .offset(y: -min(upwardPull * 0.28, 34))
        .overlay(alignment: .bottom) {
            if upwardPull > 6 {
                let ready = upwardPull >= Self.swipeUpThreshold
                HStack(spacing: 5) {
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.bold))
                    Text("Lyrics")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(ready ? theme.onAccent : .white.opacity(0.92))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    ready ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.white.opacity(0.18)),
                    in: Capsule()
                )
                .opacity(min(Double(upwardPull) / 36.0, 1.0))
                .offset(y: -min(upwardPull * 0.22, 18))
                .animation(.easeOut(duration: 0.14), value: ready)
                .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(artworkVerticalGesture)
    }

    private func songTitleRow(song: QueueItem, horizontalPadding: CGFloat, showText: Bool = true) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if showText {
                VStack(alignment: .leading, spacing: 4) {
                    if let albumID = song.albumID {
                        Button {
                            coordinator.navigate(to: .collection(browseID: albumID, title: song.album ?? song.title))
                        } label: {
                            Text(song.title)
                                .font(.title3.bold())
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(song.title)
                            .font(.title3.bold())
                            .lineLimit(2)
                    }

                    if let artistID = song.artistID {
                        Button {
                            coordinator.navigate(to: .artist(browseID: artistID, name: song.artist))
                        } label: {
                            HStack(spacing: 4) {
                                Text(song.artist)
                                    .font(.body)
                                    .foregroundStyle(.white.opacity(0.76))
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.45))
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(song.artist)
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                }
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
                    playlistPickerTrack = Track(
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
        .padding(.horizontal, horizontalPadding)
    }

    private func compactHeader(song: QueueItem) -> some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    mode = .artwork
                }
            } label: {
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
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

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
        .contentShape(Rectangle())
        .simultaneousGesture(collapsePanelGesture)
    }

    private func controlsBlock(
        song: QueueItem,
        compact: Bool = false,
        horizontalPadding: CGFloat = 24,
        enableArtworkGestures: Bool = false
    ) -> some View {
        let tight = compact
        let playSize: CGFloat = tight ? 58 : 68

        return VStack(spacing: tight ? 12 : 18) {
            if let errorMessage = player.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .padding(.horizontal, horizontalPadding)
            }

            // Isolated leaf scrubber + interactive Audio Quality pill so 5 Hz position updates
            // never re-evaluate NowPlayingSheet.body, MeshGradient, or ArtworkView.
            PlaybackScrubberRow(isScrubbing: $isScrubbing)
                .padding(.horizontal, horizontalPadding)

            // Main transport row
            HStack(spacing: tight ? 22 : 28) {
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
                        .font(tight ? .title2 : .title)
                }
                .buttonStyle(.plain)

                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Circle()
                            .fill(.white)
                            .frame(width: playSize, height: playSize)
                        if player.isLoading {
                            ProgressView()
                                .tint(.black)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(tight ? .title2 : .title)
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
                        .font(tight ? .title2 : .title)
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
            .padding(.bottom, tight ? 2 : 6)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(artworkVerticalGesture, isEnabled: enableArtworkGestures)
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
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(collapsePanelGesture)
    }

    private var bottomModeBar: some View {
        HStack {
            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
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
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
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
        .contentShape(Rectangle())
        .simultaneousGesture(bottomBarVerticalGesture)
    }

    // MARK: - Interactive Vertical Gestures

    /// Bottom bar supports swipe-up to open lyrics / swipe-down to dismiss in artwork mode,
    /// and swipe-down to collapse back to artwork when viewing lyrics or queue.
    private var bottomBarVerticalGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                if mode == .artwork {
                    handleArtworkDragChanged(value)
                } else {
                    handleCollapseDragChanged(value)
                }
            }
            .onEnded { value in
                if mode == .artwork {
                    handleArtworkDragEnded(value)
                } else {
                    handleCollapseDragEnded(value)
                }
            }
    }

    /// Supports both swipe-down to return Home and swipe-up to open synced lyrics from the main artwork view.
    private var artworkVerticalGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged(handleArtworkDragChanged)
            .onEnded(handleArtworkDragEnded)
    }

    private func handleArtworkDragChanged(_ value: DragGesture.Value) {
        guard !isScrubbing, !isDismissing else { return }
        let tx = value.translation.width
        let ty = value.translation.height

        if dragLock == nil {
            guard hypot(tx, ty) >= 12 else { return }
            if abs(tx) > abs(ty) * 1.15 {
                dragLock = .skipHorizontal
            } else if abs(tx) > abs(ty) * 0.85 {
                dragLock = .ignored
            } else if ty > 0 {
                dragLock = .dismiss
            } else {
                dragLock = .openLyrics
            }
        }

        switch dragLock {
        case .dismiss:
            dragOffset = max(0, ty)
            upwardPull = 0
            artworkSwipeX = 0
        case .openLyrics:
            dragOffset = 0
            artworkSwipeX = 0
            let pull = max(0, -ty)
            upwardPull = min(pull, 140)
            if pull >= Self.swipeUpThreshold && !hasTriggeredUpHaptic {
                hasTriggeredUpHaptic = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        case .skipHorizontal:
            dragOffset = 0
            upwardPull = 0
            artworkSwipeX = max(-140, min(140, tx * 0.65))
            if abs(tx) >= Self.horizontalSkipThreshold && !hasTriggeredSkipHaptic {
                hasTriggeredSkipHaptic = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        case .collapsePanel, .ignored, .none:
            break
        }
    }

    private func handleArtworkDragEnded(_ value: DragGesture.Value) {
        let lock = dragLock
        dragLock = nil
        hasTriggeredUpHaptic = false
        hasTriggeredSkipHaptic = false

        switch lock {
        case .dismiss:
            if value.translation.height > Self.dismissDistanceThreshold ||
                value.predictedEndTranslation.height > Self.dismissVelocityThreshold {
                finishInteractiveDismiss()
            } else {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                    dragOffset = 0
                }
            }
        case .openLyrics:
            if value.translation.height < -Self.swipeUpThreshold ||
                value.predictedEndTranslation.height < -Self.swipeUpVelocityThreshold {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    mode = .lyrics
                    upwardPull = 0
                }
            } else {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
                    upwardPull = 0
                }
            }
        case .skipHorizontal:
            let tx = value.translation.width
            let predicted = value.predictedEndTranslation.width
            if tx < -Self.horizontalSkipThreshold || predicted < -140 {
                player.next()
            } else if tx > Self.horizontalSkipThreshold || predicted > 140 {
                player.previous()
            }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                artworkSwipeX = 0
            }
        case .collapsePanel, .ignored, .none:
            break
        }
    }

    /// Always allows dragging down from the top bar / grabber to dismiss the sheet back to Home.
    private var dismissOnlyVerticalGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                guard !isScrubbing, !isDismissing else { return }
                let tx = value.translation.width
                let ty = value.translation.height

                if dragLock == nil {
                    guard hypot(tx, ty) >= 10 else { return }
                    if abs(tx) > abs(ty) * 0.9 || ty < 0 {
                        dragLock = .ignored
                    } else {
                        dragLock = .dismiss
                    }
                }

                if dragLock == .dismiss {
                    dragOffset = max(0, ty)
                }
            }
            .onEnded { value in
                let lock = dragLock
                dragLock = nil
                guard lock == .dismiss else { return }
                if value.translation.height > Self.dismissDistanceThreshold ||
                    value.predictedEndTranslation.height > Self.dismissVelocityThreshold {
                    finishInteractiveDismiss()
                } else {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        dragOffset = 0
                    }
                }
            }
    }

    /// Allows swiping down on the compact song header or bottom controls in lyrics/queue mode to return to artwork.
    private var collapsePanelGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged(handleCollapseDragChanged)
            .onEnded(handleCollapseDragEnded)
    }

    private func handleCollapseDragChanged(_ value: DragGesture.Value) {
        guard !isDismissing else { return }
        let tx = value.translation.width
        let ty = value.translation.height

        if dragLock == nil {
            guard hypot(tx, ty) >= 12 else { return }
            if abs(tx) > abs(ty) * 0.85 || ty < 0 {
                dragLock = .ignored
            } else {
                dragLock = .collapsePanel
            }
        }

        if dragLock == .collapsePanel {
            panelCollapsePull = max(0, ty)
        }
    }

    private func handleCollapseDragEnded(_ value: DragGesture.Value) {
        let lock = dragLock
        dragLock = nil
        guard lock == .collapsePanel else { return }
        if value.translation.height > Self.collapsePanelThreshold ||
            value.predictedEndTranslation.height > 120 {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                mode = .artwork
                panelCollapsePull = 0
            }
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
                panelCollapsePull = 0
            }
        }
    }

    private func finishInteractiveDismiss() {
        guard !isDismissing else { return }
        isDismissing = true
        let targetOffset = max(lastViewportHeight, 800) + 60
        withAnimation(.easeOut(duration: 0.2)) {
            dragOffset = targetOffset
            upwardPull = 0
            panelCollapsePull = 0
        }
        Task {
            try? await Task.sleep(for: .milliseconds(210))
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                coordinator.showNowPlaying = false
            }
        }
    }

    @ViewBuilder
    private var moreActionsMenu: some View {
        if let song = player.current {
            Button {
                commentSheetSong = song
            } label: {
                Label("Comments", systemImage: "bubble.left.and.bubble.right")
            }

            if let loaded = lyrics.lyrics {
                Button {
                    lyricSharePayload = LyricSharePayload(song: song, lyrics: loaded)
                } label: {
                    Label("Share Lyrics Card", systemImage: "text.quote")
                }
            }

            if downloads.isDownloaded(song.videoID) {
                Button(role: .destructive) {
                    downloads.removeDownload(song.videoID)
                } label: {
                    Label("Remove Download", systemImage: "trash")
                }
            } else if let progress = downloads.activeProgress[song.videoID] {
                Button {
                    downloads.cancelDownload(song.videoID)
                } label: {
                    Label("Downloading \(Int(progress * 100))% (Cancel)", systemImage: "xmark.circle")
                }
            } else {
                Button {
                    downloads.download(song)
                } label: {
                    Label("Download Offline", systemImage: "arrow.down.circle")
                }
            }

            Divider()

            Button {
                showEqualizer = true
            } label: {
                Label(
                    player.isEQActive ? "Equalizer (\(player.eqPreset.displayName))" : "Equalizer & Speed",
                    systemImage: "slider.vertical.3"
                )
            }

            Menu {
                ForEach(PlayerEngine.speedOptions, id: \.self) { speed in
                    Button {
                        player.playbackSpeed = speed
                    } label: {
                        if abs(player.playbackSpeed - speed) < 0.01 {
                            Label(EqualizerSheet.formatSpeed(speed), systemImage: "checkmark")
                        } else {
                            Text(EqualizerSheet.formatSpeed(speed))
                        }
                    }
                }
            } label: {
                Label("Playback Speed (\(EqualizerSheet.formatSpeed(player.playbackSpeed)))", systemImage: "gauge.with.needle")
            }

            Menu {
                sleepTimerMenu
            } label: {
                Label("Sleep Timer", systemImage: player.sleepTimerOption == .off ? "moon" : "moon.fill")
            }

            if song.artistID != nil || song.albumID != nil {
                Divider()
                if let artistID = song.artistID {
                    Button {
                        coordinator.navigate(to: .artist(browseID: artistID, name: song.artist))
                    } label: {
                        Label("Go to Artist", systemImage: "person.circle")
                    }
                }
                if let albumID = song.albumID {
                    Button {
                        coordinator.navigate(to: .collection(browseID: albumID, title: song.album ?? song.title))
                    } label: {
                        Label("Go to Album", systemImage: "square.stack")
                    }
                }
            }

            if let shareURL = URL(string: "https://music.youtube.com/watch?v=\(song.videoID)") {
                Divider()
                ShareLink(item: shareURL) {
                    Label("Share Song Link", systemImage: "square.and.arrow.up")
                }
            }
        }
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

/// Isolated playback scrubber + Audio Quality switcher pill so `player.position` ticks never
/// invalidate the surrounding Now Playing artwork, lyrics, or MeshGradient backdrop.
private struct PlaybackScrubberRow: View {
    @Binding var isScrubbing: Bool

    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme
    @State private var scrubValue: TimeInterval = 0

    var body: some View {
        VStack(spacing: 6) {
            let maxDur = max(player.duration, 1)
            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubValue : min(player.position, maxDur) },
                    set: { scrubValue = $0 }
                ),
                in: 0...maxDur,
                onEditingChanged: { editing in
                    if editing {
                        scrubValue = min(player.position, maxDur)
                    }
                    isScrubbing = editing
                    if !editing {
                        player.seek(to: scrubValue)
                    }
                }
            )
            .tint(theme.accent)
            .disabled(player.isLive || player.duration <= 0)

            HStack(alignment: .center) {
                if player.isLive {
                    Label("LIVE", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption2.bold())
                        .foregroundStyle(.red)
                    Spacer()
                } else {
                    Text(NeiroTheme.formatTime(isScrubbing ? scrubValue : player.position))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.68))

                    Spacer(minLength: 8)

                    audioQualityPill

                    Spacer(minLength: 8)

                    let remaining = max(0, player.duration - (isScrubbing ? scrubValue : player.position))
                    Text("-\(NeiroTheme.formatTime(remaining))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.68))
                }
            }
        }
    }

    private var audioQualityPill: some View {
        Menu {
            ForEach(AudioQuality.allCases, id: \.self) { tier in
                Button {
                    player.audioQuality = tier
                } label: {
                    if player.audioQuality == tier {
                        Label(tier.displayName, systemImage: "checkmark")
                    } else {
                        Text(tier.displayName)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "waveform")
                    .font(.system(size: 9, weight: .bold))
                Text(qualitySummaryLabel)
                    .font(.caption2.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(.white.opacity(0.86))
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(.white.opacity(0.14), in: Capsule())
        }
        .accessibilityLabel("Audio Quality")
    }

    private var qualitySummaryLabel: String {
        var parts = [player.activeQualityBadge ?? player.audioQuality.shortBadge]
        if player.isEQActive { parts.append("EQ") }
        if abs(player.playbackSpeed - 1.0) > 0.01 {
            parts.append(EqualizerSheet.formatSpeed(player.playbackSpeed))
        }
        return parts.joined(separator: " · ")
    }
}

/// Isolated active lyric line view for iPhone Duo tabletop mode so `player.position` updates
/// only re-render the 2-line lyric text rather than the full tabletop layout.
private struct TabletopActiveLyricView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(LyricsStore.self) private var lyrics

    var body: some View {
        if let loaded = lyrics.lyrics,
           loaded.isSynced,
           let idx = loaded.line(at: player.position + lyrics.offset),
           loaded.lines.indices.contains(idx) {
            let activeLine = loaded.lines[idx]
            if !activeLine.text.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text(activeLine.text)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if lyrics.showTranslation, let trans = activeLine.translation, !trans.isEmpty {
                        Text(trans)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                .padding(.top, 8)
                .animation(.easeOut(duration: 0.2), value: activeLine.text)
            }
        }
    }
}
