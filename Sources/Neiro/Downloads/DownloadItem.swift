import Foundation
import YTMKit

/// A row of Library › Downloads: a song downloaded on its own, or an album or playlist downloaded
/// whole (its songs, in order).
struct DownloadItem: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable {
        case song, album, playlist
    }

    /// The song's video id, or the album's (`MPREb_…`) or playlist's (`VL…`) browse id.
    let id: String
    let kind: Kind
    var title: String
    /// The artist, or the playlist's owner; may be empty.
    var subtitle: String
    var artworkURL: URL?
    var videoIDs: [String]

    /// "Album · Marsh · 11 songs", "Playlist · 24 songs", "Song · Ólafur Arnalds".
    var summary: String {
        let count = videoIDs.count == 1
            ? String(localized: "1 song")
            : String(localized: "\(videoIDs.count) songs")
        let parts = switch kind {
        case .song: [String(localized: "Song"), subtitle]
        case .album: [String(localized: "Album"), subtitle, count]
        case .playlist: [String(localized: "Playlist"), subtitle, count]
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Its card in Recently played.
    var card: ShelfItem {
        let art = artworkURL.map { [Thumbnail(url: $0, width: 544, height: 544)] } ?? []
        let by = [subtitle].filter { !$0.isEmpty }
        return switch kind {
        case .song:
            .track(Track(videoID: id, title: title, artists: by.map { BrowseLink(name: $0, browseID: nil) },
                         album: nil, duration: nil, thumbnails: art, isExplicit: false))
        case .album:
            .album(AlbumCard(browseID: id, title: title, subtitle: (["Album"] + by).joined(separator: " • "),
                             artists: [], thumbnails: art, isExplicit: false))
        case .playlist:
            .playlist(PlaylistCard(browseID: id, title: title, subtitle: (["Playlist"] + by).joined(separator: " • "),
                                   thumbnails: art))
        }
    }
}
