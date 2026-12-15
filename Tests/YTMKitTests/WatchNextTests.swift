import Testing
@testable import YTMKit

/// Now Playing's Lyrics and Related tabs. The lyrics fixture's text is placeholder lines, never real lyrics.
@Suite struct WatchNextParsing {
    @Test func tabIDs() throws {
        let ids = Pages.watchNext(try fixture("watch_next"))
        #expect(ids.lyricsID == "MPLYt_eEpQf8QskKl-11")
        #expect(ids.relatedID == "MPTRt_eEpQf8QskKl-11")
    }

    @Test func unselectableLyrics() throws {
        let ids = Pages.watchNext(try fixture("watch_next_no_lyrics"))
        #expect(ids.lyricsID == nil, "an unselectable Lyrics tab means there are none")
        #expect(ids.relatedID == "MPTRt_3pWEuohau4G")
    }

    @Test func lyrics() throws {
        let lyrics = try #require(Pages.lyrics(try fixture("lyrics")))
        #expect(lyrics.lines.count == 7)
        #expect(lyrics.lines.first?.text == "[Lyric line 1]")
        #expect(lyrics.lines[3].text == "", "an empty line between verses")
        #expect(!lyrics.isSynced && lyrics.line(at: 60) == nil, "WEB_REMIX's are untimed")
        #expect(lyrics.source == "Source: Musixmatch")
        #expect(Pages.lyrics(try fixture("lyrics_none")) == nil, "\"Lyrics not available\" is no lyrics")
    }

    @Test func related() throws {
        let page = Pages.related(try fixture("related"))
        #expect(page.shelves.map(\.title) == [
            "You might also like", "Recommended playlists", "Other performances", "Similar artists", "Queen",
        ])
        guard case .track(let song) = page.shelves[0].items.first else { Issue.record("not a track"); return }
        #expect(song.videoID == "FsfDz6jXZ6s")
        #expect(song.title == "Bicycle Race")
        #expect(!song.isVideo)
        guard case .playlist(let playlist) = page.shelves[1].items.first else { Issue.record("not a playlist"); return }
        #expect(playlist.browseID == "VLPLWaSIq5kW27sT7BMqMmPVzjWFvnxHpBC_")
        #expect(page.shelves[2].items.compactMap(\.video) == ["rfUEstWJUkA", "it1XzEvY7Tg"])
        guard case .artist(let artist) = page.shelves[3].items.first else { Issue.record("not an artist"); return }
        #expect(artist.browseID == "UCjymketYSQefUpvDHpPB1_w")
        guard case .album(let album) = page.shelves[4].items.first else { Issue.record("not an album"); return }
        #expect(album.browseID == "MPREb_pH4X9MRAHue")
        #expect(page.about == "[About the artist]")
    }
}

private extension ShelfItem {
    /// A video's id; nil for songs and cards.
    var video: String? { if case .track(let t) = self, t.isVideo { t.videoID } else { nil } }
}

extension Live {
    /// Three requests: the song's tabs, then each page. Asserts shapes only, never what the lyrics say.
    @Test func lyricsAndRelated() async throws {
        let ids = try await live.watchNext(videoID: liveSong)
        let lyrics = try await live.lyrics(try #require(ids.lyricsID))
        #expect((lyrics?.lines.count ?? 0) > 10)
        #expect(lyrics?.source?.isEmpty == false)
        let related = try await live.related(try #require(ids.relatedID))
        #expect(related.shelves.count >= 3)
        #expect(related.about != nil)
    }
}
