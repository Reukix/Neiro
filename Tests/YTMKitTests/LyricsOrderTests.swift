import Testing
@testable import YTMKit

/// Settings › Lyrics › Source: which source's lyrics show, given what each one has. Placeholder words only.
@Suite struct LyricsOrder {
    struct Offline: Error {}

    static let timed = lyrics("YouTube Music timed", synced: true)
    static let plain = lyrics("YouTube Music plain", synced: false)
    static let synced = lyrics("LRCLib synced", synced: true)
    static let lrcPlain = lyrics("LRCLib plain", synced: false)

    static func lyrics(_ source: String, synced: Bool) -> Lyrics {
        Lyrics(lines: [Lyrics.Line(text: "[Lyric line 1]", start: synced ? 1 : nil)], source: source)
    }

    /// The source of the lyrics chosen when YouTube Music has `timed` and `plain` and LRCLib has `lrclib`.
    func pick(_ preference: LyricsPreference, timed: Lyrics?, plain: Lyrics?, lrclib: Lyrics?) async throws -> String? {
        try await YTMClient.bestLyrics(preferring: preference, timed: { timed }, plain: { plain },
                                       lrclib: { lrclib })?.source
    }

    @Test func automatic() async throws {
        #expect(try await pick(.automatic, timed: Self.timed, plain: Self.plain, lrclib: Self.synced)
                == "YouTube Music timed")
        #expect(try await pick(.automatic, timed: nil, plain: Self.plain, lrclib: Self.synced) == "LRCLib synced")
        #expect(try await pick(.automatic, timed: nil, plain: Self.plain, lrclib: Self.lrcPlain)
                == "YouTube Music plain")
        #expect(try await pick(.automatic, timed: nil, plain: nil, lrclib: Self.lrcPlain) == "LRCLib plain")
        #expect(try await pick(.automatic, timed: nil, plain: nil, lrclib: nil) == nil)
        let first = try await YTMClient.bestLyrics(preferring: .automatic, timed: { Self.timed }, plain: { nil },
                                                   lrclib: { Issue.record("LRCLib asked"); return nil })
        #expect(first?.source == "YouTube Music timed", "timed lyrics found: LRCLib isn't asked")
    }

    @Test func lrclibFirst() async throws {
        #expect(try await pick(.lrclib, timed: Self.timed, plain: Self.plain, lrclib: Self.synced) == "LRCLib synced")
        #expect(try await pick(.lrclib, timed: Self.timed, plain: Self.plain, lrclib: Self.lrcPlain)
                == "YouTube Music timed", "synced from either source beats plain from the first")
        #expect(try await pick(.lrclib, timed: nil, plain: Self.plain, lrclib: Self.lrcPlain) == "LRCLib plain")
        #expect(try await pick(.lrclib, timed: nil, plain: Self.plain, lrclib: nil) == "YouTube Music plain")
        let first = try await YTMClient.bestLyrics(
            preferring: .lrclib, timed: { Issue.record("YouTube Music asked"); return nil },
            plain: { Issue.record("YouTube Music asked"); return nil }, lrclib: { Self.synced })
        #expect(first?.source == "LRCLib synced", "LRCLib synced: YouTube Music isn't asked")
    }

    @Test func youTubeMusicOnly() async throws {
        #expect(try await pick(.youTubeMusic, timed: Self.timed, plain: Self.plain, lrclib: nil) == "YouTube Music timed")
        #expect(try await pick(.youTubeMusic, timed: nil, plain: Self.plain, lrclib: nil) == "YouTube Music plain")
        let none = try await YTMClient.bestLyrics(preferring: .youTubeMusic, timed: { nil }, plain: { nil },
                                                  lrclib: { Issue.record("LRCLib asked"); return Self.synced })
        #expect(none == nil, "LRCLib is never asked")
    }

    /// A source that fails is passed over; YouTube Music's failure shows only when nothing turned up.
    @Test(arguments: LyricsPreference.allCases)
    func failures(_ preference: LyricsPreference) async throws {
        let found = try await YTMClient.bestLyrics(preferring: preference, timed: { throw Offline() },
                                                   plain: { Self.plain }, lrclib: { throw Offline() })
        #expect(found?.source == "YouTube Music plain")
        await #expect(throws: Offline.self) {
            try await YTMClient.bestLyrics(preferring: preference, timed: { nil }, plain: { throw Offline() },
                                           lrclib: { throw Offline() })
        }
    }
}
