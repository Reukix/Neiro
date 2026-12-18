import Foundation
import MediaPlayer
import UIKit

/// Publishes the active song to iOS Lock Screen & Control Center (`MPNowPlayingInfoCenter`) and wires
/// hardware / Control Center / CarPlay / AirPods media controls (`MPRemoteCommandCenter`).
@MainActor
final class NowPlayingBridge {
    private var artworkTask: Task<Void, Never>?
    private var artworkURL: URL?
    private var inFlightArtworkURL: URL?
    private var cachedArtwork: MPMediaItemArtwork?
    private var handlersInstalled = false

    struct Actions: Sendable {
        let play: @MainActor @Sendable () -> Void
        let pause: @MainActor @Sendable () -> Void
        let toggle: @MainActor @Sendable () -> Void
        let next: @MainActor @Sendable () -> Void
        let previous: @MainActor @Sendable () -> Void
        let seek: @MainActor @Sendable (TimeInterval) -> Void
        let toggleLike: @MainActor @Sendable () -> Void
    }

    func installCommands(_ actions: Actions) {
        guard !handlersInstalled else { return }
        handlersInstalled = true
        Self.installRemoteTargets(actions)
    }

    /// Installed from a `nonisolated` context so MediaPlayer's internal queues never hit Swift 6
    /// `@MainActor` runtime executor assertions on callback entry.
    nonisolated private static func installRemoteTargets(_ actions: Actions) {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { _ in
            Task { @MainActor in actions.play() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { _ in
            Task { @MainActor in actions.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { _ in
            Task { @MainActor in actions.toggle() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { _ in
            Task { @MainActor in actions.next() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { _ in
            Task { @MainActor in actions.previous() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = positionEvent.positionTime
            Task { @MainActor in actions.seek(target) }
            return .success
        }

        center.likeCommand.isEnabled = true
        center.likeCommand.addTarget { _ in
            Task { @MainActor in actions.toggleLike() }
            return .success
        }
    }

    /// `MPMediaItemArtwork`'s requestHandler is called on MediaPlayer's background `accessQueue`,
    /// so it MUST be created from a `nonisolated` function without `@MainActor` isolation.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    func update(
        item: QueueItem?,
        isPlaying: Bool,
        isLive: Bool,
        position: TimeInterval,
        duration: TimeInterval,
        playbackSpeed: Float = 1.0,
        isLiked: Bool,
        artistOverride: String? = nil
    ) {
        let center = MPNowPlayingInfoCenter.default()
        guard let item else {
            artworkTask?.cancel()
            artworkURL = nil
            inFlightArtworkURL = nil
            cachedArtwork = nil
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: artistOverride ?? item.artist,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackSpeed) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(playbackSpeed),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
        ]
        if artistOverride != nil {
            if !item.artist.isEmpty {
                info[MPMediaItemPropertyAlbumTitle] = item.album.map { "\(item.artist) — \($0)" } ?? item.artist
            } else if let album = item.album {
                info[MPMediaItemPropertyAlbumTitle] = album
            }
        } else if let album = item.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if duration > 0 && !isLive {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if item.artworkURL == artworkURL, let cachedArtwork {
            info[MPMediaItemPropertyArtwork] = cachedArtwork
        }
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
        MPRemoteCommandCenter.shared().likeCommand.isActive = isLiked

        let targetURL = item.artworkURL
        if targetURL != artworkURL {
            cachedArtwork = nil
            if targetURL != inFlightArtworkURL {
                artworkTask?.cancel()
                inFlightArtworkURL = targetURL
                guard let url = targetURL else {
                    artworkURL = nil
                    return
                }
                artworkTask = Task { [weak self] in
                    defer {
                        if let self, self.inFlightArtworkURL == url {
                            self.inFlightArtworkURL = nil
                        }
                    }
                    // Use 1080px so offline downloaded tracks hit the same disk cache entry warmed by DownloadStore.
                    guard let image = await ArtworkImageCache.shared.image(for: url, pixels: 1080),
                          !Task.isCancelled else { return }
                    let artwork = Self.makeArtwork(image)
                    guard let self, self.inFlightArtworkURL == url else { return }
                    self.artworkURL = url
                    self.cachedArtwork = artwork
                    var current = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                    current[MPMediaItemPropertyArtwork] = artwork
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = current
                }
            }
        }
    }
}
