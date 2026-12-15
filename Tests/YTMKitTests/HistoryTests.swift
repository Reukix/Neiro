import Foundation
import Testing
@testable import YTMKit

/// History against a signed-in response (recorded Dec 2026): cut to two groups and scrubbed of
/// every title, name, id and token.
@Suite struct HistoryParsing {
    @Test func groups() throws {
        let sections = Pages.history(try fixture("history"))
        #expect(sections.map(\.title) == ["Last week", "November 2026"])
        #expect(sections.map(\.items.count) == [2, 3])
    }

    @Test func songs() throws {
        let sections = Pages.history(try fixture("history"))
        // An upload: its channel for an artist, no album.
        let upload = try #require(sections.first?.items.first?.track)
        #expect(upload.videoID == "fakeVideo01")
        #expect(upload.title == "Song One")
        #expect(upload.artists == [BrowseLink(name: "Artist One", browseID: "UCfakeArtist000000000001")])
        #expect(upload.album == nil)
        #expect(upload.duration == 180)
        #expect(upload.isVideo)
        // A song by two artists, its album in a column of its own.
        let song = try #require(sections.last?.items.last?.track)
        #expect(song.artists.map(\.name) == ["Artist Four", "Artist Five"])
        #expect(song.album == BrowseLink(name: "Album Three", browseID: "MPREb_fakeAlbum03"))
        #expect(!song.isVideo)
    }

    @Test func removalTokens() throws {
        let items = Pages.history(try fixture("history")).flatMap(\.items)
        // The menu's other feedback tokens (library, pins) aren't it.
        #expect(items.map(\.feedbackToken) == [
            "FAKE_FEEDBACK_TOKEN_1", "FAKE_FEEDBACK_TOKEN_6", "FAKE_FEEDBACK_TOKEN_11",
            "FAKE_FEEDBACK_TOKEN_16", "FAKE_FEEDBACK_TOKEN_21",
        ])
        #expect(Set(items.map(\.id)).count == items.count)
    }

    @Test func garbageIsEmptyNotFatal() {
        #expect(Pages.history(["contents": "nope"]).isEmpty)
        #expect(Pages.removalToken(["menu": ["menuRenderer": ["items": [:]]]]) == nil)
    }
}
