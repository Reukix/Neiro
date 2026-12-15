import Foundation
import YTMKit

/// A song in the iOS playback queue. Codable so the queue restores across app launches.
struct QueueItem: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let videoID: String
    let title: String
    let artist: String
    let artistID: String?
    let album: String?
    let albumID: String?
    let duration: TimeInterval?
    let artworkURL: URL?
    let smallArtworkURL: URL?
    let isExplicit: Bool

    init(
        id: UUID = UUID(),
        videoID: String,
        title: String,
        artist: String,
        artistID: String? = nil,
        album: String? = nil,
        albumID: String? = nil,
        duration: TimeInterval? = nil,
        artworkURL: URL? = nil,
        smallArtworkURL: URL? = nil,
        isExplicit: Bool = false
    ) {
        self.id = id
        self.videoID = videoID
        self.title = title
        self.artist = artist
        self.artistID = artistID
        self.album = album
        self.albumID = albumID
        self.duration = duration
        self.artworkURL = artworkURL
        self.smallArtworkURL = smallArtworkURL
        self.isExplicit = isExplicit
    }

    init(_ track: Track) {
        let artistName = track.artists.map(\.name).joined(separator: ", ")
        let largest = track.thumbnails.last?.url
        let smallest = track.thumbnails.first?.url ?? largest
        self.init(
            videoID: track.videoID,
            title: track.title,
            artist: artistName.isEmpty ? (track.note ?? "") : artistName,
            artistID: track.artists.first?.browseID,
            album: track.album?.name,
            albumID: track.album?.browseID,
            duration: track.duration,
            artworkURL: Self.highResArtworkURL(from: largest),
            smallArtworkURL: smallest,
            isExplicit: track.isExplicit
        )
    }

    /// Upgrades Google thumbnail sizing parameters (`=w120-h120` → `=w544-h544`) for crisp full-screen art.
    static func highResArtworkURL(from url: URL?) -> URL? {
        guard let url else { return nil }
        let raw = url.absoluteString
        if raw.contains("lh3.googleusercontent.com"),
           let eq = raw.lastIndex(of: "=") {
            let prefix = String(raw[..<eq])
            if let upgraded = URL(string: "\(prefix)=w544-h544-l90-rj") {
                return upgraded
            }
        }
        return url
    }
}

enum RepeatMode: String, CaseIterable, Codable, Sendable {
    case off
    case all
    case one

    var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }

    var systemImage: String {
        switch self {
        case .off, .all: "repeat"
        case .one: "repeat.1"
        }
    }
}
