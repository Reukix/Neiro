import Foundation
import Testing
@testable import YTMKit
@testable import Neiro

struct MenuBarDisplayTests {
    private static let song = QueueItem(videoID: "abc", title: "Bohemian Rhapsody", artist: "Queen", duration: 354)

    @Test func iconOnlyShowsNoText() {
        #expect(MenuBarDisplay.text(mode: .iconOnly, song: Self.song, isPlaying: true, lyrics: nil, position: 10) == nil)
    }

    @Test func titleModeShowsTruncatedTitle() {
        let longSong = QueueItem(videoID: "x", title: "一首非常非常非常非常非常非常非常长名字的日系治愈纯音乐歌曲", artist: "Artist")
        let shown = MenuBarDisplay.text(mode: .title, song: longSong, isPlaying: true, lyrics: nil, position: 0)
        #expect(shown != nil)
        #expect(shown?.hasSuffix("…") == true)
        #expect((shown?.count ?? 99) <= 18)
    }

    @Test func lyricsModeFollowsActiveLineAndFallsBackToTitle() {
        let lyrics = Lyrics(lines: [
            .init(text: "夜空に響く音色", start: 5),
            .init(text: "", start: 12),
            .init(text: "星が降る街角で", start: 18),
        ], source: "LRCLib")

        // Before first line: falls back to title
        #expect(MenuBarDisplay.text(mode: .lyrics, song: Self.song, isPlaying: true, lyrics: lyrics, position: 2)
                == "Bohemian Rhapsody")
        // During first line while playing: shows active lyric
        #expect(MenuBarDisplay.text(mode: .lyrics, song: Self.song, isPlaying: true, lyrics: lyrics, position: 6)
                == "夜空に響く音色")
        // During instrumental pause (empty line): falls back to title
        #expect(MenuBarDisplay.text(mode: .lyrics, song: Self.song, isPlaying: true, lyrics: lyrics, position: 13)
                == "Bohemian Rhapsody")
        // During third line while playing: shows active lyric
        #expect(MenuBarDisplay.text(mode: .lyrics, song: Self.song, isPlaying: true, lyrics: lyrics, position: 20)
                == "星が降る街角で")
        // Paused: shows title instead of frozen lyric
        #expect(MenuBarDisplay.text(mode: .lyrics, song: Self.song, isPlaying: false, lyrics: lyrics, position: 20)
                == "Bohemian Rhapsody")
        // Nothing playing: nil
        #expect(MenuBarDisplay.text(mode: .lyrics, song: nil, isPlaying: false, lyrics: lyrics, position: 0) == nil)
    }

    @Test func menuBarPrefersTranslationWhenRequested() {
        let lyrics = Lyrics(lines: [
            .init(text: "Night sky", start: 2, translation: "在广阔夜空之下"),
            .init(text: "Only original", start: 8, translation: nil),
        ], source: "NetEase Cloud Music")

        #expect(MenuBarDisplay.text(mode: .lyrics, song: Self.song, isPlaying: true, lyrics: lyrics,
                                    position: 3, preferTranslation: false) == "Night sky")
        #expect(MenuBarDisplay.text(mode: .lyrics, song: Self.song, isPlaying: true, lyrics: lyrics,
                                    position: 3, preferTranslation: true) == "在广阔夜空之下")
        #expect(MenuBarDisplay.text(mode: .lyrics, song: Self.song, isPlaying: true, lyrics: lyrics,
                                    position: 9, preferTranslation: true) == "Only original")
    }

    @MainActor
    @Test func lyricsOffsetStoreClampsAndPersists() throws {
        let defaults = try #require(UserDefaults(suiteName: "neiro-offset-\(UUID())"))
        let store = LyricsOffsetStore(defaults: defaults)
        #expect(store.offset(for: "v1") == 0)
        #expect(store.setOffset(1.5, for: "v1") == 1.5)
        #expect(store.offset(for: "v1") == 1.5)
        #expect(store.setOffset(99, for: "v1") == 15)
        #expect(store.setOffset(-99, for: "v1") == -15)
        #expect(store.setOffset(0, for: "v1") == 0)
        #expect(store.offset(for: "v1") == 0)
        #expect(LyricsOffsetStore.formatted(0) == "0.0s")
        #expect(LyricsOffsetStore.formatted(0.5) == "+0.5s")
        #expect(LyricsOffsetStore.formatted(-1.5) == "-1.5s")
    }

    @Test func lyricsCachePersistsToDiskAndClears() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "neiro-lyrics-cache-\(UUID())",
                                                                   directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let sample = Lyrics(lines: [.init(text: "Hello", start: 1.5, translation: "你好")], source: "NetEase Cloud Music")
        let key = LyricsCache.key(videoID: "vid1", preference: .automatic, preferTranslation: true)

        let cache1 = LyricsCache(directory: dir, ttl: 60)
        #expect(await cache1.get(key: key) == nil)
        await cache1.set(sample, for: key)
        #expect(await cache1.get(key: key) == .some(sample))

        // Fresh instance reads from disk.
        let cache2 = LyricsCache(directory: dir, ttl: 60)
        #expect(await cache2.get(key: key) == .some(sample))

        // Expired entry is evicted.
        #expect(await cache2.get(key: key, now: Date().addingTimeInterval(120)) == nil)

        await cache2.set(sample, for: key)
        await cache2.clear()
        #expect(await cache2.get(key: key) == nil)
    }
}
