import Foundation

public struct Thumbnail: Sendable, Hashable, Codable {
    public let url: URL
    public let width: Int
    public let height: Int

    public init(url: URL, width: Int, height: Int) {
        self.url = url
        self.width = width
        self.height = height
    }
}

/// A name that opens a page: an artist, an album, a channel. `browseID` is what `browse`
/// takes; nil where YouTube Music doesn't link the name.
public struct BrowseLink: Sendable, Hashable, Codable {
    public let name: String
    public let browseID: String?

    public init(name: String, browseID: String?) {
        self.name = name
        self.browseID = browseID
    }
}

/// Anything that plays: a song, a music video, a podcast episode.
public struct Track: Sendable, Hashable, Identifiable, Codable {
    public var id: String { videoID }
    public let videoID: String
    public let title: String
    public var artists: [BrowseLink]
    public let album: BrowseLink?
    /// Seconds; nil where the list doesn't show it (home's song rows, cards).
    public let duration: TimeInterval?
    /// Smallest first, as YouTube lists them.
    public let thumbnails: [Thumbnail]
    public let isExplicit: Bool
    /// A music video or an upload, with a 16:9 picture; songs ("Art Tracks") have square album art.
    public var isVideo = false
    /// Its entry in the playlist it was listed in (`playlistSetVideoId`): what moving or removing that one
    /// takes, a playlist being able to hold a song twice. Nil anywhere else.
    public var setVideoID: String?
    /// What a card shows under it in place of who it's by: a podcast episode's "11K views • Nov 26".
    public var note: String?
    /// Formatted play count shown on album/artist rows (e.g. "2.7B plays"), when present.
    public var plays: String?

    public init(videoID: String, title: String, artists: [BrowseLink], album: BrowseLink?, duration: TimeInterval?,
                thumbnails: [Thumbnail], isExplicit: Bool, isVideo: Bool = false) {
        self.videoID = videoID
        self.title = title
        self.artists = artists
        self.album = album
        self.duration = duration
        self.thumbnails = thumbnails
        self.isExplicit = isExplicit
        self.isVideo = isVideo
    }
}

public struct AlbumCard: Sendable, Hashable, Codable {
    public let browseID: String
    public let title: String
    /// As shown under the title ("Album • Queen • 1975", "Single • 2025").
    public let subtitle: String
    public let artists: [BrowseLink]
    public let thumbnails: [Thumbnail]
    public let isExplicit: Bool

    public init(browseID: String, title: String, subtitle: String, artists: [BrowseLink], thumbnails: [Thumbnail],
                isExplicit: Bool) {
        self.browseID = browseID
        self.title = title
        self.subtitle = subtitle
        self.artists = artists
        self.thumbnails = thumbnails
        self.isExplicit = isExplicit
    }
}

/// A playlist, a mix, or a podcast show (whose page lists its episodes).
public struct PlaylistCard: Sendable, Hashable, Codable {
    /// `VL…` for playlists, `MPSP…` for podcast shows.
    public let browseID: String
    public let title: String
    public let subtitle: String
    public let thumbnails: [Thumbnail]
    /// The account's own, so songs can be added to it: its card's menu offers Edit playlist. Only the
    /// library's Playlists page says; false everywhere else.
    public var isEditable = false

    public init(browseID: String, title: String, subtitle: String, thumbnails: [Thumbnail], isEditable: Bool = false) {
        self.browseID = browseID
        self.title = title
        self.subtitle = subtitle
        self.thumbnails = thumbnails
        self.isEditable = isEditable
    }
}

/// An artist, or a user's channel ("Profile").
public struct ArtistCard: Sendable, Hashable, Codable {
    public let browseID: String
    public let name: String
    public let subtitle: String
    public let thumbnails: [Thumbnail]

    public init(browseID: String, name: String, subtitle: String, thumbnails: [Thumbnail]) {
        self.browseID = browseID
        self.name = name
        self.subtitle = subtitle
        self.thumbnails = thumbnails
    }
}

/// A button that opens a browse page: Explore's New releases and Charts, a mood, a genre.
public struct BrowseButton: Sendable, Hashable, Codable {
    public let title: String
    /// What `browse(_:params:)` takes.
    public let browseID: String
    public let params: String?
    /// A mood's or genre's colour, 0xAARRGGBB; nil on Explore's own buttons.
    public let color: UInt32?
    /// YouTube Music's name for the button's icon ("TRENDING_UP"); nil on moods and genres.
    public let icon: String?
}

public enum ShelfItem: Sendable, Hashable, Codable {
    case track(Track)
    case album(AlbumCard)
    case playlist(PlaylistCard)
    case artist(ArtistCard)
    case button(BrowseButton)
}

public struct Shelf: Sendable, Hashable, Identifiable {
    /// Given when the page is read, so two alike shelves stay two.
    public let id = UUID()
    /// Nil for search's flat result list, which YouTube Music shows without a heading.
    public let title: String?
    public let items: [ShelfItem]
    /// Where its See all leads, when YouTube Music gives it one: an artist's Videos, every one of them
    /// as a playlist (`VL…`), or a page to `browse(_:params:)`.
    public let seeAll: SeeAll?

    public init(title: String?, items: [ShelfItem], seeAll: SeeAll? = nil) {
        self.title = title
        self.items = items
        self.seeAll = seeAll
    }
}

/// The page a shelf's See all opens.
public struct SeeAll: Sendable, Hashable {
    public let browseID: String
    public let params: String?
}

/// One of Home's mood chips ("Energize", "Relax"): `home(chip:)` loads the feed for it.
public struct MoodChip: Sendable, Hashable {
    public let title: String
    public let params: String
}

public struct HomePage: Sendable, Hashable {
    /// Empty on continuation pages.
    public let chips: [MoodChip]
    public let shelves: [Shelf]
    /// Pass to `home(continuation:)` for more shelves; nil at the end.
    public let continuation: String?
}

/// A page of a radio's songs, and the way to its next page: a radio goes on as long as you listen.
public struct RadioPage: Sendable, Hashable {
    public let tracks: [Track]
    /// Pass to `radio(continuation:)` for more; nil at the end.
    public let continuation: String?

    public init(tracks: [Track], continuation: String?) {
        self.tracks = tracks
        self.continuation = continuation
    }
}

/// An album's or a playlist's page: what it is, who made it, and its songs, a page at a time.
public struct CollectionPage: Sendable, Hashable {
    public let title: String
    /// What it is and when ("Album • 2018", "Playlist • 2026").
    public let subtitle: String
    /// The album's artists, or the playlist's owner; empty when YouTube Music doesn't link one.
    public let artists: [BrowseLink]
    /// "22 songs • 1 hour, 20 minutes"
    public let summary: String?
    public let thumbnails: [Thumbnail]
    public let isAlbum: Bool
    public let tracks: [Track]
    /// Pass to `collection(continuation:)` for more songs; nil at the end.
    public let continuation: String?
    /// One of the account's own playlists: its songs can be moved and taken out, it can be renamed.
    public var isEditable = false
    /// Who sees it, on the account's own playlists.
    public var privacy: PlaylistPrivacy?
    /// What its owner wrote about it, under its name.
    public var description: String?
    /// For `playlistSuggestions(_:)`: songs YouTube Music suggests for the account's own playlist.
    public var suggestions: String?
    /// How the account's own playlist can be ordered, as YouTube Music's Sort menu offers it; one is `isSelected`.
    public var sorts: [PlaylistSort] = []
}

/// One of YouTube Music's orders for the account's own playlist (Manual ordering, Newest first, Title, …): a
/// setting of the playlist, kept by YouTube Music, which sends the songs in that order. Set it with `sortPlaylist`.
public struct PlaylistSort: Sendable, Hashable {
    public let title: String
    public let isSelected: Bool
    /// The playlist's own order, the one its songs move in.
    public let isManual: Bool
    /// The menu item's `playlistEditEndpoint`: what sets it.
    let edit: [String: JSON]
}

/// A selectable region on YouTube Music's Charts page (`"ZZ"` = Global, `"US"` = United States, …).
public struct ChartCountry: Sendable, Hashable, Identifiable {
    public var id: String { code }
    public let code: String
    public let name: String
    public let isSelected: Bool

    public init(code: String, name: String, isSelected: Bool = false) {
        self.code = code
        self.name = name
        self.isSelected = isSelected
    }
}

/// A page of shelves: Explore, New releases, Charts, Moods & genres, one mood or genre.
public struct BrowsePage: Sendable, Hashable {
    /// Nil on Explore, which has no heading of its own.
    public let title: String?
    public let shelves: [Shelf]
    /// Available chart regions on `FEmusic_charts` (empty on non-chart browse pages).
    public let countries: [ChartCountry]

    public init(title: String?, shelves: [Shelf], countries: [ChartCountry] = []) {
        self.title = title
        self.shelves = shelves
        self.countries = countries
    }
}

/// An artist's page: their name and pictures, then their shelves (Top songs first, then albums,
/// singles, videos, who fans also like, …).
public struct ArtistPage: Sendable, Hashable {
    public let name: String
    /// The wide picture across the top of their page.
    public let banner: [Thumbnail]
    /// A square picture of them.
    public let portrait: [Thumbnail]
    public let shelves: [Shelf]
    /// Every song of theirs as a playlist (`VL…`): Top songs' "See all".
    public let songsPlaylist: String?
    /// Their mix (`RDEM…`), for `radio(playlistID:)`: the page's Radio button.
    public let radio: String?
    /// "1.39M monthly audience", as YouTube Music puts it.
    public let audience: String?
    /// The channel `subscribe(_:_:)` takes (not always the page's own `UC…`), its subscribers ("113K"),
    /// and whether the account subscribes to it.
    public let channelID: String?
    public let subscribers: String?
    public let isSubscribed: Bool
    /// About them, when YouTube Music has something to say; and their total views ("11,628,404,989 views").
    public let bio: String?
    public let views: String?
    /// A channel's page (a label's, a podcaster's, a YouTuber's), not an artist's: a banner across the top and no
    /// songs list of theirs.
    public var isChannel = false
}

public enum SearchFilter: String, Sendable, Hashable, CaseIterable {
    case songs, videos, albums, artists, playlists, podcasts

    /// The search `params` that select this filter. Each is a protobuf whose field-17 entry
    /// picks the kind (1 songs, 2 videos, 3 albums, 4 artists, 8 community playlists, 10
    /// podcasts), as music.youtube.com's filter chips send it.
    var params: String {
        switch self {
        case .songs: "EgWKAQIIAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D"
        case .videos: "EgWKAQIQAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D"
        case .albums: "EgWKAQIYAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D"
        case .artists: "EgWKAQIgAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D"
        case .playlists: "EgeKAQQoAEABahIQAxAEEAkQDhAKEAUQERAQEBU%3D"
        case .podcasts: "EgWKAQJQAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D"
        }
    }
}

public struct SearchResults: Sendable, Hashable {
    /// The big card over unfiltered results; nil for filtered searches.
    public let topResult: ShelfItem?
    public let sections: [Shelf]
    /// Filtered searches only: pass to `search(continuation:)` for the next page.
    public let continuation: String?
}

/// What YouTube Music offers while a search is typed.
public struct SearchSuggestions: Sendable, Hashable {
    /// Searches that complete the typed text ("marshmello" for "marsh"); signed in, the
    /// account's matching past searches too.
    public let queries: [String]
    /// What the typed text most likely means: artists, albums, songs, videos.
    public let hits: [ShelfItem]
}

/// A stream AVFoundation can play directly.
/// A stretch of a song's audio as an MP4 of its own, for decoding (Smart crossfade).
public struct AudioClip: Sendable {
    public let data: Data
    /// Seconds into the song where the clip starts.
    public let startsAt: TimeInterval
}

/// Selectable audio quality tier for YouTube Music streaming.
public enum AudioQuality: String, CaseIterable, Sendable, Hashable {
    /// Highest available: YouTube Music Premium 256 kbps AAC (`itag 141`) when signed in with Premium,
    /// falling back to Opus (`itag 251`, ~160 kbps VBR) and AAC (`itag 140`, 128 kbps).
    case highest
    /// High quality Opus (`itag 251`, ~130–160 kbps VBR), falling back to AAC 128 kbps.
    case high
    /// Standard AAC-LC (`itag 140`, 128 kbps) — native hardware decoding.
    case standard
    /// Data Saver (~48–70 kbps: AAC `itag 139` / Opus `itag 250` / `249`).
    case low
}

public struct ResolvedStream: Sendable, Hashable {
    public let url: URL
    /// On air now (a 24/7 radio, a set as it's broadcast): no length, nothing to seek to.
    public internal(set) var isLive = false
    /// An HLS master playlist rather than an AAC file (itag 140).
    public let isHLS: Bool
    public let mimeType: String
    /// YouTube format itag (e.g. 141 = AAC 256k, 251 = Opus ~160k, 140 = AAC 128k, 139 = AAC 48k); nil for HLS.
    public let itag: Int?
    /// Bits per second (average where YouTube gives it); nil for HLS.
    public let bitrate: Int?
    /// Bytes; nil for HLS.
    public let contentLength: Int64?
    /// Seconds.
    public let duration: TimeInterval?
    /// dB above YouTube's -14 LUFS loudness target (positive: louder). Turn the volume down
    /// by this much to normalize.
    public let loudnessDb: Double?
    /// When the signed URL stops working (its `expire`); resolve again after that.
    public let expiresAt: Date?
    /// The player's HLS manifest even when `url` is the file: what to switch to if the file is
    /// refused mid-song (googlevideo's 1 MiB cut-off).
    public let hlsURL: URL?
    /// For a file: an HLS media playlist of byte ranges into it, built from its index. Play this
    /// rather than `url`, which AVFoundation reads whole before it starts. Nil where the index
    /// couldn't be read.
    public internal(set) var playlist: String?
    /// Where to report the play so it reaches the account's History: signed-in web streams only.
    public internal(set) var tracking: PlaybackTracking?
    /// The file's `ftyp`+`moov` and its `sidx`, as the format lists them.
    var initRange: ClosedRange<Int64>?
    var indexRange: ClosedRange<Int64>?
    /// The file's segments, from its index: where `clip(of:seconds:atEnd:)` finds a song's ends.
    var segments: [YTMClient.Segment]?
    /// For Opus (itag 251/250/249, in WebM): how its segments become MP4 fragments, which AVFoundation plays.
    var opus: OpusRemux.Head?

    /// For Opus: the MP4 header its playlist's segments (`opusFragment(of:at:)`) play under. Nil for AAC.
    public var opusInitSegment: Data? { opus?.initSegment }

    /// A downloaded file on this Mac: it plays as it is, offline, and nothing reports the play.
    public static func local(_ file: URL, duration: TimeInterval?, loudnessDb: Double?) -> ResolvedStream {
        ResolvedStream(url: file, isHLS: false, mimeType: "audio/mp4", itag: nil, bitrate: nil, contentLength: nil,
                       duration: duration, loudnessDb: loudnessDb, expiresAt: nil, hlsURL: nil)
    }
}
