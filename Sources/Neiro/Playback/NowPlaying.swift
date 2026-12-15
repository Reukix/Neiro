import AppKit
import MediaPlayer

/// Media keys, Control Center and the lock screen: `MPRemoteCommandCenter` in, `MPNowPlayingInfoCenter` out.
extension Player {
    /// Big enough for Control Center and notch apps, small enough to keep in memory.
    static let nowPlayingArtPixels = 600
    /// The current song's cover as Now Playing has it, and the song whose cover is on its way.
    private static var nowPlayingArt: (videoID: String, art: MPMediaItemArtwork)?
    private static var fetchingArtFor: String?

    func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Player) -> Void) {
            command.addTarget { [weak self] _ in
                Task { @MainActor in self.map(action) }
                return .success
            }
        }
        on(center.togglePlayPauseCommand) { $0.togglePlay() }
        on(center.playCommand) { if !$0.isPlaying { $0.togglePlay() } }
        on(center.pauseCommand) { if $0.isPlaying { $0.togglePlay() } }
        on(center.nextTrackCommand) { $0.next() }
        on(center.previousTrackCommand) { $0.previous() }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let time = event.positionTime
            Task { @MainActor in self?.seek(to: time) }
            return .success
        }
    }

    func publishNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        guard let item = current else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(sound.speed) : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(sound.speed),
            MPNowPlayingInfoPropertyIsLiveStream: isLive   // Control Center shows it live, not a length
        ]
        if let album = item.album { info[MPMediaItemPropertyAlbumTitle] = album }
        if let cover = Self.nowPlayingArt, cover.videoID == item.videoID {
            info[MPMediaItemPropertyArtwork] = cover.art
        } else {
            fetchNowPlayingArt(for: item)
        }
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }

    /// Fetches the song's cover, then publishes again: notch apps and Control Center re-read Now Playing
    /// when it changes, and show the cover instead of the app's icon.
    private func fetchNowPlayingArt(for item: QueueItem) {
        let id = item.videoID
        // Once per song: a cover that failed isn't asked for again on every seek or pause.
        guard Self.fetchingArtFor != id, let url = item.artworkURL else { return }
        Self.fetchingArtFor = id
        Task { [weak self] in
            // A video's big picture (maxresdefault) is often missing; its small one always exists.
            let pixels = Self.nowPlayingArtPixels
            var image = await url.artwork(size: pixels).coverImage(maxPixels: pixels)
            if image == nil { image = await url.unboxed.coverImage(maxPixels: pixels) }
            guard let image else { return devLog("now playing: no cover from \(url.host() ?? "?")") }
            guard let self, self.current?.videoID == id else { return }
            Self.nowPlayingArt = (id, Self.nowPlayingArtwork(image))
            self.publishNowPlaying()
        }
    }

    /// Nonisolated with a `@Sendable` handler: MediaPlayer asks for the image off the main thread, and a
    /// handler made on the main actor would trap there (FB15145734).
    nonisolated static func nowPlayingArtwork(_ image: CGImage) -> MPMediaItemArtwork {
        let size = CGSize(width: image.width, height: image.height)
        return MPMediaItemArtwork(boundsSize: size) { @Sendable _ in NSImage(cgImage: image, size: size) }
    }
}
