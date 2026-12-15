import AVFoundation
import Testing
@testable import Neiro

@MainActor
struct SoundTests {
    /// Match loudness turns a song down by its dB above YouTube's target, and never past unity up.
    @Test func loudnessLevel() {
        let on = SoundSettings()
        #expect(abs(on.level(loudnessDb: 6) - 0.5012) < 0.0001)   // 10^(-6/20)
        #expect(abs(on.level(loudnessDb: 2.12) - 0.7834) < 0.0001)
        #expect(on.level(loudnessDb: 0) == 1)
        #expect(on.level(loudnessDb: -8) == 1, "a quiet song isn't boosted: AVPlayer's volume stops at 1")
        #expect(on.level(loudnessDb: nil) == 1, "no loudness given: left as it is")
        var off = SoundSettings()
        off.matchesLoudness = false
        #expect(off.level(loudnessDb: 6) == 1)
    }

    /// The speed reaches both decks, so a fade's incoming song plays at it too, and play() starts at it.
    @Test func speedReachesBothDecks() {
        let player = Player(resolve: { _ in throw CancellationError() })
        let saved = player.sound
        defer { player.sound = saved }
        player.sound.speed = 1.25
        #expect(player.decks.allSatisfy { $0.defaultRate == 1.25 && $0.rate == 0 }, "paused decks stay paused")
    }

    @Test func lyricsTextSize() {
        #expect(LyricsTextSize.allCases.map(\.points) == [20, 24, 30])
        #expect(LyricsTextSize.medium.scaled(16) == 16, "Medium is the design's spacing")
        #expect(LyricsTextSize.large.scaled(8) == 10)
    }
}
