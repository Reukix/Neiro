import Foundation
import Testing
import YTMKit
@testable import Neiro

/// Plays real songs, silently. Opt-in: `NEIRO_LIVE=1 swift test`.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["NEIRO_LIVE"] == "1"), .serialized)
struct PlayerLiveTests {
    let client = YTMClient()

    @Test func crossfadesIntoTheNextSongNearTheEnd() async throws {
        let next = try #require(try await client.search("Queen Don't Stop Me Now", filter: .songs)
            .sections.flatMap(\.items).compactMap(\.track).first)
        let player = Player { [client] in try await client.stream(videoID: $0) }
        player.volume = 0
        player.settings.length = 3
        player.play([QueueItem(videoID: "BSTsnWoslP4", title: "Bohemian Rhapsody", artist: "Queen"), QueueItem(next)])

        try await waitUntil(20) { player.position > 0.5 }
        // YouTube's fragmented MP4 makes AVFoundation report twice the length unless we stop it at the real end.
        #expect((350...360).contains(player.duration), "duration \(player.duration)")

        try await Task.sleep(for: .seconds(3))   // the next song resolves onto the other deck
        player.seek(to: player.duration - 6)
        var sawFade = false
        try await waitUntil(15) {
            sawFade = sawFade || player.fade != nil
            return player.index == 1 && player.fade == nil
        }
        #expect(sawFade)
        #expect(player.isPlaying)
        #expect(player.position < 10)
    }

    /// Songs switched while the last is still loading: the decks are emptied off the main actor, so the switch
    /// returns at once, and the new song plays.
    @Test func switchesSongsWhileOneIsStillLoading() async throws {
        let player = Player { [client] in try await client.stream(videoID: $0) }
        player.volume = 0
        player.play([QueueItem(videoID: "BSTsnWoslP4", title: "Bohemian Rhapsody", artist: "Queen")])
        try await Task.sleep(for: .milliseconds(700))   // resolved, its bytes on their way
        let asked = Date.now
        player.play([QueueItem(videoID: "fJ9rUzIMcZQ", title: "Bohemian Rhapsody (Live Aid)", artist: "Queen"),
                     QueueItem(videoID: "HgzGwKwLmgM", title: "Don't Stop Me Now", artist: "Queen")])
        #expect(Date.now.timeIntervalSince(asked) < 0.05)
        try await waitUntil(20) { player.position > 0.5 }
        try await Task.sleep(for: .seconds(3))   // the next song readies on the other deck
        player.next()
        try await waitUntil(20) { player.index == 1 && player.fade == nil && player.position > 0.5 }
        #expect(player.isPlaying)
    }

    private func waitUntil(_ seconds: Double, _ condition: () -> Bool) async throws {
        let deadline = Date.now.addingTimeInterval(seconds)
        while !condition() {
            guard Date.now < deadline else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}
