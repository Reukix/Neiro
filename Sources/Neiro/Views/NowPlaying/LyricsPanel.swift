import SwiftUI
import YTMKit

/// Now Playing's Lyrics tab: the song's lyrics large on the dark wash, as in the design, with their
/// source small under them. Timed lyrics follow the song; plain ones just scroll. Settings › Lyrics
/// picks the source and the size.
struct LyricsPanel: View {
    let extras: SongExtras
    /// The mini player's: lines 2/3 the size, closer to the edges, one quiet line when there are none.
    var compact = false
    @Environment(Player.self) private var player
    @AppStorage("lyricsSource") private var source = LyricsPreference.automatic
    @AppStorage("lyricsTextSize") private var textSize = LyricsTextSize.medium
    @AppStorage("showLyricsTranslation") private var showsTranslation = true
    @AppStorage(MenuBarDisplayMode.prefersTranslationKey) private var menuBarPrefersTranslation = false

    var body: some View {
        let videoID = player.current?.videoID
        let offset = extras.lyricsOffset(for: videoID)
        let loadKey = "\(videoID ?? "")|\(source.rawValue)|\(showsTranslation || menuBarPrefersTranslation)|\(extras.cacheGeneration)"
        let scale: CGFloat = compact ? 16.0 / 24 : 1
        let inset: CGFloat = compact ? 8 : 24
        Group {
            switch extras.lyrics(for: videoID) {
            case .success(let lyrics?)? where lyrics.isSynced:
                // The position is read here, so the lines redraw when the current one changes,
                // not on each of Player's 0.1 s ticks.
                SyncedLyrics(lyrics: lyrics, current: lyrics.line(at: player.position + offset),
                             textSize: textSize, scale: scale, inset: inset, offset: offset)
                    .id(videoID)
                    .overlay(alignment: .bottomTrailing) {
                        if !compact {
                            HStack(spacing: 6) {
                                LyricsSourcePill(source: $source)
                                LyricsOffsetPill(extras: extras, videoID: videoID, offset: offset)
                            }
                            .padding(14)
                        }
                    }
            case .success(let lyrics?)?:
                PlainLyrics(lyrics: lyrics, textSize: textSize, scale: scale, inset: inset)
                    .overlay(alignment: .bottomTrailing) {
                        if !compact {
                            LyricsSourcePill(source: $source)
                                .padding(14)
                        }
                    }
            case .failure(let error)?:
                unavailable("Couldn't load the lyrics", systemImage: "wifi.exclamationmark",
                            description: Text(error.localizedDescription))
            case nil where videoID != nil:
                ProgressView()
            default:
                unavailable("No lyrics for this song", systemImage: "quote.bubble",
                            description: Text(source == .youTubeMusic
                                              ? "YouTube Music doesn't have them yet."
                                              : "None of the lyrics sources have them yet."))
                    .overlay(alignment: .bottomTrailing) {
                        if !compact, videoID != nil {
                            LyricsSourcePill(source: $source)
                                .padding(14)
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: loadKey) { await load() }
    }

    /// Why there are no lyrics: large in Now Playing, its title alone in the mini player.
    @ViewBuilder
    private func unavailable(_ title: LocalizedStringKey, systemImage: String, description: Text) -> some View {
        if compact {
            Text(title).font(.callout).foregroundStyle(.secondary)
        } else {
            ContentUnavailableView(title, systemImage: systemImage, description: description)
        }
    }

    private func load() async {
        await extras.loadLyrics(
            for: player.current,
            preferring: source,
            preferTranslation: showsTranslation || menuBarPrefersTranslation
        )
    }
}

private struct LyricsOffsetPill: View {
    let extras: SongExtras
    let videoID: String?
    let offset: Double
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                extras.adjustLyricsOffset(by: -LyricsOffsetStore.step, for: videoID)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help("Delay lyrics by 0.5 s")
            .accessibilityLabel("Delay lyrics by 0.5 s")

            Button {
                extras.resetLyricsOffset(for: videoID)
            } label: {
                Text(LyricsOffsetStore.formatted(offset))
                    .font(.system(size: 11, weight: offset == 0 ? .medium : .semibold).monospacedDigit())
                    .frame(minWidth: 40)
            }
            .buttonStyle(.plain)
            .disabled(offset == 0)
            .help("Reset lyrics timing")
            .accessibilityLabel("Reset lyrics timing")

            Button {
                extras.adjustLyricsOffset(by: LyricsOffsetStore.step, for: videoID)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help("Advance lyrics by 0.5 s")
            .accessibilityLabel("Advance lyrics by 0.5 s")
        }
        .foregroundStyle(.white.opacity(hovering || offset != 0 ? 0.92 : 0.65))
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.black.opacity(hovering || offset != 0 ? 0.42 : 0.24), in: .capsule)
        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

private struct LyricsSourcePill: View {
    @Binding var source: LyricsPreference
    @State private var hovering = false

    var body: some View {
        Menu {
            Picker("Lyrics source", selection: $source) {
                ForEach(LyricsPreference.allCases, id: \.self) { option in
                    Text(option.localizedTitle).tag(option)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 4) {
                Text(source.localizedTitle)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .opacity(0.75)
            }
            .foregroundStyle(.white.opacity(hovering ? 0.92 : 0.65))
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(.black.opacity(hovering ? 0.42 : 0.24), in: .capsule)
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .help("Lyrics source")
        .accessibilityLabel("Lyrics source")
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
