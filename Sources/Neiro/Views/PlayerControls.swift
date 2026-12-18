import SwiftUI
import YTMKit

/// Shuffle, Previous, Play/Pause, Next, Repeat. Each place sets how its toggles look.
struct TransportButtons: View {
    /// Play as a filled accent circle, as the floating bar and the sidebar card have it.
    var prominentPlay = false
    /// Narrow toolbar: Previous, Play/Pause, Next only (Shuffle and Repeat move into More).
    var compact = false
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        if !compact {
            Toggle("Shuffle", systemImage: "shuffle", isOn: $player.isShuffled)
        }
        Button("Previous", systemImage: "backward.fill", action: player.previous)
        if prominentPlay {
            playButton.buttonStyle(ProminentPlayStyle())
        } else {
            playButton.imageScale(.large)
        }
        Button("Next", systemImage: "forward.fill", action: player.next)
        if !compact {
            Button(player.repeatMode.label, systemImage: player.repeatMode.symbol) {
                player.repeatMode = player.repeatMode.next
            }
            .foregroundStyle(player.repeatMode.isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .contentTransition(.symbolEffect(.replace))
            .help(player.repeatMode.label)
            .accessibilityAddTraits(player.repeatMode.isActive ? .isSelected : [])
        }
    }

    private var playButton: some View {
        Button(player.isPlaying ? "Pause" : "Play",
               systemImage: player.isPlaying ? "pause.fill" : "play.fill",
               action: player.togglePlay)
    }
}

/// The song now playing, as in Music: cover, title and artist, Save to Playlist and Like, and a thin progress line
/// along the bottom. Under the pointer the artist line turns into the scrubber, with the times either
/// side (SongScrubber); with VoiceOver or Switch Control on, it stays. A live stream has no scrubber: a red
/// dot before the artist, and the line sits full. Clicking the song opens Now Playing.
struct NowPlayingLCD: View {
    /// Where the cover flies to and from Now Playing's.
    let cover: Namespace.ID
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account
    @Environment(\.showsNowPlaying) private var showsNowPlaying
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var hovering = false
    @State private var scrubbing = false

    var body: some View {
        let showsScrubber = player.current != nil && player.duration > 0 && !player.isLive
            && (hovering || scrubbing || voiceOver || switchControl)
        let showsLive = player.isLive && player.fade == nil && player.lastError == nil
        HStack(spacing: 8) {
            Button(action: open) {
                FlyingCover(cover: cover, cornerRadius: 9)   // concentric with the surface: 14 − the 5 pt inset
                    .frame(width: 34, height: 34)
                    .contentShape(.rect(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Now Playing")
            Button(action: open) {
                VStack(spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                    HStack(spacing: 5) {
                        if showsLive { LiveDot() }
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(player.fade == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                    }
                    .opacity(showsScrubber ? 0 : 1)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showsLive ? "\(title), \(subtitle), Live" : "\(title), \(subtitle)")
            .accessibilityHint("Opens Now Playing")
            .overlay(alignment: .bottom) {   // over the artist line, and outside the button, so it takes the clicks
                if showsScrubber {
                    SongScrubber(isDragging: $scrubbing)
                        .frame(height: 14)
                        .transition(.opacity)
                }
            }
            if account.isSignedIn {
                SaveToPlaylistButton(song: player.current, answersShortcut: showsNowPlaying?.wrappedValue != true)
                    .buttonStyle(.borderless)
                    .frame(width: 28, height: 28)
            }
            LikeButton(videoID: player.current?.videoID)
                .buttonStyle(.borderless)
                .frame(width: 28, height: 28)
        }
        .padding(.horizontal, 5)
        .frame(minWidth: 220, maxWidth: 400)
        .frame(height: 44)
        .overlay(alignment: .bottom) {
            SeekBar(thickness: 2, height: 9)
                .padding(.leading, 47)
                .padding(.trailing, account.isSignedIn ? 77 : 41)   // up to the + (signed in) or Like
                .allowsHitTesting(false)   // the scrubber is the handle; this only shows the way
                .accessibilityHidden(true)
                .opacity(showsScrubber ? 0 : 1)
        }
        .modifier(PlayerSurface(cornerRadius: 14))
        .contextMenu {
            if let song = player.current {
                SongMenu(track: Track(song), showsPlayNext: false, showsAddToQueue: false)
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: showsScrubber)
        .help(player.lastError ?? "")
    }

    private func open() {
        showsNowPlaying?.wrappedValue = true
    }

    private var title: String {
        guard let current = player.current else { return MainWindow.title }
        if let fade = player.fade, player.queue.indices.contains(fade.to), player.index != fade.to {
            return "\(current.title)  →  \(player.queue[fade.to].title)"
        }
        return current.title
    }

    private var subtitle: String {
        if let error = player.lastError { return error }
        if let fade = player.fade { return fade.length < 1 ? "Quick fade" : "Crossfading" }
        return player.current?.artist ?? "Nothing playing"
    }
}

/// The group after the song (the toolbar's, the sidebar card's): Lyrics, Up Next, Mini Player,
/// AirPlay, Volume; in a narrow toolbar, Shuffle, Repeat, Lyrics and Mini Player move into More.
struct PlayerExtras: View {
    @Binding var showsUpNext: Bool
    var compact = false
    @Environment(Player.self) private var player

    var body: some View {
        if !compact { LyricsButton() }
        UpNextToggle(showsUpNext: $showsUpNext)
        if !compact { MiniPlayerButton() }
        AirPlayButton()
        VolumeButton()
        if compact { compactMoreMenu }
    }

    @ViewBuilder private var compactMoreMenu: some View {
        @Bindable var player = player
        Menu {
            Group {
                Toggle("Shuffle", systemImage: "shuffle", isOn: $player.isShuffled)
                Menu("Repeat", systemImage: player.repeatMode.symbol) {
                    Picker("Repeat", selection: $player.repeatMode) {
                        Text("Off").tag(RepeatMode.off)
                        Text("All").tag(RepeatMode.all)
                        Text("One").tag(RepeatMode.one)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Divider()
                LyricsButton()
                MiniPlayerButton()
            }
            .labelStyle(.titleAndIcon)
            .toggleStyle(.automatic)
        } label: {
            Label("More", systemImage: "ellipsis")
                .foregroundStyle(player.isShuffled || player.repeatMode.isActive
                                 ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .help("Shuffle, Repeat, Lyrics, Mini Player")
    }
}

/// Opens Now Playing on its Lyrics.
struct LyricsButton: View {
    @Environment(\.showsNowPlaying) private var showsNowPlaying
    @AppStorage("nowPlayingTab") private var tab = NowPlayingTab.upNext
    @AppStorage("nowPlayingShowsPanel") private var showsPanel = true

    var body: some View {
        Button("Lyrics", systemImage: "quote.bubble", action: open)
    }

    private func open() {
        tab = .lyrics
        showsPanel = true   // collapsed by clicking its tab, it opens again
        showsNowPlaying?.wrappedValue = true
    }
}

/// Shows or hides the Up Next panel (⌥⌘U).
struct UpNextToggle: View {
    @Binding var showsUpNext: Bool

    var body: some View {
        Toggle("Up Next", systemImage: "text.alignleft", isOn: $showsUpNext)
            .keyboardShortcut("u", modifiers: [.command, .option])
    }
}

/// The speaker, filling with the volume; click it for the slider.
struct VolumeButton: View {
    @Environment(Player.self) private var player
    @State private var showsVolume = false

    var body: some View {
        Button(action: toggle) {
            Label {
                Text("Volume")
            } icon: {
                Image(systemName: "speaker.wave.3.fill", variableValue: Double(player.volume))
            }
        }
        .popover(isPresented: $showsVolume, arrowEdge: .bottom) {
            VolumeSlider().padding(14).frame(width: 220)
        }
    }

    private func toggle() { showsVolume.toggle() }
}

/// Quiet to loud, with a speaker at each end.
struct VolumeSlider: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").font(.caption).accessibilityHidden(true)
            Slider(value: $player.volume, in: 0...1) { Text("Volume") }
                .labelsHidden()
            Image(systemName: "speaker.wave.3.fill").font(.caption).accessibilityHidden(true)
        }
        .foregroundStyle(.secondary)
    }
}

/// Thumbs up: likes the song on YouTube Music, or takes the like back. Off while signed out.
struct LikeButton: View {
    let videoID: String?
    @Environment(Account.self) private var account

    var body: some View {
        let liked = videoID.map(account.likedIDs.contains) ?? false
        Button(liked ? "Remove from Liked Songs" : "Like",
               systemImage: liked ? "hand.thumbsup.fill" : "hand.thumbsup") {
            guard let videoID else { return }
            Task { await account.setLiked(!liked, videoID: videoID) }
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(liked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .contentTransition(.symbolEffect(.replace))
        .disabled(videoID == nil || !account.isSignedIn)
    }
}

/// The playback position as a thin line; click or drag along it to seek, where you let go. Full, and
/// still, for a live stream.
struct SeekBar: View {
    var thickness: CGFloat = 4
    /// The strip you can click or drag in; the line is centred in it.
    var height: CGFloat?
    @Environment(Player.self) private var player

    var body: some View {
        GeometryReader { geo in
            let fraction = player.isLive ? 1 : player.duration > 0 ? min(1, player.position / player.duration) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(.primary).frame(width: geo.size.width * fraction)
            }
            .frame(height: thickness)
            .frame(maxHeight: .infinity)
        }
        .overlay {   // a drag on it never moves the window instead
            if !player.isLive { ScrubberMouse(onEnd: seek) }
        }
        .frame(height: height ?? thickness + 8)
        .playbackPositionAccessibility(player)
    }

    private func seek(to fraction: Double) {
        if player.duration > 0 { player.seek(to: player.duration * fraction) }
    }
}

extension View {
    /// One "Playback position" element for VoiceOver, adjustable 10 s at a time.
    func playbackPositionAccessibility(_ player: Player) -> some View {
        accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue(player.isLive ? String(localized: "Live")
                                              : "\(timeText(player.position)) of \(timeText(player.duration))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.seek(to: min(player.duration, player.position + 10))
                case .decrement: player.seek(to: max(0, player.position - 10))
                @unknown default: break
                }
            }
    }
}

/// "1:23" for a number of seconds, "7:15:00" past an hour (DJ sets).
func timeText(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
    return Duration.seconds(Int(seconds)).formatted(.time(pattern: pattern))
}

/// Album art, or a neutral tile while it loads.
struct ArtworkView: View {
    let url: URL?
    /// Shown while `url` loads or if it fails: the size YouTube gave, when `url` asks for a bigger one.
    var fallback: URL?
    /// Kept here once loaded: `Covers` may let it go.
    @State private var loaded: (url: URL, image: CGImage)?

    var body: some View {
        let source = url?.unboxed
        // A cover already decoded shows at once, without a frame of placeholder.
        let image = source.flatMap { loaded?.url == $0 ? loaded?.image : Covers.cached($0) }
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else if let fallback {   // loading, or there's no bigger one: the size YouTube gave, likely cached
                ArtworkView(url: fallback)
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .task(id: source) { await load(source) }
        .accessibilityHidden(true)
    }

    private func load(_ source: URL?) async {
        guard let source, let image = await Covers.image(for: source) else { return }
        loaded = (source, image)
    }
}
