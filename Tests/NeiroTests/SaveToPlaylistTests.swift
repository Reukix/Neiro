import Testing
import YTMKit
@testable import Neiro

struct SaveToPlaylistTests {
    private func card(_ id: String, _ subtitle: String = "") -> PlaylistCard {
        PlaylistCard(browseID: "VL" + id, title: id, subtitle: subtitle, thumbnails: [], isEditable: true)
    }

    /// The one used last goes first, once; ten are kept.
    @Test func recentsNewestFirst() {
        var recents = RecentPlaylists()
        for id in ["VLa", "VLb", "VLc", "VLa"] { recents.use(id) }
        #expect(recents.ids == ["VLa", "VLc", "VLb"])
        for n in 0..<20 { recents.use("VL\(n)") }
        #expect(recents.ids.count == RecentPlaylists.kept)
        #expect(recents.ids.first == "VL19")
    }

    /// Up to three of the account's own, most recent first; the rest in YouTube Music's order. One that's
    /// gone (deleted, or not the account's) is skipped and the next takes its place.
    @Test func recentThenTheRest() {
        let own = ["a", "b", "c", "d", "e"].map { card($0) }
        let (recent, rest) = RecentPlaylists(["VLd", "VLgone", "VLb", "VLe", "VLa"]).split(own)
        #expect(recent.map(\.title) == ["d", "b", "e"])
        #expect(rest.map(\.title) == ["a", "c"])
        let (none, all) = RecentPlaylists().split(own)
        #expect(none.isEmpty && all == own)
    }

    /// No answer from YouTube yet: no checkmarks. Its answer lags behind an edit made here, so the edit wins.
    @Test func editsOverYouTubesAnswer() {
        var held = PlaylistHoldings()
        #expect(!held.holds("PLa"))
        held.edits["PLa"] = true
        #expect(held.holds("PLa"), "added here, before YouTube answers")
        held.youTube = ["PLb"]
        #expect(held.holds("PLa"), "YouTube hasn't caught up with the add")
        #expect(held.holds("PLb"))
        held.edits["PLb"] = false
        #expect(!held.holds("PLb"), "taken out here")
        #expect(!held.holds("PLc"))
    }

    @Test func songCountFromTheSubtitle() {
        #expect(card("a", "Owner One • 10 songs").songCount == 10)
        #expect(card("a", "Owner One • 1 song").songCount == 1)
        #expect(card("a", "Owner One • 1,234 songs").songCount == 1234)
        #expect(card("a", "Owner One").songCount == nil)
        #expect(card("PLx").playlistID == "PLx", "without VL")
    }

    private func song(_ id: String) -> QueueItem { QueueItem(videoID: id, title: id, artist: "") }

    /// Asked about with others, YouTube names only the playlists holding all of them: those are added to what's
    /// known of each, not put in its place. Asked about alone, its answer is the whole of it.
    @Test func holdingsHeardWithOthers() {
        var held = PlaylistHoldings()
        held.heard(["PLa", "PLb"], alone: true)
        held.heard(["PLc"], alone: false)
        #expect(held.youTube == ["PLa", "PLb", "PLc"])
        held.heard(["PLd"], alone: true)
        #expect(held.youTube == ["PLd"])
        var fresh = PlaylistHoldings()
        fresh.heard([], alone: false)
        #expect(fresh.youTube == [], "an answer, if one with no checkmarks")
    }

    /// Save Queue as Playlist: every song once, in the queue's order, titled as the queue is.
    @Test func queueAsPlaylist() {
        let queue = ["a", "b", "a", "c", "b"].map(song)
        let request = NewPlaylistRequest.queue(queue, source: "Night Drive")
        #expect(request.songs.map(\.videoID) == ["a", "b", "c"])
        #expect(request.title == "Night Drive")
        #expect(request.isQueue)
        #expect(NewPlaylistRequest.queue(queue, source: nil).title.isEmpty)
        let long = (0..<6000).map { song("v\($0)") }
        #expect(NewPlaylistRequest.queue(long, source: nil).songs.count == NewPlaylistRequest.mostSongs)
    }

    /// The banner and VoiceOver: one song says where it went, several how many.
    @Test func changeWording() {
        let one = PlaylistChange(kind: .added, songs: [song("a")], playlist: "Night Drive")
        let four = PlaylistChange(kind: .added, songs: ["a", "b", "c", "d"].map(song), playlist: "Night Drive")
        #expect(one.announcement == "Added to Night Drive")
        #expect(four.announcement == "Added 4 songs to Night Drive")
        #expect(PlaylistChange(kind: .removed, songs: four.songs, playlist: "Gym").announcement
                == "Removed 4 songs from Gym")
        #expect(PlaylistChange(kind: .saved, songs: one.songs, playlist: "Gym").announcement == "Saved 1 song to Gym")
        #expect(PlaylistChange(kind: .alreadyIn, songs: four.songs, playlist: "Gym").announcement == "Already in Gym")
        #expect(!PlaylistChange(kind: .saved, songs: four.songs, playlist: "Gym").canUndo)
        #expect(four.canUndo)
    }
}
