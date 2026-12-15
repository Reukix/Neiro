import Foundation
import Testing
@testable import YTMKit
@testable import Neiro

/// Neiro's database: what was playing at quit comes back paused where it was, and Recently played
/// keeps what was played from, newest first, each once.
@MainActor
struct SavedQueueTests {
    @Test func opensOnTheLastSongPausedWhereItWas() throws {
        let database = try AppDatabase()
        var items = ["a", "b", "c"].map { QueueItem(videoID: $0, title: $0, artist: "", duration: 200) }
        items[2].isAutoplay = true
        try database.saveQueue(SavedQueue(items: items, index: 1, position: 42, source: "Liked Songs"))

        let player = Player(resolve: { _ in throw CancellationError() })
        player.restore(try #require(try database.savedQueue()))
        #expect(player.queue.map(\.videoID) == ["a", "b", "c"] && player.queue[2].isAutoplay)
        #expect(player.current?.videoID == "b" && player.position == 42 && player.duration == 200)
        #expect(player.source == "Liked Songs" && !player.isPlaying, "it waits for Play")

        try database.saveQueue(nil)
        #expect(try database.savedQueue() == nil, "nothing playing at quit: nothing to open on")
    }

    /// A stream on air opens showing LIVE, before Play loads it, and stays so through the next quit.
    @Test func aLiveStreamOpensLive() throws {
        let database = try AppDatabase()
        var items = ["live", "song"].map { QueueItem(videoID: $0, title: $0, artist: "") }
        items[0].isLive = true
        try database.saveQueue(SavedQueue(items: items, index: 0, position: 1383, source: nil))

        let player = Player(resolve: { _ in throw CancellationError() })
        player.restore(try #require(try database.savedQueue()))
        #expect(player.isLive)
        #expect(player.saved?.items.map(\.isLive) == [true, nil])
    }

    @Test func recentlyPlayedKeepsEachOnceNewestFirst() throws {
        let database = try AppDatabase()
        let recent = RecentlyPlayed()
        recent.load(from: database)
        let album = ShelfItem.album(AlbumCard(browseID: "MPREb_1", title: "Endless", subtitle: "Album • Marsh",
                                              artists: [], thumbnails: [], isExplicit: false))
        let playlist = ShelfItem.playlist(PlaylistCard(browseID: "VLPL1", title: "Focus", subtitle: "Playlist",
                                                       thumbnails: []))
        recent.add(album)
        recent.add(playlist)
        recent.add(album)
        #expect(recent.items.map(\.id) == [album.id, playlist.id])

        let reopened = RecentlyPlayed()
        reopened.load(from: database)
        #expect(reopened.items == recent.items, "it's there after a relaunch")

        for n in 0..<RecentlyPlayed.limit { recent.add(.playlist(PlaylistCard(browseID: "VL\(n)", title: "", subtitle: "", thumbnails: []))) }
        reopened.load(from: database)
        #expect(recent.items.count == RecentlyPlayed.limit && reopened.items == recent.items, "the oldest go")
    }
}

/// What a click puts in Recently played: the playlist or artist it played from, else the song (an
/// album's too); nothing for a pause.
@MainActor
struct RecordingTests {
    @Test func recordsThePageElseTheSongAndNotAPause() {
        let player = Player(resolve: { _ in throw CancellationError() })
        player.volume = 0
        let songs = ["a", "b"].map {
            Track(videoID: $0, title: $0, artists: [], album: nil, duration: nil, thumbnails: [], isExplicit: false)
        }
        let album = ShelfItem.album(AlbumCard(browseID: "MPREb_1", title: "Endless", subtitle: "Album",
                                              artists: [], thumbnails: [], isExplicit: false))
        TrackActions.play(songs, from: songs[0], on: player)
        #expect(player.recent.items.map(\.id) == [ShelfItem.track(songs[0]).id])
        TrackActions.play(songs, from: songs[0], on: player)   // the playing song: a pause, not a play
        #expect(player.recent.items.count == 1)
        TrackActions.play(songs, from: songs[1], on: player, origin: album)
        #expect(player.recent.items.map(\.id) == [ShelfItem.track(songs[1]).id, ShelfItem.track(songs[0]).id],
                "from an album, the song")
        let playlist = ShelfItem.playlist(PlaylistCard(browseID: "VL1", title: "Mix", subtitle: "", thumbnails: []))
        TrackActions.play(songs, from: songs[0], on: player, origin: playlist)
        #expect(player.recent.items.first?.id == playlist.id, "from a playlist, the playlist")
    }
}

/// Each account keeps its own Recently played, and gets it back after signing in again.
@MainActor
struct RecentlyPlayedAccountTests {
    @Test func eachAccountKeepsItsOwn() throws {
        let database = try AppDatabase()
        let recent = RecentlyPlayed()
        recent.load(from: database)
        let card = { (id: String) in ShelfItem.playlist(PlaylistCard(browseID: id, title: id, subtitle: "", thumbnails: [])) }
        recent.scope(to: "one")
        recent.add(card("VL1"))
        recent.scope(to: "two")
        #expect(recent.items.isEmpty, "another account starts with its own, empty")
        recent.add(card("VL2"))
        recent.scope(to: "")
        #expect(recent.items.isEmpty, "signed out has its own too")
        recent.scope(to: "one")
        #expect(recent.items.map(\.id) == [card("VL1").id], "signing back in brings it back")
    }
}
