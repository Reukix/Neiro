import SwiftUI
import YTMKit

extension EnvironmentValues {
    /// Whether Now Playing covers the window. Anything showing the artwork can open it.
    @Entry var showsNowPlaying: Binding<Bool>?
}

extension URL {
    /// Video thumbnails come as hqdefault: 4:3, the 16:9 picture between black bars, which a square crop
    /// keeps. mqdefault is the same picture without them (320×180).
    var unboxed: URL {
        guard host == "i.ytimg.com", pathComponents.count == 4, pathComponents[1] == "vi",
              ["hqdefault.jpg", "sddefault.jpg", "default.jpg"].contains(pathComponents[3]) else { return self }
        return URL(string: "https://i.ytimg.com/vi/\(pathComponents[2])/mqdefault.jpg") ?? self
    }

    /// YouTube's picture URLs carry their size (`=w120-h120…` for artwork, `=s88…` for account and
    /// channel pictures); ask for a bigger one.
    func artwork(size: Int) -> URL {
        // Video thumbnails come as hqdefault, 480×360 with the picture letterboxed; maxresdefault is 1280×720.
        if host == "i.ytimg.com", size > 480, pathComponents.count == 4, pathComponents[1] == "vi" {
            return URL(string: "https://i.ytimg.com/vi/\(pathComponents[2])/maxresdefault.jpg") ?? self
        }
        let string = absoluteString
        if let range = string.range(of: #"=w\d+-h\d+"#, options: .regularExpression) {
            return URL(string: string.replacingCharacters(in: range, with: "=w\(size)-h\(size)")) ?? self
        }
        if let range = string.range(of: #"=s\d+"#, options: .regularExpression) {
            return URL(string: string.replacingCharacters(in: range, with: "=s\(size)")) ?? self
        }
        return self
    }
}

/// Now Playing's right-hand panel.
enum NowPlayingTab: String, CaseIterable, Identifiable {
    case upNext, lyrics, comments, related
    var id: Self { self }
    var title: LocalizedStringKey {
        switch self {
        case .upNext: "Up Next"
        case .lyrics: "Lyrics"
        case .comments: "Comments"
        case .related: "Related"
        }
    }
}

/// Full-window Now Playing: the artwork blurred and slowly drifting behind everything; the cover
/// with the song's controls under it; Up Next, Lyrics, Comments or Related beside it.
struct NowPlayingView: View {
    /// Where the cover flies to and from the bar's.
    let cover: Namespace.ID
    @Environment(Player.self) private var player
    @AppStorage("nowPlayingTab") private var tab = NowPlayingTab.upNext
    @AppStorage("nowPlayingShowsPanel") private var showsPanel = true
    /// As wide as its edge was dragged; the layout keeps it within what the window allows.
    @AppStorage("nowPlayingPanelWidth") private var panelWidth = Double(WindowChrome.panelWidth)
    @Environment(\.isFullScreen) private var isFullScreen
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(FullScreenReveal.self) private var reveal: FullScreenReveal?
    @Environment(\.showsNowPlaying) private var showsNowPlaying
    @Environment(SongExtras.self) private var extras
    /// Kept while the song plays, so switching tabs doesn't load its comments again.
    @State private var comments = SongComments()
    /// Taken on opening: left on the page under it, keyboard focus fell to the toolbar's Shuffle,
    /// whose ring then showed through Now Playing.
    @FocusState private var hasFocus: Bool

    var body: some View {
        let isVideo = player.current?.isVideo ?? false
        let art = player.current.flatMap { $0.isVideo ? $0.videoArtwork : $0.artworkURL?.artwork(size: 1200) }
        VStack(spacing: 0) {
            header
                .zIndex(1)   // full screen: moved down by the menu bar, over the panel's top
            GeometryReader { geo in
                let layout = NowPlayingLayout.fit(in: geo.size, isVideo: isVideo, panelWidth: panelWidth)
                HStack(spacing: showsPanel ? layout.columnSpacing : 0) {
                    PlayerColumn(art: art, cover: cover, layout: layout, extras: extras,
                                 systemColorScheme: systemColorScheme)
                        .frame(maxWidth: .infinity)
                    if showsPanel {
                        panel
                            .frame(width: layout.panelWidth)
                            .frame(maxHeight: .infinity)
                            .background(.black.opacity(0.24), in: .rect(cornerRadius: WindowChrome.panelCornerRadius))
                            .clipShape(.rect(cornerRadius: WindowChrome.panelCornerRadius))
                            .overlay(alignment: .leading) {
                                PanelResizeEdge(width: $panelWidth,
                                                range: Double(WindowChrome.panelWidth)...Double(layout.maxPanelWidth))
                            }
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(.spring(duration: 0.35, bounce: 0.15), value: showsPanel)
                .padding(.top, layout.topPadding)
                .padding(.leading, layout.leadingPadding)
                .padding(.trailing, layout.trailingPadding)
                .padding(.bottom, layout.bottomPadding)
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A background, not a ZStack sibling: the filled artwork is taller than the window, and as a
        // sibling it made the whole view taller, pushing the header off the top.
        .background { LivingArtwork(url: art) }
        .focusable()
        .focusEffectDisabled()
        .focused($hasFocus)
        .onAppear { hasFocus = true }
        .modifier(IdleFade(isOn: isFullScreen))
    }

    /// In the title bar: the panel's tabs, AirPlay, Mini Player. Close is the window toolbar's one
    /// button, just after the window's own (RootView): the toolbar takes clicks there. In full screen,
    /// where the toolbar only comes down with the menu bar, Close is here too, stepping back while the
    /// menu bar brings the toolbar's down beside the window's buttons.
    private var header: some View {
        HStack(spacing: 10) {
            if isFullScreen {
                Button("Close Now Playing", systemImage: "chevron.down") { showsNowPlaying?.wrappedValue = false }
                    .keyboardShortcut(.cancelAction)
                    .opacity(reveal?.isShown == true ? 0 : 1)
                    .allowsHitTesting(reveal?.isShown != true)
                    .accessibilityHidden(reveal?.isShown == true)
                    .animation(.easeOut(duration: 0.12), value: reveal?.isShown)
            }
            Spacer()
            AirPlayButton(size: 36, onGlass: true)
            MiniPlayerButton()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(GlyphButtonStyle(size: 36, onGlass: true))   // plain glass: .glass takes the accent
        .overlay {
            HStack(spacing: 2) {
                ForEach(NowPlayingTab.allCases) { item in
                    let selected = showsPanel && tab == item
                    Button {
                        withAnimation(.spring(duration: 0.35, bounce: 0.15)) {
                            if selected {
                                showsPanel = false
                            } else {
                                tab = item
                                showsPanel = true
                            }
                        }
                    } label: {
                        Text(item.title)
                            .font(.system(size: 13, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? .white : .white.opacity(0.75))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(selected ? .white.opacity(0.22) : .clear, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(.white.opacity(0.1), in: .capsule)
        }
        .padding(.horizontal, WindowChrome.sideInset)
        .frame(height: WindowChrome.toolbarHeight)
        .background { Color.clear.titleBarArea() }   // the window moves only by our drag (TitleBarArea)
        .padding(.top, WindowChrome.topInset)
        // Full screen: below the menu bar, on a sheet of blur, as the main window's bar.
        .background(alignment: .bottom) {
            if let reveal {
                MenuBarBackdrop(reveal: reveal, barHeight: WindowChrome.topInset + WindowChrome.toolbarHeight)
            }
        }
        .followsMenuBar(reveal)
        .fadesWhenIdle()
    }

    @ViewBuilder private var panel: some View {
        switch tab {
        case .upNext:
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    if let source = player.source {
                        Text("Playing from \(source)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    UpNextMenu(onGlass: true)
                }
                .padding(.leading, 20)
                .padding(.trailing, 14)
                .padding(.top, 10)
                UpcomingList().padding(.horizontal, 14)   // the window's Up Next list: one list, one behaviour
                AutoplayToggle().padding(.horizontal, 14).padding(.bottom, 14)
            }
        case .lyrics:
            LyricsPanel(extras: extras)
        case .comments:
            CommentsPanel(extras: extras, comments: comments)
        case .related:
            RelatedPanel(extras: extras)
        }
    }
}

/// The cover (16:9 for a video), then title and artist with Like and More, the seek bar, the
/// transport and the volume.
private struct PlayerColumn: View {
    let art: URL?
    let cover: Namespace.ID
    let layout: NowPlayingLayout
    let extras: SongExtras
    let systemColorScheme: ColorScheme
    @Environment(Player.self) private var player
    @Environment(\.page) private var page
    @Environment(\.showsNowPlaying) private var showsNowPlaying

    var body: some View {
        VStack(spacing: layout.stackSpacing) {
            FlippableArtwork(art: art, cover: cover, size: layout.coverSize, extras: extras,
                             systemColorScheme: systemColorScheme)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.current?.title ?? "Nothing playing")
                        .font(.system(size: 22, weight: .bold))
                    // Their page, as in the design: Now Playing steps aside for it.
                    Button(player.current?.artist ?? "", action: goToArtist)
                        .buttonStyle(RowLinkStyle())
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .accessibilityHint("Shows the artist")
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                SaveToPlaylistButton(song: player.current, answersShortcut: true)
                    .buttonStyle(GlyphButtonStyle(size: 36, onGlass: true))
                LikeButton(videoID: player.current?.videoID)
                    .buttonStyle(GlyphButtonStyle(size: 36, onGlass: true))
                MoreMenu(item: player.current)
            }
            .padding(.top, layout.titleTopPadding)
            .frame(width: layout.controlsWidth)
            VStack(spacing: 3) {
                SeekBar(thickness: 6, height: 14)
                HStack {
                    if player.isLive {
                        LiveTag(large: true)
                    } else {
                        Text(timeText(player.position))
                    }
                    Spacer()
                    if !player.isLive {
                        Text("−\(timeText(max(0, player.duration - player.position)))")
                    }
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            .frame(width: layout.controlsWidth)
            .fadesWhenIdle()
            Transport(spacing: layout.transportSpacing)
                .fadesWhenIdle()
            VolumeSlider()
                .tint(.white)
                .frame(width: layout.volumeWidth)
                .fadesWhenIdle()
        }
    }

    private func goToArtist() {
        guard let id = player.current?.artistID else { return }
        showsNowPlaying?.wrappedValue = false
        page?.wrappedValue = .artist(id)
    }
}

/// Now Playing's transport: big Previous, Play/Pause on glass, Next; Shuffle and Repeat at the ends.
private struct Transport: View {
    var spacing: CGFloat = 22
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        HStack(spacing: spacing) {
            Toggle(isOn: $player.isShuffled) {
                Label("Shuffle", systemImage: "shuffle")
                    .font(.system(size: 18))
                    .frame(width: 38, height: 38)
                    .contentShape(.circle)
            }
            .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
            Button(action: player.previous) {
                Label("Previous", systemImage: "backward.fill")
                    .font(.system(size: 26))
                    .frame(width: 48, height: 48)
                    .contentShape(.circle)
            }
            Button(action: player.togglePlay) {
                Label(player.isPlaying ? "Pause" : "Play",
                      systemImage: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 28))
                    .frame(width: 62, height: 62)
                    .contentShape(.circle)
            }
            .glassCircle()
            .contentTransition(.symbolEffect(.replace))
            Button(action: player.next) {
                Label("Next", systemImage: "forward.fill")
                    .font(.system(size: 26))
                    .frame(width: 48, height: 48)
                    .contentShape(.circle)
            }
            Button {
                player.repeatMode = player.repeatMode.next
            } label: {
                Label(player.repeatMode.label, systemImage: player.repeatMode.symbol)
                    .font(.system(size: 18))
                    .frame(width: 38, height: 38)
                    .contentShape(.circle)
            }
            .foregroundStyle(player.repeatMode.isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
            .contentTransition(.symbolEffect(.replace))
            .help(player.repeatMode.label)
            .accessibilityAddTraits(player.repeatMode.isActive ? .isSelected : [])
        }
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
    }
}

/// The song's More menu: copy or share its link.
private struct MoreMenu: View {
    let item: QueueItem?
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account
    @Environment(Downloads.self) private var downloads
    @Environment(\.page) private var page
    @Environment(\.showsNowPlaying) private var showsNowPlaying

    var body: some View {
        Menu {
            if let item, let url = URL(string: "https://music.youtube.com/watch?v=\(item.videoID)") {
                let track = Track(item)
                Button("Start Radio", systemImage: "dot.radiowaves.left.and.right", action: startRadio)
                Divider()
                if account.isSignedIn {
                    Button("Dislike", systemImage: "hand.thumbsdown") {
                        player.next()
                        Task { await account.rate(item.videoID, .dislike) }
                    }
                    AddToPlaylistMenu(tracks: [track])
                }
                let downloaded = downloads.contains(item.videoID)
                Button(downloaded ? "Remove Download" : "Download",
                       systemImage: downloaded ? "trash" : "arrow.down.circle") {
                    if downloaded { downloads.remove(videoID: item.videoID) } else { downloads.download(track) }
                }
                Divider()
                if let artistID = item.artistID {
                    Button("Go to Artist", systemImage: "music.microphone") { open(.artist(artistID)) }
                }
                if let albumID = item.albumID {
                    Button("Go to Album", systemImage: "square.stack") { open(.collection(albumID)) }
                }
                Divider()
                Button("Copy Link", systemImage: "link") { copy(url) }
                ShareLink(item: url) { Text("Share…") }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
                .frame(width: 36, height: 36)
                .contentShape(.circle)
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .glassCircle()
        .opacity(item == nil ? 0.4 : 1)
        .disabled(item == nil)
    }

    private func startRadio() {
        guard let item else { return }
        Task { await player.playRadio(from: item) }
    }

    /// A page, with Now Playing stepping aside for it.
    private func open(_ target: SidebarItem) {
        showsNowPlaying?.wrappedValue = false
        page?.wrappedValue = target
    }

    private func copy(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
}

/// The artwork, blurred and saturated, drifting slowly; a still blur with Reduce Motion.
private struct LivingArtwork: View {
    let url: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Settings › Appearance › Living artwork; off, like Reduce Motion, the blur stands still.
    @AppStorage("livingArtwork") private var living = true

    var body: some View {
        let still = reduceMotion || !living
        GeometryReader { geo in
            // Blurred small, flattened, then scaled up to cover the window: it looks the same as
            // blurring a window-sized picture every frame, for a sliver of the work.
            let base: CGFloat = 120
            let fill = max(geo.size.width, geo.size.height) / base * 1.6
            TimelineView(.animation(paused: still)) { context in
                let t = still ? 0 : context.date.timeIntervalSinceReferenceDate
                ArtworkView(url: url)
                    .frame(width: base, height: base)
                    .blur(radius: 70 / fill)
                    .saturation(1.4)
                    .drawingGroup()
                    .scaleEffect(fill * (1 + 0.05 * sin(t / 9)))
                    .rotationEffect(.degrees(6 * sin(t / 13)))
                    .offset(x: 40 * sin(t / 11), y: 30 * cos(t / 15))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
        .overlay { Color.black.opacity(0.32) }
        // The design's ground, under a cover still loading or a song without one: never the page.
        .background(Color(red: 20 / 255, green: 20 / 255, blue: 22 / 255))
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
