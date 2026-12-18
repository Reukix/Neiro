import SwiftUI
import YTMKit

/// Standard iOS song row with artwork, active equalizer indicator, duration, and full context menu.
struct TrackRowView: View {
    let track: Track
    var index: Int?
    let onPlay: () -> Void
    var onNavigate: ((NavigationRoute) -> Void)?
    var onRemoveFromPlaylist: (() -> Void)?

    @Environment(PlayerEngine.self) private var player
    @Environment(AccountStore.self) private var account
    @Environment(DownloadStore.self) private var downloads
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(ThemeStore.self) private var theme

    private var isCurrent: Bool { player.current?.videoID == track.videoID }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onPlay) {
                HStack(spacing: 12) {
                    if let index {
                        ZStack {
                            if isCurrent {
                                EqualizerBars(isPlaying: player.isPlaying)
                            } else {
                                Text("\(index + 1)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 24)
                    } else {
                        ZStack {
                            ArtworkView(url: track.thumbnails.last?.url ?? track.thumbnails.first?.url, cornerRadius: 6)
                                .frame(width: 48, height: 48)
                            if isCurrent {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(.black.opacity(0.48))
                                    .frame(width: 48, height: 48)
                                EqualizerBars(isPlaying: player.isPlaying)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(track.title)
                                .font(.body.weight(isCurrent ? .semibold : .regular))
                                .foregroundStyle(isCurrent ? theme.accent : .primary)
                                .lineLimit(1)
                            if track.isExplicit {
                                Image(systemName: "e.square.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if downloads.isDownloaded(track.videoID) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(theme.accent)
                    } else if downloads.isDownloading(track.videoID) {
                        ProgressView()
                            .controlSize(.mini)
                    }

                    if let duration = track.duration, duration > 0 {
                        Text(NeiroTheme.formatTime(duration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Menu {
                trackMenuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More Options")
        }
        .contextMenu {
            trackMenuItems
        }
    }

    private var subtitle: String {
        let artists = track.artists.map(\.name).joined(separator: ", ")
        if !artists.isEmpty {
            if let plays = track.plays, !plays.isEmpty {
                return "\(artists) · \(plays)"
            }
            return artists
        }
        return track.note ?? track.album?.name ?? ""
    }

    @ViewBuilder
    private var trackMenuItems: some View {
        Button {
            player.playNext(track)
        } label: {
            Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }

        Button {
            player.addToQueue(track)
        } label: {
            Label("Add to Queue", systemImage: "text.append")
        }

        Button {
            player.startRadio(from: track)
        } label: {
            Label("Start Radio", systemImage: "dot.radiowaves.left.and.right")
        }

        if downloads.isDownloaded(track.videoID) {
            Button(role: .destructive) {
                downloads.removeDownload(track.videoID)
            } label: {
                Label("Remove Download", systemImage: "trash")
            }
        } else if let progress = downloads.activeProgress[track.videoID] {
            Button {
                downloads.cancelDownload(track.videoID)
            } label: {
                Label("Downloading \(Int(progress * 100))% (Cancel)", systemImage: "xmark.circle")
            }
        } else {
            Button {
                downloads.download(track)
            } label: {
                Label("Download Offline", systemImage: "arrow.down.circle")
            }
        }

        if account.isSignedIn {
            Divider()
            Button {
                Task {
                    await account.toggleLike(videoID: track.videoID)
                    player.syncNowPlaying()
                }
            } label: {
                let liked = account.isLiked(track.videoID)
                Label(liked ? "Remove Like" : "Like", systemImage: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
            }

            Button {
                coordinator.playlistPickerTrack = track
            } label: {
                Label("Add to Playlist", systemImage: "text.badge.plus")
            }

            if let onRemoveFromPlaylist {
                Button(role: .destructive, action: onRemoveFromPlaylist) {
                    Label("Remove", systemImage: "trash")
                }
            }
        }

        if let onNavigate {
            if let artist = track.artists.first, let browseID = artist.browseID {
                Divider()
                Button {
                    onNavigate(.artist(browseID: browseID, name: artist.name))
                } label: {
                    Label("Go to Artist", systemImage: "person.circle")
                }
            }
            if let album = track.album, let browseID = album.browseID {
                Button {
                    onNavigate(.collection(browseID: browseID, title: album.name))
                } label: {
                    Label("Go to Album", systemImage: "square.stack")
                }
            }
        }
    }
}
