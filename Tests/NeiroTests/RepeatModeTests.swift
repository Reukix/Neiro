import Foundation
import Testing
@testable import Neiro

@MainActor
@Suite(.serialized)
struct RepeatModeTests {
    @Test func cyclesOffAllOneOff() {
        #expect(RepeatMode.off.next == .all)
        #expect(RepeatMode.all.next == .one)
        #expect(RepeatMode.one.next == .off)

        #expect(!RepeatMode.off.isActive)
        #expect(RepeatMode.all.isActive)
        #expect(RepeatMode.one.isActive)

        #expect(RepeatMode.off.symbol == "repeat")
        #expect(RepeatMode.all.symbol == "repeat")
        #expect(RepeatMode.one.symbol == "repeat.1")
    }

    @Test func repeatOneReplaysCurrentTrackOnNaturalEndButManualNextAdvances() {
        let player = Player(resolve: { _ in throw CancellationError() })
        player.autoplay = false
        player.play(["a", "b", "c"].map(Self.item))
        player.repeatMode = .one

        #expect(player.index == 0)
        player.trackEnded()
        #expect(player.index == 0, "natural track end repeats only the current track")
        #expect(player.isPlaying)

        player.next()
        #expect(player.index == 1, "manual Next still advances to the next track")

        player.trackEnded()
        #expect(player.index == 1, "Repeat One continues repeating the newly active track")
    }

    @Test func repeatAllWrapsAtEndOfQueueAndRepeatOffStops() {
        let player = Player(resolve: { _ in throw CancellationError() })
        player.autoplay = false
        player.play(["a", "b"].map(Self.item), startingAt: 1)

        player.repeatMode = .all
        player.trackEnded()
        #expect(player.index == 0, "Repeat All wraps to the start of the queue")

        player.start(1)
        player.repeatMode = .off
        player.trackEnded()
        #expect(player.index == 1)
        #expect(!player.isPlaying, "Repeat Off stops at the end of the queue")
    }

    @Test func repeatOneSuppressesAutoplayTopUpUntilTurnedOff() async throws {
        let player = Player(resolve: { _ in throw CancellationError() },
                            radio: { _ in Player.RadioSongs(items: [Self.item("r1"), Self.item("r2")], more: nil) })
        player.repeatMode = .one
        player.autoplay = true
        player.play([Self.item("x")])
        try await Task.sleep(for: .milliseconds(250))
        #expect(player.queue.map(\.videoID) == ["x"], "Autoplay does not top up while Repeat One is active")

        player.repeatMode = .off
        let deadline = Date.now.addingTimeInterval(3)
        while player.queue.count < 3 && Date.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(player.queue.map(\.videoID) == ["x", "r1", "r2"], "turning Repeat off resumes Autoplay")
    }

    nonisolated private static func item(_ id: String) -> QueueItem {
        QueueItem(videoID: id, title: id, artist: "")
    }
}
