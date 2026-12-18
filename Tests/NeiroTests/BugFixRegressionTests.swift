import Foundation
import Testing
@testable import Neiro

@MainActor
@Suite(.serialized)
struct BugFixRegressionTests {
    private enum DummyError: Error { case transient }

    @Test func playingEmptyQueueClearsIndexWithoutCrashing() {
        let player = Player(resolve: { _ in throw CancellationError() })
        player.autoplay = false
        player.play([Self.item("a"), Self.item("b")])
        #expect(player.index == 0)

        player.play([])
        #expect(player.queue.isEmpty)
        #expect(player.index == nil)
        #expect(player.current == nil)
        #expect(!player.isPlaying)
        #expect(player.position == 0)
        #expect(player.duration == 0)
    }

    @Test func seekWithoutLoadedItemDoesNotLeakSeekingCount() {
        let player = Player(resolve: { _ in throw CancellationError() })
        player.autoplay = false
        player.play([Self.item("a")])
        // Resolve fails with CancellationError, so currentItem stays nil.
        player.seek(to: 42)
        #expect(player.position == 42)

        // Starting another track resets cleanly and does not remain stuck seeking.
        player.play([Self.item("b")])
        #expect(player.index == 0)
        #expect(player.position == 0)
    }

    @Test func autoplayRecoversAfterTransientRadioError() async throws {
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func next() -> Int {
                lock.withLock {
                    value += 1
                    return value
                }
            }
        }

        let calls = Counter()
        let player = Player(
            resolve: { _ in throw CancellationError() },
            radio: { _ in
                if calls.next() == 1 {
                    throw DummyError.transient
                }
                return Player.RadioSongs(items: [Self.item("r1"), Self.item("r2")], more: nil)
            }
        )
        player.play([Self.item("seed")])
        player.autoplay = true

        // Wait for the first (failing) attempt to finish.
        try await Task.sleep(for: .milliseconds(200))
        #expect(player.queue.map(\.videoID) == ["seed"])

        // A subsequent topUp should retry and succeed instead of staying permanently disabled.
        player.topUp()
        let deadline = Date.now.addingTimeInterval(3)
        while player.queue.count < 3 && Date.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(player.queue.map(\.videoID) == ["seed", "r1", "r2"])
    }

    @Test func addToQueueUnderRepeatAllPlaysNewTrackBeforeWrapping() {
        let player = Player(resolve: { _ in throw CancellationError() })
        player.autoplay = false
        player.play([Self.item("a"), Self.item("b")], startingAt: 1)
        player.repeatMode = .all

        player.addToQueue([Self.item("c")])
        #expect(player.queue.map(\.videoID) == ["a", "b", "c"])

        player.trackEnded()
        #expect(player.index == 2)
        #expect(player.current?.videoID == "c")
    }

    nonisolated private static func item(_ id: String) -> QueueItem {
        QueueItem(videoID: id, title: id, artist: "")
    }
}
