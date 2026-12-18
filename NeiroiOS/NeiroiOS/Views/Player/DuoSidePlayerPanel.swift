import SwiftUI
import YTMKit

/// Optional persistent right-hand Now Playing & Live Synced Lyrics panel tailored for unfolded
/// iPhone Duo (`951×669 pt`) and iPad so users can browse feeds while following real-time lyrics.
struct DuoSidePlayerPanel: View {
    private enum Tab: String, CaseIterable {
        case lyrics
        case queue
    }

    @Environment(PlayerEngine.self) private var player
    @Environment(LyricsStore.self) private var lyrics
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(ThemeStore.self) private var theme

    @State private var selectedTab: Tab = .lyrics

    var body: some View {
        if let song = player.current {
            VStack(spacing: 0) {
                // Header with artwork, title, fullscreen expand, and collapse drawer button
                HStack(spacing: 10) {
                    Button {
                        coordinator.showNowPlaying = true
                    } label: {
                        HStack(spacing: 10) {
                            ArtworkView(url: song.smallArtworkURL ?? song.artworkURL, cornerRadius: 8, pixelSize: 256)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(song.artist)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.72))
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    Button {
                        coordinator.showNowPlaying = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 28, height: 28)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            coordinator.showDuoSidePanel = false
                        }
                    } label: {
                        Image(systemName: "sidebar.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 28, height: 28)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

                // Compact transport row
                HStack(spacing: 28) {
                    Button { player.previous() } label: {
                        Image(systemName: "backward.fill").font(.body)
                    }
                    .buttonStyle(.plain)

                    Button { player.togglePlayPause() } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 36))
                    }
                    .buttonStyle(.plain)

                    Button { player.next() } label: {
                        Image(systemName: "forward.fill").font(.body)
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(.white)
                .padding(.bottom, 10)

                // Lyrics / Queue switcher pill
                HStack(spacing: 4) {
                    pillButton(title: String(localized: "Lyrics"), icon: "quote.bubble", tab: .lyrics)
                    pillButton(title: String(localized: "Up Next"), icon: "list.bullet", tab: .queue)
                }
                .padding(3)
                .background(.white.opacity(0.12), in: Capsule())
                .padding(.bottom, 8)

                Group {
                    switch selectedTab {
                    case .lyrics:
                        LyricsView()
                    case .queue:
                        QueueSheetView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .foregroundStyle(.white)
            .background {
                AmbientArtworkBackdrop(
                    artworkURL: song.artworkURL,
                    isPlaying: player.isPlaying,
                    topCornerRadius: 22
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.24), radius: 18, y: 6)
            .environment(\.colorScheme, .dark)
        }
    }

    private func pillButton(title: String, icon: String, tab: Tab) -> some View {
        let active = selectedTab == tab
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                selectedTab = tab
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? theme.onAccent : .white.opacity(0.84))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(active ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.clear), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
