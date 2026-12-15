import Foundation
import Testing
@testable import YTMKit

struct PlaybackReporting {
    @Test func readsTheStatsURLs() throws {
        let player: JSON = ["playbackTracking": [
            "videostatsPlaybackUrl": ["baseUrl": "https://s.youtube.com/api/stats/playback?docid=abc&len=200"],
            "videostatsWatchtimeUrl": ["baseUrl": "https://s.youtube.com/api/stats/watchtime?docid=abc&len=200"],
        ]]
        let tracking = try #require(YTMClient.tracking(player))
        #expect(tracking.playback.path == "/api/stats/playback")
        #expect(tracking.watchtime?.path == "/api/stats/watchtime")
        #expect(YTMClient.tracking([:]) == nil, "an app client's answer, or signed out: nothing to report")
    }

    @Test func pingsCarryTheNonceAndPosition() throws {
        let base = try #require(URL(string: "https://s.youtube.com/api/stats/watchtime?docid=abc&cmt=0&len=200"))
        let url = try #require(YTMClient.ping(base, cpn: "n0nce", played: 31.5, watched: true))
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items == ["docid": "abc", "len": "200", "ver": "2", "c": "WEB_REMIX", "cpn": "n0nce",
                          "cmt": "31.500", "st": "0", "et": "31.500"], "its own cmt replaced, not doubled")
    }
}
