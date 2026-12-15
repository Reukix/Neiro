import Foundation
import YTMKit

/// A song in the downloads index: what to show and tag it with, and where its file is.
struct DownloadedSong: Codable, Hashable, Sendable {
    let videoID: String
    var title: String
    var artist: String
    var album: String?
    /// The cover as the list gave it; the file gets a 1200 px copy.
    var artworkURL: URL?
    /// Seconds.
    var duration: Double?
    /// Nil until it has downloaded.
    var file: URL?
    /// Bytes on disk.
    var size: Int64?
    /// As YouTube gave it, so the song plays offline at the same level as online.
    var loudnessDb: Double?
}

extension DownloadedSong {
    init(_ track: Track) {
        self.init(videoID: track.videoID, title: track.title,
                  artist: track.artists.map(\.name).joined(separator: ", "), album: track.album?.name,
                  artworkURL: track.thumbnails.url(atLeast: 120), duration: track.duration)
    }
}
