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
}
