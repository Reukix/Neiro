import Foundation
import Testing
@testable import YTMKit

/// Timed lyrics: YouTube Music's (as the Android app gets them) and LRCLib's. The fixtures are real
/// responses with every line's words replaced by placeholders; never real lyrics.
@Suite struct LyricsParsing {
    @Test func youTubeMusicTimed() throws {
        let lyrics = try #require(Pages.timedLyrics(try fixture("timed_lyrics")))
        #expect(lyrics.isSynced)
        #expect(lyrics.lines.count == 54)
        #expect(lyrics.lines[0] == Lyrics.Line(text: "[Lyric line 1]", start: 0.08))
        #expect(lyrics.lines[1].start == 7.15)
        #expect(lyrics.lines.last?.start == 343.24)
        #expect(lyrics.source == "Source: Musixmatch")
        #expect(Pages.timedLyrics(try fixture("lyrics")) == nil, "the web client's page has no timings")
    }

    @Test func lrclibSynced() throws {
        let lyrics = try #require(Pages.lrclib(try fixture("lrclib")))
        #expect(lyrics.isSynced)
        #expect(lyrics.lines.count == 56)
        #expect(lyrics.lines[0] == Lyrics.Line(text: "[Lyric line 1]", start: 0.15))
        #expect(lyrics.lines.last == Lyrics.Line(text: "", start: 349.14), "a timed empty line is a pause")
        #expect(lyrics.lines.filter(\.text.isEmpty).count == 6)
        #expect(lyrics.source == "LRCLib")
    }

    @Test func lrclibPlainAndInstrumental() throws {
        let plain = try #require(Pages.lrclib(try JSON(data: Data(#"""
            {"instrumental": false, "plainLyrics": "[Lyric line 1]\n\n[Lyric line 2]\n", "syncedLyrics": null}
            """#.utf8))))
        #expect(!plain.isSynced)
        #expect(plain.lines.map(\.text) == ["[Lyric line 1]", "", "[Lyric line 2]"])
        #expect(Pages.lrclib(try fixture("lrclib_instrumental")) == nil, "instrumental: no lyrics")
    }

    @Test func lrc() {
        let lines = Pages.lrc("""
            [ar:Artist]
            [offset:+100]
            [00:01.50] [Lyric line 1]
            [01:02.505]  [Lyric line 2]
            [00:10.00][01:30.25] [Lyric line 3]
            [02:00.00]
            untimed
            """)
        #expect(lines == [
            Lyrics.Line(text: "[Lyric line 1]", start: 1.5),
            Lyrics.Line(text: "[Lyric line 3]", start: 10),
            Lyrics.Line(text: "[Lyric line 2]", start: 62.505),
            Lyrics.Line(text: "[Lyric line 3]", start: 90.25),
            Lyrics.Line(text: "", start: 120),
        ])
        #expect(Pages.lrc("").isEmpty)
    }

    @Test func lrcSupportsColonFractionsCommaBOMAndInlineTags() {
        let lines = Pages.lrc("""
            \u{FEFF}[00:01:50] Colon centiseconds
             [ 00:03:125 ] Colon milliseconds
            [00:05,25] Comma decimal
            [00:10.00] [00:20.00] <00:10.00>Enhanced <00:10.50>line
            """)
        #expect(lines == [
            Lyrics.Line(text: "Colon centiseconds", start: 1.5),
            Lyrics.Line(text: "Colon milliseconds", start: 3.125),
            Lyrics.Line(text: "Comma decimal", start: 5.25),
            Lyrics.Line(text: "Enhanced line", start: 10),
            Lyrics.Line(text: "Enhanced line", start: 20),
        ])
    }

    @Test func currentLine() {
        let lyrics = Lyrics(lines: [1, 5, 9].map { Lyrics.Line(text: "", start: $0) }, source: nil)
        #expect(lyrics.line(at: 0) == nil, "before the first line")
        #expect(lyrics.line(at: 1) == 0)
        #expect(lyrics.line(at: 4.99) == 0)
        #expect(lyrics.line(at: 5) == 1)
        #expect(lyrics.line(at: 600) == 2, "the last line holds to the end")
    }

    @Test func androidMusicRequest() throws {
        let web = WebConfig(version: "1.2", visitorData: "VD", fetchedAt: .now)
        let context = RequestContext(hl: "en", gl: "US", timeZone: .gmt)
        let request = YTMClient.innerTubeRequest("browse", ["browseId": "MPLYt_x"], client: .androidMusic,
                                                 web: web, context: context)
        #expect(request.url?.absoluteString == "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false")
        #expect(request.value(forHTTPHeaderField: "X-YouTube-Client-Name") == "21")
        #expect(request.value(forHTTPHeaderField: "X-YouTube-Client-Version") == "7.27.52")
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("com.google.android.apps.youtube.music/") == true)
        let client = try JSON(data: try #require(request.httpBody))["context"]["client"]
        #expect(client["clientName"] == "ANDROID_MUSIC" && client["clientVersion"] == "7.27.52")
        #expect(client["osName"] == "Android" && client["androidSdkVersion"] == 30, "the app's device fields")
    }
}

extension Live {
    /// Three requests, no account. Asserts shapes only, never what the lyrics say.
    @Test func timedLyrics() async throws {
        let id = try #require(try await live.watchNext(videoID: liveSong).lyricsID)
        let timed = try #require(try await live.timedLyrics(id))
        #expect(timed.isSynced && timed.lines.count > 10)
        let lrclib = try await live.lrclibLyrics(title: "Bohemian Rhapsody", artist: "Queen",
                                                 album: "A Night at the Opera", duration: 354)
        #expect(lrclib?.isSynced == true)
    }
}
