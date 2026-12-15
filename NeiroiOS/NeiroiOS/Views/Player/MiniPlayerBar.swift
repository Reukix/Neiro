import SwiftUI

/// Compact frosted floating player bar anchored above the iOS tab bar on iOS 18–26.0.
struct MiniPlayerBar: View {
    let onOpen: () -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme

    var body: some View {
        if let song = player.current {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ArtworkView(url: song.smallArtworkURL ?? song.artworkURL, cornerRadius: 8)
                        .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(song.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if player.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 34, height: 34)
                    } else {
                        Button {
                            player.togglePlayPause()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .frame(width: 34, height: 34)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    }

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.body)
                            .frame(width: 32, height: 34)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next Track")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                // Isolated 2pt progress bar so 5 Hz position updates never re-diff the whole mini player.
                MiniPlayerProgressBar()
                    .frame(height: 2)
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onTapGesture(perform: onOpen)
        }
    }
}

private struct MiniPlayerProgressBar: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme

    var body: some View {
        GeometryReader { geo in
            let progress = player.duration > 0 ? min(max(player.position / player.duration, 0), 1) : 0
            ZStack(alignment: .leading) {
                Rectangle().fill(.primary.opacity(0.08))
                Rectangle()
                    .fill(theme.accent)
                    .frame(width: geo.size.width * progress)
            }
        }
    }
}

/// Native iOS 26/27 Liquid Glass `tabViewBottomAccessory` mini-player that morphs cleanly between
/// `.expanded` and `.inline` (minimized on scroll) placements like Apple Music.
@available(iOS 26.1, *)
struct GlassMiniPlayerAccessory: View {
    let onOpen: () -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        if let song = player.current {
            let isInline = placement == .inline
            HStack(spacing: isInline ? 8 : 10) {
                ArtworkView(url: song.smallArtworkURL ?? song.artworkURL, cornerRadius: isInline ? 6 : 8)
                    .frame(width: isInline ? 28 : 36, height: isInline ? 28 : 36)

                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title)
                        .font(isInline ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !isInline && !song.artist.isEmpty {
                        Text(song.artist)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if player.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 28, height: 28)
                } else {
                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(isInline ? .subheadline : .body)
                            .frame(width: 30, height: 30)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                }

                if !isInline {
                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.subheadline)
                            .frame(width: 28, height: 30)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next Track")
                }
            }
            .padding(.horizontal, isInline ? 10 : 14)
            .contentShape(.rect)
            .onTapGesture(perform: onOpen)
        }
    }
}

