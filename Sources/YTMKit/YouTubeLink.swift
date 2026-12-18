import Foundation

/// What a YouTube or YouTube Music link points at, read from the link alone: any of music.youtube.com,
/// youtube.com (www., m.), youtu.be, with or without `https://`. Tracking bits (`si=`, `feature=`) are
/// ignored.
public enum YouTubeLink: Hashable, Sendable {
    /// A song or video (`watch?v=`, youtu.be, /shorts, /live, /embed), `start` seconds in (`t=`), played from
    /// `list` (a playlist or mix) if the link names one.
    case video(String, start: Int?, list: String?)
    /// A list (`playlist?list=`): a playlist (`PL…`), an album's (`OLAK5uy_…`) or a mix (`RD…`), without `VL`.
    case playlist(String)
    /// An album page (`browse/MPREb_…`).
    case album(String)
    /// An artist or channel (`channel/UC…`, `browse/UC…`).
    case artist(String)
    /// A channel by its handle (`@name`), without the @.
    case handle(String)

    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let parts = URLComponents(string: text), let host = parts.host?.lowercased() else { return nil }
        let query = Dictionary((parts.queryItems ?? []).compactMap { item in item.value.map { (item.name, $0) } },
                               uniquingKeysWith: { first, _ in first })
        let path = parts.path.split(separator: "/").map(String.init)
        let start = query["t"].flatMap(Self.seconds) ?? query["start"].flatMap(Self.seconds)
        let list = query["list"].flatMap { $0.isEmpty ? nil : $0 }

        if host == "youtu.be" {
            guard let id = path.first, Self.isVideoID(id) else { return nil }
            self = .video(id, start: start, list: list)
            return
        }
        let site = host.replacing(/^(www|m)\./, with: "")
        guard site == "youtube.com" || site == "music.youtube.com" else { return nil }
        switch (path.first, path.count) {
        case ("watch", _):   // a song, or a list on its own
            let video = query["v"].flatMap { id in
                Self.isVideoID(id) ? YouTubeLink.video(id, start: start, list: list) : nil
            }
            guard let found = video ?? list.map(YouTubeLink.playlist) else { return nil }
            self = found
        case ("shorts", 2), ("live", 2), ("embed", 2), ("v", 2):
            guard Self.isVideoID(path[1]) else { return nil }
            self = .video(path[1], start: start, list: list)
        case ("playlist", _):
            guard let list else { return nil }
            self = .playlist(list)
        case ("browse", 2), ("channel", 2):
            guard let page = Self.page(path[1]) else { return nil }
            self = page
        case (let first?, _) where first.hasPrefix("@") && first.count > 1:
            self = .handle(String(first.dropFirst()))
        default:
            return nil
        }
    }

    /// A page's `browseId`: an album, a playlist or an artist.
    static func page(_ id: String) -> YouTubeLink? {
        if id.hasPrefix("MPREb_") { return .album(id) }
        if id.hasPrefix("VL"), id.count > 2 { return .playlist(String(id.dropFirst(2))) }
        return id.hasPrefix("UC") ? .artist(id) : nil
    }

    /// YouTube's video ids: 11 of A–Z, a–z, 0–9, `-` and `_`.
    static func isVideoID(_ id: String) -> Bool {
        id.count == 11 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// `t=2832`, `2832s`, `47m12s` or `1h2m3s`, in seconds; nil for none or nonsense.
    static func seconds(_ text: String) -> Int? {
        if let plain = Int(text.hasSuffix("s") ? String(text.dropLast()) : text) { return plain > 0 ? plain : nil }
        guard let match = text.wholeMatch(of: /(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?/) else { return nil }
        let total = (Int(match.1 ?? "") ?? 0) * 3600 + (Int(match.2 ?? "") ?? 0) * 60 + (Int(match.3 ?? "") ?? 0)
        return total > 0 ? total : nil
    }
}

/// A link looked up: the song it plays or the page it opens.
public struct LinkTarget: Sendable, Hashable {
    /// A song or video plays; an album, playlist or artist opens.
    public let item: ShelfItem
    /// Seconds into the song, from the link's `t=`.
    public let start: Int?
    /// A song's: the playlist or mix it plays among, itself one; empty when the link names none. An album's or
    /// playlist's: its songs (a playlist's first page).
    public let queue: [Track]
    /// A playlist's next page of songs, for `collection(continuation:)`; nil when `queue` is all of them.
    public var continuation: String?
}

extension YTMClient {
    /// What `link` plays or opens. Throws why when it won't play: private, removed, not where you are.
    public func open(_ link: YouTubeLink) async throws -> LinkTarget {
        switch link {
        case .video(let id, let start, let list):
            // A radio or mix (other RD lists) or Liked Music is the one who copied the link's own: just the song.
            let kept = list.flatMap { list in
                ["PL", "OLAK5uy_", "RDCLAK5uy_"].contains { list.hasPrefix($0) } ? list : nil
            }
            var body: [String: JSON] = ["videoId": .string(id), "isAudioOnly": true,
                                        "enablePersistentPlaylistPanel": true]
            if let kept { body["playlistId"] = .string(kept) }
            let queue = Pages.radio(try await call("next", body), audioOnly: false)
            guard let track = queue.first(where: { $0.videoID == id }) else {
                _ = try await stream(videoID: id)   // throws why it won't play
                throw YTMError.badResponse("no song at \(id)")
            }
            return LinkTarget(item: .track(track), start: start, queue: kept == nil ? [] : queue)
        case .playlist(let id) where id.hasPrefix("OLAK5uy_"):   // an album's own list
            return try await open(.album(try await browseID(at: "https://music.youtube.com/playlist?list=" + id)))
        case .playlist(let id) where id.hasPrefix("RD") && !id.hasPrefix("RDCLAK5uy_"):   // a mix: it plays
            let queue = try await radio(playlistID: id)
            guard let first = queue.first else { throw YTMError.badResponse("no mix at \(id)") }
            return LinkTarget(item: .track(first), start: nil, queue: queue)
        case .playlist(let id):
            let page = try await collection("VL" + id)
            let card = PlaylistCard(browseID: "VL" + id, title: page.title, subtitle: page.subtitle,
                                    thumbnails: page.thumbnails)
            return LinkTarget(item: .playlist(card), start: nil, queue: page.tracks, continuation: page.continuation)
        case .album(let id):
            let page = try await collection(id)
            let card = AlbumCard(browseID: id, title: page.title, subtitle: page.subtitle, artists: page.artists,
                                 thumbnails: page.thumbnails, isExplicit: false)
            return LinkTarget(item: .album(card), start: nil, queue: page.tracks)
        case .artist(let id):
            let page = try await artist(id)
            return LinkTarget(item: .artist(ArtistCard(browseID: id, name: page.name, subtitle: page.audience ?? "",
                                                       thumbnails: page.portrait)), start: nil, queue: [])
        case .handle(let handle):
            return try await open(.artist(try await browseID(at: "https://music.youtube.com/@" + handle)))
        }
    }

    /// The page (`browseId`) YouTube Music opens for `url`: an `@handle`'s channel, an album's list's album.
    private func browseID(at url: String) async throws -> String {
        let answer = try await call("navigation/resolve_url", ["url": .string(url)])
        guard let id = answer["endpoint"]["browseEndpoint"]["browseId"].string else {
            throw YTMError.badResponse("nothing at \(url)")
        }
        return id
    }
}
