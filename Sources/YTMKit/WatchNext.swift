import Foundation

extension YTMClient {
    /// The ids of a song's Lyrics and Related pages and its comments' first page, from its watch-next tabs.
    /// `lyricsID` is nil when YouTube Music has no lyrics for it, `commentsToken` when its comments are off.
    public func watchNext(videoID: String) async throws -> WatchNext {
        Pages.watchNext(try await call("next", ["videoId": .string(videoID), "isAudioOnly": true]))
    }

    /// A song's lyrics, the best there are, in the order `preference` gives (see `LyricsPreference`).
    /// `browseID` is the song's `MPLYt…` (from `watchNext`), nil when YouTube Music has none; NetEase,
    /// QQ Music and LRCLib are asked by the song's title, artist, album and length alone.
    /// When `preferTranslation` is true in `.automatic` mode and YouTube Music returns monolingual
    /// non-Chinese lyrics, NetEase and QQ Music are checked for synced bilingual lyrics first.
    public func lyrics(_ browseID: String?, title: String, artist: String, album: String?, duration: TimeInterval?,
                       preferring preference: LyricsPreference = .automatic,
                       preferTranslation: Bool = false) async throws -> Lyrics? {
        try await lyrics(
            browseID: { browseID },
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            preferring: preference,
            preferTranslation: preferTranslation
        )
    }

    /// A song's lyrics, resolving YouTube Music's `MPLYt…` browse ID lazily only when YouTube Music
    /// is actually queried — avoiding an unnecessary InnerTube round-trip when NetEase, QQ Music or
    /// LRCLib returns synced lyrics first.
    public func lyrics(browseID resolveBrowseID: @escaping @Sendable () async throws -> String?,
                       title: String, artist: String, album: String?, duration: TimeInterval?,
                       preferring preference: LyricsPreference = .automatic,
                       preferTranslation: Bool = false) async throws -> Lyrics? {
        let cachedID = LazyBrowseID(resolve: resolveBrowseID)
        return try await Self.bestLyrics(
            preferring: preference,
            preferTranslation: preferTranslation,
            timed: { [self] in
                guard let id = try await cachedID.value() else { return nil }
                return try await timedLyrics(id)
            },
            plain: { [self] in
                guard let id = try await cachedID.value() else { return nil }
                return try await lyrics(id)
            },
            lrclib: { [self] in
                try await lrclibLyrics(title: title, artist: artist, album: album, duration: duration)
            },
            netease: { [self] in
                try await neteaseLyrics(title: title, artist: artist, duration: duration)
            },
            qqMusic: { [self] in
                try await qqMusicLyrics(title: title, artist: artist, duration: duration)
            })
    }

    /// The order the sources are asked in, kept apart from the network so it's testable. A source that
    /// fails is passed over; only YouTube Music's plain lyrics failing is thrown, and only when nothing
    /// else turned up.
    static func bestLyrics(preferring preference: LyricsPreference,
                           preferTranslation: Bool = false,
                           timed: @escaping @Sendable () async throws -> Lyrics?,
                           plain: @escaping @Sendable () async throws -> Lyrics?,
                           lrclib: @escaping @Sendable () async throws -> Lyrics?,
                           netease: @escaping @Sendable () async throws -> Lyrics? = { nil },
                           qqMusic: @escaping @Sendable () async throws -> Lyrics? = { nil }) async throws -> Lyrics? {
        switch preference {
        case .automatic:
            if let found = try? await timed() {
                try Task.checkCancellation()
                if preferTranslation, !found.hasTranslation, !found.isPredominantlyChinese {
                    for fetch in [netease, qqMusic] {
                        try Task.checkCancellation()
                        if let bilingual = try? await fetch(), bilingual.isSynced, bilingual.hasTranslation {
                            return bilingual
                        }
                    }
                }
                return found
            }
            try Task.checkCancellation()
            return try await firstSyncedOrPlain(
                external: [netease, qqMusic, lrclib],
                timedFallback: nil,
                plain: plain,
                preferPlainOverExternalPlain: true
            )
        case .netease:
            return try await firstSyncedOrPlain(
                external: [netease, qqMusic, lrclib],
                timedFallback: timed,
                plain: plain,
                preferPlainOverExternalPlain: false
            )
        case .qqMusic:
            return try await firstSyncedOrPlain(
                external: [qqMusic, netease, lrclib],
                timedFallback: timed,
                plain: plain,
                preferPlainOverExternalPlain: false
            )
        case .lrclib:
            return try await firstSyncedOrPlain(
                external: [lrclib, netease, qqMusic],
                timedFallback: timed,
                plain: plain,
                preferPlainOverExternalPlain: false
            )
        case .youTubeMusic:
            if let found = try? await timed() { return found }
            try Task.checkCancellation()
            return try await plain()
        }
    }

    /// Tries each external source in order for synced lyrics, then `timedFallback` (YouTube Music timed)
    /// if provided, and finally falls back to plain lyrics (throwing YouTube Music's error only if nothing
    /// else turned up).
    private static func firstSyncedOrPlain(
        external: [@Sendable () async throws -> Lyrics?],
        timedFallback: (@Sendable () async throws -> Lyrics?)?,
        plain: @escaping @Sendable () async throws -> Lyrics?,
        preferPlainOverExternalPlain: Bool
    ) async throws -> Lyrics? {
        var firstExternalPlain: Lyrics?
        for fetch in external {
            try Task.checkCancellation()
            if let found = try? await fetch() {
                if found.isSynced { return found }
                if firstExternalPlain == nil { firstExternalPlain = found }
            }
        }
        try Task.checkCancellation()
        if let timedFallback, let found = try? await timedFallback() { return found }
        try Task.checkCancellation()
        if !preferPlainOverExternalPlain, let firstExternalPlain { return firstExternalPlain }
        var plainFound: Lyrics?, failure: (any Error)?
        do { plainFound = try await plain() } catch { failure = error }
        try Task.checkCancellation()
        if let any = plainFound ?? firstExternalPlain { return any }
        if let failure { throw failure }
        return nil
    }

    /// A song's lyrics (`MPLYt…`, from `watchNext`) as music.youtube.com shows them, untimed;
    /// nil when YouTube Music says it has none.
    public func lyrics(_ browseID: String) async throws -> Lyrics? {
        Pages.lyrics(try await call("browse", ["browseId": .string(browseID)]))
    }

    /// The same page as the Android app gets it, timed line by line (the web client's has no
    /// timings). Nil when they aren't timed. Unsigned: lyrics aren't the account's.
    func timedLyrics(_ browseID: String) async throws -> Lyrics? {
        let request = Self.innerTubeRequest("browse", ["browseId": .string(browseID)], client: .androidMusic,
                                            web: await webConfig(), context: context)
        return Pages.timedLyrics(try await send(request))
    }

    /// A song's Related page (`MPTRt…`, from `watchNext`).
    public func related(_ browseID: String) async throws -> RelatedPage {
        Pages.related(try await call("browse", ["browseId": .string(browseID)]))
    }

    /// A song's description / credits (including ℗ copyright lines on official YouTube Music tracks).
    public func trackDescription(videoID: String) async throws -> String? {
        let response: JSON
        do {
            response = try await player(videoID, as: .visionOS, visitorData: await anonymousVisitorData())
        } catch YTMError.loginRequired, YTMError.ageRestricted, YTMError.premiumOnly, YTMError.unplayable {
            return nil   // refused to this anonymous client, though the account plays it: no credits to show
        }
        let raw = (response["videoDetails"]["shortDescription"].string
            ?? response["microformat"]["playerMicroformatRenderer"]["description"]["simpleText"].string)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return raw?.isEmpty == false ? raw : nil
    }
}

extension Pages {
    /// `next`'s tabs: Up next, Lyrics, Comments, Related. Lyrics is `unselectable` when there are none, Comments
    /// (then a message) when they're turned off.
    static func watchNext(_ v: JSON) -> WatchNext {
        let tabbed = v["contents"]["singleColumnMusicWatchNextResultsRenderer"]["tabbedRenderer"]
        let tabs = tabbed["watchNextTabbedResultsRenderer"]["tabs"].array.map { $0["tabRenderer"] }
        func id(_ prefix: String) -> String? {
            tabs.lazy.filter { $0["unselectable"].bool != true }
                .compactMap { $0["endpoint"]["browseEndpoint"]["browseId"].string }
                .first { $0.hasPrefix(prefix) }
        }
        let comments = tabs.lazy.filter { $0["unselectable"].bool != true }
            .map { $0["content"]["sectionListRenderer"]["continuations"][0]["reloadContinuationData"] }
            .compactMap { $0["continuation"].string }
            .first
        return WatchNext(lyricsID: id("MPLY"), relatedID: id("MPTR"), commentsToken: comments)
    }

    /// The lyrics page: one description shelf, its footer the source. A `messageRenderer`
    /// ("Lyrics not available") when there are none.
    static func lyrics(_ v: JSON) -> Lyrics? {
        let shelf = v["contents"]["sectionListRenderer"]["contents"][0]["musicDescriptionShelfRenderer"]
        guard let lines = text(shelf["description"]) else { return nil }
        return Lyrics(lines: lines.components(separatedBy: "\n").map { Lyrics.Line(text: $0, start: nil) },
                      source: text(shelf["footer"]))
    }

    /// The Android app's lyrics page: a `timedLyricsModel`, each line with its `cueRange` in
    /// milliseconds. Nil unless every line has one.
    static func timedLyrics(_ v: JSON) -> Lyrics? {
        let model = v["contents"]["elementRenderer"]["newElement"]["type"]["componentType"]["model"]
        let data = model["timedLyricsModel"]["lyricsData"]
        let lines = data["timedLyricsData"].array.compactMap { line -> Lyrics.Line? in
            guard let text = line["lyricLine"].string,
                  let ms = line["cueRange"]["startTimeMilliseconds"].double else { return nil }
            return Lyrics.Line(text: text, start: ms / 1000)
        }
        guard !lines.isEmpty, lines.count == data["timedLyricsData"].array.count else { return nil }
        return Lyrics(lines: lines, source: data["sourceMessage"].string)
    }

    /// The Related page: carousels (songs, playlists, other performances, similar artists, the
    /// artist's albums), then "About the artist" as a description shelf.
    static func related(_ v: JSON) -> RelatedPage {
        let contents = v["contents"]["sectionListRenderer"]["contents"]
        let about = contents.array.lazy.compactMap { text($0["musicDescriptionShelfRenderer"]["description"]) }.first
        return RelatedPage(shelves: shelves(contents), about: about)
    }
}

/// Caches a single lazy `watchNext` lyrics browse ID resolution across `timed` and `plain` lookups.
private actor LazyBrowseID {
    private let resolve: @Sendable () async throws -> String?
    private var resolved: Result<String?, any Error>?

    init(resolve: @escaping @Sendable () async throws -> String?) {
        self.resolve = resolve
    }

    func value() async throws -> String? {
        if let resolved { return try resolved.get() }
        do {
            let id = try await resolve()
            resolved = .success(id)
            return id
        } catch {
            resolved = .failure(error)
            throw error
        }
    }
}
