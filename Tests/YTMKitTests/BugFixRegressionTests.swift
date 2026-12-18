import Foundation
import Testing
@testable import YTMKit

@Suite struct BugFixRegressionTests {
    @Test func albumTracksPreservePlayCounts() throws {
        let json: JSON = [
            "contents": [
                "twoColumnBrowseResultsRenderer": [
                    "tabs": [[
                        "tabRenderer": [
                            "content": [
                                "sectionListRenderer": [
                                    "contents": [[
                                        "musicResponsiveHeaderRenderer": [
                                            "title": ["runs": [["text": "Test Album"]]],
                                            "subtitle": ["runs": [["text": "Album • 2026"]]],
                                            "straplineTextOne": ["runs": [["text": "Test Artist"]]],
                                        ],
                                    ]],
                                ],
                            ],
                        ],
                    ]],
                    "secondaryContents": [
                        "sectionListRenderer": [
                            "contents": [[
                                "musicShelfRenderer": [
                                    "contents": [[
                                        "musicResponsiveListItemRenderer": [
                                            "playlistItemData": ["videoId": "vid12345678", "playlistSetVideoId": "set99"],
                                            "flexColumns": [
                                                [
                                                    "musicResponsiveListItemFlexColumnRenderer": [
                                                        "text": ["runs": [[
                                                            "text": "Hit Song",
                                                            "navigationEndpoint": ["watchEndpoint": ["videoId": "vid12345678"]],
                                                        ]]],
                                                    ],
                                                ],
                                                [
                                                    "musicResponsiveListItemFlexColumnRenderer": [
                                                        "text": ["runs": [["text": "1.2B plays"]]],
                                                    ],
                                                ],
                                            ],
                                            "fixedColumns": [[
                                                "musicResponsiveListItemFixedColumnRenderer": [
                                                    "text": ["runs": [["text": "3:45"]]],
                                                ],
                                            ]],
                                        ],
                                    ]],
                                ],
                            ]],
                        ],
                    ],
                ],
            ],
        ]

        let page = try #require(Pages.collection(json, browseID: "MPREb_testAlbum"))
        #expect(page.isAlbum)
        let track = try #require(page.tracks.first)
        #expect(track.plays == "1.2B plays")
        #expect(track.setVideoID == "set99")
        #expect(track.album?.browseID == "MPREb_testAlbum")
    }

    @Test func radioAudioOnlyFlagControlsVideoFiltering() {
        func panelItem(videoID: String, title: String, isVideo: Bool) -> JSON {
            let musicType = isVideo ? "MUSIC_VIDEO_TYPE_OMV" : "MUSIC_VIDEO_TYPE_ATV"
            return [
                "playlistPanelVideoRenderer": [
                    "videoId": .string(videoID),
                    "title": ["runs": [["text": .string(title)]]],
                    "longBylineText": ["runs": [["text": "Artist"]]],
                    "lengthText": ["runs": [["text": "4:00"]]],
                    "navigationEndpoint": [
                        "watchEndpoint": [
                            "videoId": .string(videoID),
                            "watchEndpointMusicSupportedConfigs": [
                                "watchEndpointMusicConfig": ["musicVideoType": .string(musicType)],
                            ],
                        ],
                    ],
                ],
            ]
        }

        let response: JSON = [
            "contents": [
                "singleColumnMusicWatchNextResultsRenderer": [
                    "tabbedRenderer": [
                        "watchNextTabbedResultsRenderer": [
                            "tabs": [[
                                "tabRenderer": [
                                    "content": [
                                        "musicQueueRenderer": [
                                            "content": [
                                                "playlistPanelRenderer": [
                                                    "contents": [
                                                        panelItem(videoID: "mvVideo1234", title: "Official MV", isVideo: true),
                                                        panelItem(videoID: "songAtv5678", title: "Audio Track", isVideo: false),
                                                    ],
                                                ],
                                            ],
                                        ],
                                    ],
                                ],
                            ]],
                        ],
                    ],
                ],
            ],
        ]

        let audioOnly = Pages.radio(response, audioOnly: true)
        #expect(audioOnly.map(\.videoID) == ["songAtv5678"])

        let allItems = Pages.radio(response, audioOnly: false)
        #expect(allItems.map(\.videoID) == ["mvVideo1234", "songAtv5678"])
    }

    @Test func searchSuggestionsDeduplicatesQueriesPreservingOrder() {
        func suggestion(_ text: String) -> JSON {
            ["searchSuggestionRenderer": ["suggestion": ["runs": [["text": .string(text)]]]]]
        }
        let response: JSON = [
            "contents": [[
                "searchSuggestionsSectionRenderer": [
                    "contents": [
                        suggestion("radiohead"),
                        suggestion("radiohead creep"),
                        suggestion("radiohead"),
                        suggestion("radiohead ok computer"),
                        suggestion("radiohead creep"),
                    ],
                ],
            ]],
        ]

        let result = Pages.searchSuggestions(response)
        #expect(result.queries == ["radiohead", "radiohead creep", "radiohead ok computer"])
    }

    @Test func commentsIgnoreMalformedNegativeOffsetsWithoutTrapping() {
        let json: JSON = [
            "frameworkUpdates": [
                "entityBatchUpdate": [
                    "mutations": [[
                        "entityKey": "c1",
                        "payload": [
                            "commentEntityPayload": [
                                "properties": [
                                    "commentId": "c1",
                                    "content": [
                                        "content": "Check 1:23",
                                        "commandRuns": [
                                            [
                                                "startIndex": -5,
                                                "length": 4,
                                                "onTap": ["innertubeCommand": ["watchEndpoint": ["startTimeSeconds": 83, "videoId": "vid12345678"]]],
                                            ],
                                            [
                                                "startIndex": 6,
                                                "length": 0,
                                                "onTap": ["innertubeCommand": ["watchEndpoint": ["startTimeSeconds": 83, "videoId": "vid12345678"]]],
                                            ],
                                            [
                                                "startIndex": 6,
                                                "length": 4,
                                                "onTap": ["innertubeCommand": ["watchEndpoint": ["startTimeSeconds": 83, "videoId": "vid12345678"]]],
                                            ],
                                        ],
                                    ],
                                    "publishedTime": "1 day ago",
                                ],
                                "author": ["displayName": "@tester"],
                            ],
                        ],
                    ]],
                ],
            ],
            "onResponseReceivedEndpoints": [[
                "reloadContinuationItemsCommand": [
                    "slot": "RELOAD_CONTINUATION_SLOT_BODY",
                    "continuationItems": [[
                        "commentThreadRenderer": [
                            "commentViewModel": ["commentViewModel": ["commentKey": "c1"]],
                        ],
                    ]],
                ],
            ]],
        ]

        let page = Pages.comments(json)
        #expect(page.comments.count == 1)
        #expect(page.comments.first?.times.count == 1)
        #expect(page.comments.first?.times.first?.seconds == 83)
    }

    @Test func segmentsRejectZeroSizeSubsegmentWithoutTrapping() {
        func be(_ value: UInt64, _ count: Int) -> [UInt8] {
            (0..<count).reversed().map { UInt8(value >> (8 * $0) & 0xff) }
        }
        var body: [UInt8] = [0, 0, 0, 0] + be(1, 4) + be(44100, 4) + be(0, 4) + be(0, 4) + be(0, 2) + be(1, 2)
        // reference_size = 0 (invalid subsegment)
        body += be(0, 4) + be(441_000, 4) + be(0x9000_0000, 4)
        let badSidx = Data(be(UInt64(8 + body.count), 4) + Array("sidx".utf8) + body)

        #expect(YTMClient.segments(sidx: badSidx, endingAt: 100) == nil)
    }

    @Test func signedInFallbackProfilesHaveDistinctCacheKeysAndContextFields() throws {
        let web = WebConfig(version: "1.2", visitorData: "VD", fetchedAt: .now)
        let ctx = RequestContext(hl: "en", gl: "US", timeZone: .gmt)

        let keys = [
            ClientProfile.webRemix.cacheKey,
            ClientProfile.tvDowngraded.cacheKey,
            ClientProfile.tvSamsung.cacheKey,
            ClientProfile.webSafari.cacheKey,
            ClientProfile.mweb.cacheKey,
        ]
        #expect(Set(keys).count == keys.count)
        #expect(ClientProfile.tvDowngraded.solverVariant == .tcl)
        #expect(ClientProfile.tvSamsung.solverVariant == .standard)

        let tvReq = YTMClient.innerTubeRequest("player", ["videoId": "abc"], client: .tvDowngraded, web: web, context: ctx)
        #expect(tvReq.url?.absoluteString == "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")
        #expect(tvReq.value(forHTTPHeaderField: "X-YouTube-Client-Name") == "7")
        let tvClient = try JSON(data: try #require(tvReq.httpBody))["context"]["client"]
        #expect(tvClient["clientName"] == "TVHTML5")
        #expect(tvClient["platform"] == "TV")
        #expect(tvClient["userAgent"].string?.contains("Cobalt") == true)

        let safariReq = YTMClient.innerTubeRequest("player", ["videoId": "abc"], client: .webSafari, web: web, context: ctx)
        let safariClient = try JSON(data: try #require(safariReq.httpBody))["context"]["client"]
        #expect(safariClient["clientName"] == "WEB")
        #expect(safariClient["userAgent"].string?.contains("Version/15.5 Safari") == true)
    }

    @Test func sapisidHashFallsBackTo3PAPISIDWhenLegacySAPISIDMissing() throws {
        let jar = YouTubeSession.parse("__Secure-1PAPISID=one; __Secure-3PAPISID=three")
        let header = try YouTubeSession.authorization(
            cookies: jar,
            origin: "https://www.youtube.com",
            at: Date(timeIntervalSince1970: 1_700_000_000)
        )
        #expect(header.contains("SAPISIDHASH 1700000000_"))
        #expect(header.contains("SAPISID1PHASH 1700000000_"))
        #expect(header.contains("SAPISID3PHASH 1700000000_"))
    }

    @Test func nonPremiumSignedInAccountRecoversWhenVisionOSBotChecked() async throws {
        let cacheDir = FileManager.default.temporaryDirectory
            .appending(path: "neiro-solver-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: cacheDir) }
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let fakePreprocessed = "_result.n = (x) => 'solved_' + x; _result.sig = (s) => 'sig_' + s;"
        try "20802\n\(fakePreprocessed)".write(
            to: cacheDir.appending(path: "deadbeef.js"), atomically: true, encoding: .utf8
        )
        try "20802001\n\(fakePreprocessed)".write(
            to: cacheDir.appending(path: "deadbeef-tcl.js"), atomically: true, encoding: .utf8
        )

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlaybackFallbackStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let auth = YouTubeSession(cookies: "SAPISID=abc; SID=xyz", session: session) { _ in }
        let client = YTMClient(
            session: session, hl: "zh-CN", gl: "US", timeZone: .gmt, restrictedMode: false,
            auth: auth, solverCacheDirectory: cacheDir
        )

        // Scenario 1: Free account (isPremium == false), visionOS + iosProducer bot-checked,
        // tv_downgraded returns 403 at byte 0, tv_samsung returns 403, web_safari returns playable HLS!
        PlaybackFallbackStubProtocol.handler.set { request in
            let url = request.url!
            if url.path == "/iframe_api" {
                return (200, Data(#"var a = "player\/deadbeef\/www-widgetapi.js";"#.utf8))
            }
            if url.host == "music.youtube.com" && (url.path.isEmpty || url.path == "/") {
                return (200, Data(#"{"INNERTUBE_CLIENT_VERSION":"1.20261130.07.00","VISITOR_DATA":"VD_TEST"}"#.utf8))
            }
            if url.host == "rr1.googlevideo.com" {
                return (403, Data())
            }
            let body = (try? JSON(data: request.httpBody ?? Data())) ?? .null
            let clientName = body["context"]["client"]["clientName"].string ?? ""
            let ua = body["context"]["client"]["userAgent"].string ?? ""

            if url.path.hasSuffix("/browse") {
                // Non-Premium account topbar logo
                let resp: JSON = ["topbar": ["desktopTopbarRenderer": ["logo": ["topbarLogoRenderer": [
                    "iconImage": ["iconType": "YOUTUBE_LOGO"],
                ]]]]]
                return (200, try! resp.data())
            }
            if url.path.hasSuffix("/account/account_menu") {
                let resp: JSON = ["actions": [["openPopupAction": ["popup": ["multiPageMenuRenderer": [
                    "header": ["activeAccountHeaderRenderer": ["accountName": ["runs": [["text": "Free User"]]]]],
                ]]]]]]
                return (200, try! resp.data())
            }
            if url.path.hasSuffix("/player") {
                if clientName == "VISIONOS" || clientName == "IOS_PRODUCER" {
                    let resp: JSON = ["playabilityStatus": [
                        "status": "LOGIN_REQUIRED",
                        "reason": "Sign in to confirm you're not a bot",
                    ]]
                    return (200, try! resp.data())
                }
                if clientName == "TVHTML5" {
                    let resp: JSON = [
                        "playabilityStatus": ["status": "OK"],
                        "videoDetails": ["lengthSeconds": "200"],
                        "streamingData": ["adaptiveFormats": [[
                            "itag": 140,
                            "url": "https://rr1.googlevideo.com/videoplayback?n=abc",
                            "mimeType": "audio/mp4",
                            "contentLength": "3000000",
                        ]]],
                    ]
                    return (200, try! resp.data())
                }
                if clientName == "WEB", ua.contains("Version/15.5 Safari") {
                    #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("SAPISIDHASH") == true)
                    let resp: JSON = [
                        "playabilityStatus": ["status": "OK"],
                        "videoDetails": ["lengthSeconds": "200"],
                        "streamingData": [
                            "hlsManifestUrl": "https://manifest.googlevideo.com/api/manifest/hls_variant/expire/2099999999/test.m3u8",
                        ],
                    ]
                    return (200, try! resp.data())
                }
            }
            return (404, Data())
        }

        let info = try await client.account()
        #expect(info.isPremium == false)

        let stream = try await client.resolveStream(videoID: "testVideo01", quality: .highest, allowOpus: true)
        #expect(stream.isHLS)
        #expect(stream.url.absoluteString.contains("manifest.googlevideo.com"))

        // Scenario 2: tv_downgraded succeeds with 206 on probe for a non-Premium account!
        let client2 = YTMClient(
            session: session, hl: "zh-CN", gl: "US", timeZone: .gmt, restrictedMode: false,
            auth: auth, solverCacheDirectory: cacheDir
        )
        PlaybackFallbackStubProtocol.handler.set { request in
            let url = request.url!
            if url.path == "/iframe_api" {
                return (200, Data(#"var a = "player\/deadbeef\/www-widgetapi.js";"#.utf8))
            }
            if url.host == "music.youtube.com" && (url.path.isEmpty || url.path == "/") {
                return (200, Data(#"{"INNERTUBE_CLIENT_VERSION":"1.20261130.07.00","VISITOR_DATA":"VD_TEST"}"#.utf8))
            }
            if url.host == "rr2.googlevideo.com" {
                #expect(url.absoluteString.contains("n=solved_rawN"))
                return (206, Data(repeating: 0, count: 1024))
            }
            let body = (try? JSON(data: request.httpBody ?? Data())) ?? .null
            let clientName = body["context"]["client"]["clientName"].string ?? ""
            if url.path.hasSuffix("/browse") {
                let resp: JSON = ["topbar": ["desktopTopbarRenderer": ["logo": ["topbarLogoRenderer": [
                    "iconImage": ["iconType": "YOUTUBE_LOGO"],
                ]]]]]
                return (200, try! resp.data())
            }
            if url.path.hasSuffix("/account/account_menu") {
                let resp: JSON = ["actions": [["openPopupAction": ["popup": ["multiPageMenuRenderer": [
                    "header": ["activeAccountHeaderRenderer": ["accountName": ["runs": [["text": "Free User"]]]]],
                ]]]]]]
                return (200, try! resp.data())
            }
            if url.path.hasSuffix("/player") {
                if clientName == "VISIONOS" || clientName == "IOS_PRODUCER" {
                    let resp: JSON = ["playabilityStatus": [
                        "status": "LOGIN_REQUIRED",
                        "reason": "Sign in to confirm you're not a bot",
                    ]]
                    return (200, try! resp.data())
                }
                if clientName == "TVHTML5" {
                    #expect(body["playbackContext"]["contentPlaybackContext"]["signatureTimestamp"] == 20802001)
                    let resp: JSON = [
                        "playabilityStatus": ["status": "OK"],
                        "videoDetails": ["lengthSeconds": "200"],
                        "streamingData": ["adaptiveFormats": [[
                            "itag": 140,
                            "url": "https://rr2.googlevideo.com/videoplayback?n=rawN",
                            "mimeType": "audio/mp4",
                            "contentLength": "3000000",
                        ]]],
                    ]
                    return (200, try! resp.data())
                }
            }
            return (404, Data())
        }

        _ = try await client2.account()
        let tvStream = try await client2.resolveStream(videoID: "testVideo02", quality: .standard, allowOpus: false)
        #expect(!tvStream.isHLS)
        #expect(tvStream.url.host == "rr2.googlevideo.com")
        #expect(tvStream.url.absoluteString.contains("n=solved_rawN"))

        // Scenario 3: If all signed-in clients answer logged_in=0, propagate YTMError.signedOut
        // instead of hiding it behind anonymous LOGIN_REQUIRED.
        let client3 = YTMClient(
            session: session, hl: "zh-CN", gl: "US", timeZone: .gmt, restrictedMode: false,
            auth: auth, solverCacheDirectory: cacheDir
        )
        PlaybackFallbackStubProtocol.handler.set { request in
            let url = request.url!
            if url.path == "/iframe_api" {
                return (200, Data(#"var a = "player\/deadbeef\/www-widgetapi.js";"#.utf8))
            }
            if url.host == "music.youtube.com" && (url.path.isEmpty || url.path == "/") {
                return (200, Data(#"{"INNERTUBE_CLIENT_VERSION":"1.20261130.07.00","VISITOR_DATA":"VD_TEST"}"#.utf8))
            }
            let body = (try? JSON(data: request.httpBody ?? Data())) ?? .null
            let clientName = body["context"]["client"]["clientName"].string ?? ""
            if url.path.hasSuffix("/player") {
                if clientName == "VISIONOS" || clientName == "IOS_PRODUCER" {
                    let resp: JSON = ["playabilityStatus": [
                        "status": "LOGIN_REQUIRED",
                        "reason": "Sign in to confirm you're not a bot",
                    ]]
                    return (200, try! resp.data())
                }
                let resp: JSON = ["responseContext": ["serviceTrackingParams": [
                    ["params": [["key": "logged_in", "value": "0"]]],
                ]]]
                return (200, try! resp.data())
            }
            return (404, Data())
        }
        await #expect(throws: YTMError.signedOut) {
            _ = try await client3.resolveStream(videoID: "testVideo03", quality: .standard, allowOpus: false)
        }
    }
}

private final class PlaybackFallbackStubProtocol: URLProtocol, @unchecked Sendable {
    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var fn: (@Sendable (URLRequest) -> (Int, Data))?
        func set(_ f: @escaping @Sendable (URLRequest) -> (Int, Data)) { lock.withLock { fn = f } }
        func call(_ req: URLRequest) -> (Int, Data) { lock.withLock { fn?(req) ?? (500, Data()) } }
    }

    static let handler = Box()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var req = request
        if req.httpBody == nil, let stream = req.httpBodyStream {
            stream.open()
            var data = Data()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n > 0 { data.append(buf, count: n) } else { break }
            }
            stream.close()
            req.httpBody = data
        }
        let (status, body) = Self.handler.call(req)
        let response = HTTPURLResponse(url: req.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
