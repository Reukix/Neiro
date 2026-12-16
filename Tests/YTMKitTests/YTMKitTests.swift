import Foundation
import Testing
@testable import YTMKit

/// Parsers against real anonymous responses (recorded Dec 2026, scrubbed and trimmed).
/// Refresh a fixture when YouTube changes shape; never hand-edit one into a shape it didn't send.
func fixture(_ name: String) throws -> JSON {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try JSON(data: Data(contentsOf: url))
}

@Suite struct HomeParsing {
    @Test func firstPage() throws {
        let home = Pages.home(try fixture("home"))
        #expect(home.chips.count == 10)
        #expect(home.chips.first?.title == "Energize")
        #expect(home.chips.allSatisfy { !$0.params.isEmpty })
        // The tastebuilder shelf is a renderer we don't read: skipped, not fatal.
        #expect(home.shelves.map(\.title) == ["Song mixes"])
        #expect(home.continuation == "SCRUBBED_CONTINUATION_TOKEN")

        guard case .track(let song) = home.shelves[0].items.first else { Issue.record("not a track"); return }
        #expect(song.videoID == "fRyhqobl0sk")
        #expect(song.title == "All I Want for Christmas Is You")
        #expect(song.artists == [BrowseLink(name: "Mariah Carey", browseID: "UCKRnq8aBOCanYlffje7HyvA")])
        #expect(song.album == BrowseLink(name: "Merry Christmas", browseID: "MPREb_JCxqCCAndci"))
        #expect(song.duration == nil)
        #expect(song.thumbnails.first?.width == 60)
    }

    @Test func continuation() throws {
        let page = Pages.homeContinuation(try fixture("home_continuation"))
        #expect(page.chips.isEmpty)
        #expect(page.shelves.map(\.title) == ["Trending songs for you", "Take it easy"])
        guard case .playlist(let mix) = page.shelves[1].items.first else { Issue.record("not a playlist"); return }
        #expect(mix.browseID == "VLRDCLAK5uy_nDL8KeBrUagwyISwNmyEiSfYgz1gVCesg")
        #expect(mix.title == "Mellow Pop Classics")
        #expect(mix.subtitle.contains("Ed Sheeran"))
        #expect(mix.thumbnails.count >= 1)
    }
}

@Suite struct SearchParsing {
    @Test func unfiltered() throws {
        let results = Pages.search(try fixture("search"), filtered: false)
        guard case .artist(let queen) = results.topResult else { Issue.record("top result isn't an artist"); return }
        #expect(queen.browseID == "UCEPMVbUzImPl4p8k4LkGevA")
        #expect(queen.name == "Queen")
        #expect(results.continuation == nil)

        // Late-2026 layout: one row per itemSectionRenderer, gathered into one untitled shelf.
        let items = try #require(results.sections.first?.items)
        #expect(results.sections.count == 1 && results.sections[0].title == nil)
        guard case .album(let album) = items[0] else { Issue.record("first row isn't an album"); return }
        #expect(album.browseID == "MPREb_m2xZZHGzRl1")
        #expect(album.subtitle == "Album • Queen • 2018")
        #expect(album.artists.map(\.name) == ["Queen"])
        guard case .track(let song) = items[1] else { Issue.record("second row isn't a track"); return }
        #expect(song.videoID == "k_4DQcUrDnY")
        #expect(song.artists.map(\.name) == ["Glee Cast"])
        #expect(!song.isVideo, "a song (ATV) has album art")

        let tracks = items.compactMap { if case .track(let t) = $0 { t } else { nil } }
        #expect(tracks.filter(\.isVideo).map(\.videoID) == ["fJ9rUzIMcZQ", "ojhKHe8sDtg"], "an official video and an upload")
        let episode = try #require(tracks.first { $0.videoID == "vF9LbtE8ASw" })
        #expect(episode.artists.first?.browseID?.hasPrefix("MPSP") == true)
        let playlists = items.compactMap { if case .playlist(let p) = $0 { p.browseID } else { nil } }
        #expect(playlists.contains("VLRDCLAK5uy_nZiG9ehz_MQoWQxY5yElsLHCcG0tv9PRg"))
        #expect(playlists.contains { $0.hasPrefix("MPSP") }, "podcast shows open as playlists")
        let artists = items.compactMap { if case .artist(let a) = $0 { a.name } else { nil } }
        #expect(artists == ["Freddie Mercury", "Angelina Jordan"])
    }

    @Test func filteredSongs() throws {
        let results = Pages.search(try fixture("search_songs"), filtered: true)
        #expect(results.topResult == nil)
        #expect(results.sections.map(\.title) == ["Songs"])
        #expect(results.continuation == "SCRUBBED_CONTINUATION_TOKEN")
        guard case .track(let song) = results.sections[0].items.first else { Issue.record("not a track"); return }
        #expect(song.videoID == "BSTsnWoslP4")
        #expect(song.title == "Bohemian Rhapsody")
        #expect(song.artists == [BrowseLink(name: "Queen", browseID: "UCEPMVbUzImPl4p8k4LkGevA")])
        #expect(song.album == BrowseLink(name: "A Night At The Opera", browseID: "MPREb_eEpQf8QskKl"))
        #expect(song.duration == 355)
    }

    @Test func moreResults() throws {
        let page = Pages.searchContinuation(try fixture("search_continuation"))
        #expect(page.sections.first?.items.count == 3)
        #expect(page.continuation == "SCRUBBED_CONTINUATION_TOKEN")
    }

    /// "marsh": searches that complete it, then two artists, a song and a video.
    @Test func suggestions() throws {
        let found = Pages.searchSuggestions(try fixture("search_suggestions"))
        #expect(found.queries == ["marshmello", "marsh", "marshmallow", "marshmello alone", "marsh home",
                                  "marshmallow song"])
        #expect(found.hits.count == 4)
        guard case .artist(let marsh) = found.hits[1] else { Issue.record("second hit isn't an artist"); return }
        #expect(marsh.browseID == "UCXH-97suh6oj6H0OwtOi9DA")
        #expect(marsh.name == "Marsh")
        #expect(marsh.thumbnails.map(\.width) == [60, 120])
        guard case .track(let song) = found.hits[2] else { Issue.record("third hit isn't a track"); return }
        #expect(song.videoID == "OBs1Fb8adGQ")
        #expect(song.title == "Alone")
        // The "Song" label in front isn't an artist.
        #expect(song.artists == [BrowseLink(name: "Marshmello", browseID: "UCrxpwXq8wCTskOQq5d_KoqQ")])
        #expect(song.album == BrowseLink(name: "Alone", browseID: "MPREb_bC5zlIyg6gS"))
        #expect(!song.isVideo)
        guard case .track(let video) = found.hits[3] else { Issue.record("fourth hit isn't a track"); return }
        #expect(video.videoID == "5pJK0bmEn6Q")
        #expect(video.artists.map(\.name) == ["Nox Vahn", "Marsh"])

        #expect(Pages.searchSuggestions(.null) == SearchSuggestions(queries: [], hits: []))
    }

    @Test func garbageIsEmptyNotFatal() {
        let junk: JSON = ["contents": ["tabbedSearchResultsRenderer": ["tabs": [["unknownRenderer": [:]]]]]]
        #expect(Pages.search(junk, filtered: false) == SearchResults(topResult: nil, sections: [], continuation: nil))
        #expect(Pages.home(.null).shelves.isEmpty)
        #expect(Pages.item(["musicSomethingNewRenderer": ["title": "x"]], labelled: false) == nil)
    }

    @Test func durations() {
        #expect(Pages.parseDuration("5:55") == 355)
        #expect(Pages.parseDuration("1:02:03") == 3723)
        #expect(Pages.parseDuration("2.7B plays") == nil)
        #expect(Pages.parseDuration("Nov 29, 2025") == nil)
    }
}

@Suite struct StreamParsing {
    @Test func visionOSFile() throws {
        let player = try fixture("player_visionos")
        let file = try #require(YTMClient.fileStream(player))
        #expect(!file.isHLS)
        #expect(URLComponents(url: file.url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "itag" }?.value == "140")
        #expect(file.mimeType.hasPrefix("audio/mp4"))
        #expect(file.bitrate == 129_532)
        #expect(file.contentLength == 5_736_965)
        #expect(file.duration == 354.319)
        #expect(file.loudnessDb == 2.12)
        #expect(file.expiresAt == Date(timeIntervalSince1970: 1_796_591_652))
        #expect(file.hlsURL != nil)
    }

    @Test func hlsFallback() throws {
        let hls = try #require(YTMClient.hlsStream(try fixture("player_visionos")))
        #expect(hls.isHLS)
        #expect(hls.duration == 354)
        #expect(hls.expiresAt == Date(timeIntervalSince1970: 1_796_591_652), "read from the path")
        #expect(abs((hls.loudnessDb ?? 0) - 2.12) < 0.001, "from audioConfig: -11.88 LKFS vs -14")
    }

    @Test func liveStreamsPlayOverHLS() async throws {
        let player: JSON = [
            "videoDetails": ["isLive": true],
            "streamingData": [
                "adaptiveFormats": [["itag": 140, "url": "https://example.com/140", "mimeType": "audio/mp4"]],
                "hlsManifestUrl": "https://example.com/live.m3u8",
            ],
        ]
        #expect(YTMClient.isLive(player))
        let stream = try await YTMClient().stream(from: player, client: .visionOS)
        #expect(stream.isHLS && stream.url.lastPathComponent == "live.m3u8", "the live edge's itag 140 isn't a file")
    }

    /// googlevideo refusing files partway: first a new visitor ID, then HLS for the rest of the run (asked of no one).
    @Test func refusedFilesFallBackToHLS() async throws {
        let player: JSON = [
            "streamingData": [
                "adaptiveFormats": [["itag": 140, "url": "https://example.com/140", "mimeType": "audio/mp4",
                                     "contentLength": "5000000"]],
                "hlsManifestUrl": "https://example.com/song.m3u8",
            ],
        ]
        let client = YTMClient()
        await client.fileRefused()
        #expect(await client.cutOff.isEmpty, "the first refusal only renews the visitor ID")
        await client.fileRefused()
        let stream = try await client.stream(from: player, client: .visionOS, opus: true)
        #expect(stream.isHLS && stream.url.lastPathComponent == "song.m3u8")
    }

    @Test func refusals() {
        func error(_ status: String, _ reason: String) -> YTMError? {
            YTMClient.playabilityError(["status": .string(status), "reason": .string(reason)])
        }
        #expect(YTMClient.playabilityError(["status": "OK"]) == nil)
        #expect(error("LOGIN_REQUIRED", "Sign in to confirm your age") == .ageRestricted("Sign in to confirm your age"))
        #expect(error("AGE_VERIFICATION_REQUIRED", "x") == .ageRestricted("x"))
        let bot = "Sign in to confirm you’re not a bot"
        #expect(error("LOGIN_REQUIRED", bot) == .loginRequired(bot))
        #expect(error("UNPLAYABLE", "Music Premium members only") == .premiumOnly("Music Premium members only"))
        #expect(error("ERROR", "This video is unavailable") == .unplayable("This video is unavailable"))
        #expect(YTMError.ageRestricted("").errorDescription?.contains("Premium") == true)
    }

    @Test func originalAudioTrack() {
        // xtags as YouTube sends them: acont=dubbed (lang ar), acont=original (lang en-US).
        #expect(!YTMClient.isOriginalTrack(["xtags": "Cg8KBWFjb250EgZkdWJiZWQKCgoEbGFuZxICYXI"]))
        #expect(YTMClient.isOriginalTrack(["xtags": "ChEKBWFjb250EghvcmlnaW5hbAoNCgRsYW5nEgVlbi1VUw"]))
    }
}

@Suite struct Transport {
    @Test func ytcfg() throws {
        let html = #"<script>ytcfg.set({"INNERTUBE_CLIENT_VERSION":"1.20261130.07.00","VISITOR_DATA":"Cgt4eXo%3D"});"#
        let web = try #require(YTMClient.parseWebConfig(html))
        #expect(web.version == "1.20261130.07.00")
        #expect(web.visitorData == "Cgt4eXo%3D")
        #expect(YTMClient.parseWebConfig("<html>consent page</html>") == nil)
    }

    @Test func innerTubeRequest() throws {
        let web = WebConfig(version: "1.2", visitorData: "VD", fetchedAt: .now)
        let context = RequestContext(hl: "en", gl: "US", timeZone: .gmt)
        let request = YTMClient.innerTubeRequest("search", ["query": "q"], web: web, context: context)
        #expect(request.url?.absoluteString == "https://music.youtube.com/youtubei/v1/search?prettyPrint=false")
        #expect(request.httpMethod == "POST")
        #expect(!request.httpShouldHandleCookies)
        #expect(request.value(forHTTPHeaderField: "Cookie") == "SOCS=CAISAiAD")
        #expect(request.value(forHTTPHeaderField: "X-YouTube-Client-Name") == "67")
        #expect(request.value(forHTTPHeaderField: "X-YouTube-Client-Version") == "1.2")
        #expect(request.value(forHTTPHeaderField: "X-Goog-Visitor-Id") == "VD")
        #expect(request.value(forHTTPHeaderField: "X-Origin") == "https://music.youtube.com")
        let body = try JSON(data: try #require(request.httpBody))
        let client = body["context"]["client"]
        #expect(body["query"] == "q")
        #expect(client["clientName"] == "WEB_REMIX")
        #expect(client["hl"] == "en" && client["gl"] == "US")
        #expect(client["timeZone"] == "GMT" && client["utcOffsetMinutes"] == 0)
    }

    @Test func localeNormalization() async {
        // Unsupported regions fall back to US so WEB_REMIX doesn't answer HTTP 400.
        #expect(RequestContext.normalizedRegion("CN") == "US")
        #expect(RequestContext.normalizedRegion("cn") == "US")
        #expect(RequestContext.normalizedRegion("RU") == "US")
        #expect(RequestContext.normalizedRegion("MO") == "US")
        #expect(RequestContext.normalizedRegion("") == "US")
        #expect(RequestContext.normalizedRegion(nil) == "US")
        #expect(RequestContext.normalizedRegion("jp") == "JP")
        #expect(RequestContext.normalizedRegion("HK") == "HK")
        #expect(RequestContext.normalizedRegion("TW") == "TW")
        #expect(RequestContext.normalizedRegion("GB") == "GB")

        // Language tags normalize Chinese script/region and standard subtags.
        #expect(RequestContext.normalizedLanguage("zh") == "zh-CN")
        #expect(RequestContext.normalizedLanguage("zh-Hans") == "zh-CN")
        #expect(RequestContext.normalizedLanguage("zh_Hans_CN") == "zh-CN")
        #expect(RequestContext.normalizedLanguage("zh-Hans-HK") == "zh-CN")
        #expect(RequestContext.normalizedLanguage("zh-Hant") == "zh-TW")
        #expect(RequestContext.normalizedLanguage("zh-Hant-TW") == "zh-TW")
        #expect(RequestContext.normalizedLanguage("zh-Hant-HK") == "zh-HK")
        #expect(RequestContext.normalizedLanguage("zh-Hant-MO") == "zh-HK")
        #expect(RequestContext.normalizedLanguage("zh", script: "Hant", region: "CN") == "zh-TW")
        #expect(RequestContext.normalizedLanguage("pt-PT") == "pt-PT")
        #expect(RequestContext.normalizedLanguage("pt-BR") == "pt")
        #expect(RequestContext.normalizedLanguage("en-GB") == "en-GB")
        #expect(RequestContext.normalizedLanguage("en-US") == "en")
        #expect(RequestContext.normalizedLanguage("nb") == "no")
        #expect(RequestContext.normalizedLanguage("tl") == "fil")
        #expect(RequestContext.normalizedLanguage("") == "en")

        let cn = RequestContext.resolved(locale: Locale(identifier: "zh_Hans_CN"))
        #expect(cn.hl == "zh-CN" && cn.gl == "US")
        let tw = RequestContext.resolved(locale: Locale(identifier: "zh_Hant_TW"))
        #expect(tw.hl == "zh-TW" && tw.gl == "TW")
        let hk = RequestContext.resolved(locale: Locale(identifier: "zh_Hant_HK"))
        #expect(hk.hl == "zh-HK" && hk.gl == "HK")
        let jp = RequestContext.resolved(locale: Locale(identifier: "ja_JP"))
        #expect(jp.hl == "ja" && jp.gl == "JP")
        let ru = RequestContext.resolved(locale: Locale(identifier: "ru_RU"))
        #expect(ru.hl == "ru" && ru.gl == "US")

        let direct = YTMClient(hl: "zh", gl: "CN")
        #expect(await direct.context.hl == "zh-CN")
        #expect(await direct.context.gl == "US")

        let fromLocale = YTMClient(locale: Locale(identifier: "zh_Hans_CN"))
        #expect(await fromLocale.context.hl == "zh-CN")
        #expect(await fromLocale.context.gl == "US")
    }
}

@Suite(.serialized) struct TLSRetry {
    @Test func tlsHandshakeRetriesOnce() async throws {
        TLSRetryStubProtocol.state.reset(failAttempts: 1, errorCode: .secureConnectionFailed)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TLSRetryStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let client = YTMClient(session: session)
        let request = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/browse")!)
        let json = try await client.send(request)
        #expect(json["ok"] == true)
        #expect(TLSRetryStubProtocol.state.attemptCount == 2)
    }

    @Test func nonTLSErrorDoesNotRetry() async {
        TLSRetryStubProtocol.state.reset(failAttempts: 1, errorCode: .timedOut)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TLSRetryStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let client = YTMClient(session: session)
        let request = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/browse")!)
        await #expect(throws: URLError.self) {
            _ = try await client.send(request)
        }
        #expect(TLSRetryStubProtocol.state.attemptCount == 1)
    }
}

private final class TLSRetryStubProtocol: URLProtocol, @unchecked Sendable {
    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var remainingFailures = 0
        private var failureCode: URLError.Code = .secureConnectionFailed
        private var attempts = 0

        var attemptCount: Int { lock.withLock { attempts } }

        func reset(failAttempts: Int, errorCode: URLError.Code) {
            lock.withLock {
                remainingFailures = failAttempts
                failureCode = errorCode
                attempts = 0
            }
        }

        func nextFailure() -> URLError.Code? {
            lock.withLock {
                attempts += 1
                guard remainingFailures > 0 else { return nil }
                remainingFailures -= 1
                return failureCode
            }
        }
    }

    static let state = State()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if let code = Self.state.nextFailure() {
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"ok":true}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
