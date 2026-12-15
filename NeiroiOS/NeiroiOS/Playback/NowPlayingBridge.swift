import Foundation
import MediaPlayer
import UIKit

/// Publishes the active song to iOS Lock Screen & Control Center (`MPNowPlayingInfoCenter`) and wires
/// hardware / Control Center / CarPlay / AirPods media controls (`MPRemoteCommandCenter`).
@MainActor
final class NowPlayingBridge {
    private var artworkTask: Task<Void, Never>?
    private var artworkURL: URL?
    private var cachedArtwork: MPMediaItemArtwork?
    private var handlersInstalled = false

    struct Actions {
        let play: @MainActor () -> Void
        let pause: @MainActor () -> Void
        let toggle: @MainActor () -> Void
        let next: @MainActor () -> Void
        let previous: @MainActor () -> Void
        let seek: @MainActor (TimeInterval) -> Void
        let toggleLike: @MainActor () -> Void
    }

    func installCommands(_ actions: Actions) {
        guard !handlersInstalled else { return }
        handlersInstalled = true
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

    func update(
        item: QueueItem?,
        isPlaying: Bool,
        isLive: Bool,
        position: TimeInterval,
        duration: TimeInterval,
        isLiked: Bool
    ) {
        let center = MPNowPlayingInfoCenter.default()
        guard let item else {
            artworkTask?.cancel()
            artworkURL = nil
            cachedArtwork = nil
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.artist,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
        ]
        if let album = item.album {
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

        if item.artworkURL != artworkURL {
            artworkTask?.cancel()
            artworkURL = item.artworkURL
            cachedArtwork = nil
            guard let url = item.artworkURL else { return }
            artworkTask = Task { [weak self] in
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      let image = UIImage(data: data),
                      !Task.isCancelled else { return }
                let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                guard let self, self.artworkURL == url else { return }
                self.cachedArtwork = artwork
                var current = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                current[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = current
            }
        }
    }
}
