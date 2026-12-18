import Foundation
import Testing
@testable import YTMKit
@testable import Neiro

/// Songs put in the account's own playlist from its page (dragged, or a suggestion's +): they show at once where
/// they were let go, and the page loads again if YouTube Music says no. Signed out here, so it always does.
@MainActor
struct PlaylistDropTests {
    private func song(_ n: Int, entry: Bool = true, seconds: Double = 60) -> Track {
        var track = Track(videoID: "v\(n)", title: "Song \(n)", artists: [BrowseLink(name: "Artist", browseID: nil)],
                          album: nil, duration: seconds, thumbnails: [], isExplicit: false)
        track.setVideoID = entry ? "e\(n)" : nil
        return track
    }

    /// The account's own playlist, holding `tracks`; the account is kept, as the songs hold it weakly.
    private func own(_ tracks: [Track]) -> (PlaylistSongs, Account) {
        var page = CollectionPage(title: "Night Drive", subtitle: "", artists: [], summary: nil, thumbnails: [],
                                  isAlbum: false, tracks: tracks, continuation: nil)
        page.isEditable = true
        let songs = PlaylistSongs(), account = Account()
        songs.show(tracks, of: page, browseID: "VLPLnight", account: account, complete: true)
        return (songs, account)
    }

    @Test func droppedSongsShowAtOnceWhereTheyWereLetGo() {
        let (songs, account) = own([song(1), song(2), song(3)])
        songs.add([song(8, entry: false), song(9, entry: false)], before: songs.tracks[1])
        #expect(songs.tracks.map(\.videoID) == ["v1", "v8", "v9", "v2", "v3"])
        #expect(songs.tracks[1].setVideoID == nil && songs.tracks[2].setVideoID == nil,
                "no entry until YouTube Music names it")
        withExtendedLifetime(account) {}
    }

    @Test func atTheEndAndEachOnce() {
        let (songs, account) = own([song(1), song(2)])
        songs.add([song(2), song(9), song(9)], before: nil)
        #expect(songs.tracks.map(\.videoID) == ["v1", "v2", "v9"], "one already in, one twice: YouTube Music skips them")
        songs.add([song(1)], before: nil)
        #expect(songs.tracks.count == 3, "nothing new: nothing changes")
        withExtendedLifetime(account) {}
    }

    @Test func refusedThePageLoadsAgain() async {
        let (songs, account) = own([song(1)])
        let before = songs.reloads
        songs.add([song(9, entry: false)], before: nil)
        for _ in 0..<200 where songs.reloads == before { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(songs.reloads == before + 1, "the page loads again, without the song")
        #expect(account.problem != nil, "and says why")
    }

    @Test func theGapNearestThePointer() {
        let gap = { (y: CGFloat) in PlaylistRowDrop.gap(atY: y, rowHeight: 46, rows: 3) }
        #expect(gap(-20) == 0 && gap(0) == 0 && gap(22) == 0, "above the first row")
        #expect(gap(24) == 1 && gap(60) == 1, "nearer the gap under the first")
        #expect(gap(138) == 3 && gap(170) == 3, "below the last, and the room under it")
    }

    @Test func theCountAgreesWithItself() {
        let oneMin = Duration.seconds(60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        let threeMin = Duration.seconds(180).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        #expect([song(1)].summary == "1 song · \(oneMin)")
        #expect([song(1), song(2, seconds: 120)].summary == "2 songs · \(threeMin)")
    }

    @Test func editablePlaylistStillKeepsCardWhenATrackLacksEntryID() {
        let tracks = [song(1, entry: true), song(2, entry: false)]
        let (songs, account) = own(tracks)
        #expect(songs.card != nil, "editable playlist metadata and sort remain accessible")
        #expect(!songs.canShape, "manual row moves stay disabled until every row has a setVideoID")
        withExtendedLifetime(account) {}
    }
}
