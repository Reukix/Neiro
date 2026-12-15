import Foundation
import Testing
@testable import YTMKit

/// Shaping the account's own playlists. As in `PlaylistEdits`, the bodies are checked here and the answers are
/// minimal hand-made shapes (from live ones, read but not kept: they are the account's).
@Suite struct PlaylistBuilding {
    /// A block moved before an entry goes in its order; to the end, it has no successor.
    @Test func moveBody() {
        let moves = [PlaylistMove(entry: "s1", before: "s9"), PlaylistMove(entry: "s2", before: "s9")]
        let before = YTMClient.moveBody(playlistID: "VLPLabc", moves: moves)
        #expect(JSON.object(before) == [
            "playlistId": "PLabc",
            "actions": [
                ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": "s1", "movedSetVideoIdSuccessor": "s9"],
                ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": "s2", "movedSetVideoIdSuccessor": "s9"],
            ],
        ])
        #expect(YTMClient.moveBody(playlistID: "PLabc", moves: [PlaylistMove(entry: "s1", before: nil)])["actions"]
                == [["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": "s1"]])
    }

    /// The moves that reorder a playlist, played out one by one, give the new order, and few of them.
    @Test(arguments: [
        ("ABCDE", "ACEBD", 2),   // two rows dragged to the end
        ("ABCDE", "BACDE", 1),   // one row up
        ("ABCDE", "ABCDE", 0),   // nowhere
        ("ABCDE", "EDCBA", 4),   // sorted the other way
        ("ABCDE", "DABCE", 1),   // one row to the top
        ("ABCDE", "BCDEA", 1),   // the top row to the bottom
        ("ABCDEF", "ADEBCF", 2), // a block of two down
    ])
    func moves(old: String, new: String, count: Int) {
        let (old, new) = (old.map(String.init), new.map(String.init))
        let moves = YTMClient.moves(from: old, to: new)
        var order = old
        for move in moves {
            order.removeAll { $0 == move.entry }
            order.insert(move.entry, at: move.before.flatMap { order.firstIndex(of: $0) } ?? order.endIndex)
        }
        #expect(order == new)
        #expect(moves.count == count)
    }

    /// An entry goes by its id, so a song in twice loses only that one; a song without one goes wherever it is.
    @Test func removeEntriesBody() {
        var listed = Track(videoID: "v1", title: "", artists: [], album: nil, duration: nil, thumbnails: [],
                           isExplicit: false)
        listed.setVideoID = "s1"
        let bare = Track(videoID: "v2", title: "", artists: [], album: nil, duration: nil, thumbnails: [],
                         isExplicit: false)
        #expect(YTMClient.removeEntriesBody(playlistID: "PLabc", songs: [listed, bare])["actions"] == [
            ["action": "ACTION_REMOVE_VIDEO", "removedVideoId": "v1", "setVideoId": "s1"],
            ["action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID", "removedVideoId": "v2"],
        ])
    }

    /// Only what's given changes; `<` and `>` go, as when making one.
    @Test func editBody() {
        #expect(YTMClient.editBody(playlistID: "PLabc", title: "Night <Drive>", description: nil, privacy: nil)
                == ["playlistId": "PLabc", "actions": [["action": "ACTION_SET_PLAYLIST_NAME", "playlistName": "Night Drive"]]])
        #expect(YTMClient.editBody(playlistID: "PLabc", title: nil, description: "", privacy: .unlisted)["actions"] == [
            ["action": "ACTION_SET_PLAYLIST_DESCRIPTION", "playlistDescription": ""],
            ["action": "ACTION_SET_PLAYLIST_PRIVACY", "playlistPrivacy": "UNLISTED"],
        ])
    }

    /// A move or remove that doesn't say it was made is refused: nothing reloads to show it wasn't.
    @Test func confirm() {
        #expect(throws: Never.self) { try YTMClient.confirm(["status": "STATUS_SUCCEEDED"]) }
        #expect(throws: EditRefused.self) { try YTMClient.confirm([:]) }
        #expect(throws: EditRefused.self) { try YTMClient.confirm(["status": "STATUS_FAILED"]) }
    }

    /// The account's own playlist (`own_playlist`: a real one, cut to three songs, every name and id a placeholder)
    /// has an edit header: who sees it, YouTube Music's Sort menu, and its suggestions' token.
    @Test func ownPlaylistPage() throws {
        let page = try #require(Pages.collection(try fixture("own_playlist"), browseID: "VLPLplaylist0001"))
        #expect(page.title == "Night Drive")
        #expect(page.isEditable && page.privacy == .private && page.description == nil)
        #expect(page.suggestions == "SCRUBBED_TOKEN_13")
        #expect(page.tracks.map(\.title) == ["Song 1", "Song 2", "Song 3"])
        #expect(page.tracks.allSatisfy { $0.setVideoID != nil }, "each row is an entry, to move or take out")
        #expect(page.sorts.map(\.title) == ["Top voted", "Manual ordering", "Newest first", "Oldest first", "Title",
                                             "Artist", "Album"])
        #expect(page.sorts.filter(\.isSelected).map(\.title) == ["Manual ordering"])
        #expect(page.sorts.filter(\.isManual).map(\.title) == ["Manual ordering"], "not Top voted, order 6")
        let artist = try #require(page.sorts.first { $0.title == "Artist" })
        #expect(artist.edit["actions"]?[0]["action"].string == "ACTION_SET_PLAYLIST_DYNAMIC_SORT_PREFERENCE")
        #expect(artist.edit["actions"]?[0]["playlistDynamicSortPreference"].int == 2)
    }

    /// Someone else's playlist (`playlist_described`: YouTube Music's own, cut to three songs) isn't editable, and
    /// its description is the header's description shelf.
    @Test func describedPlaylist() throws {
        let page = try #require(Pages.collection(try fixture("playlist_described"), browseID: "VLRDCLAK5uy_x"))
        #expect(!page.isEditable && page.sorts.isEmpty && page.suggestions == nil)
        #expect(page.description?.hasPrefix("Stress-free tunes.") == true)
    }

    /// Suggestions come first in the page's second column, then on their own after each Refresh: both real ones, cut
    /// to three songs, with placeholders for names and ids.
    @Test func suggestions() throws {
        let first = Pages.suggestions(try fixture("playlist_suggestions"))
        #expect(first.tracks.count == 3 && first.tracks.allSatisfy { !$0.videoID.isEmpty && !$0.artists.isEmpty })
        #expect(first.refresh == "SCRUBBED_TOKEN_26")
        let again = Pages.suggestions(try fixture("playlist_suggestions_refresh"))
        #expect(again.tracks.count == 3 && again.refresh == "SCRUBBED_TOKEN_40")
        #expect(Set(again.tracks.map(\.videoID)).isDisjoint(with: first.tracks.map(\.videoID)), "a new handful")
    }

    /// A playlist deleted on YouTube Music (`gone`: the real answer for one, its tracking token left out) has no page,
    /// only a note not to index it; a real page is never taken for that.
    @Test func gonePage() throws {
        #expect(Pages.isGone(try fixture("gone")))
        for page in ["own_playlist", "playlist_described", "artist", "album"] {
            #expect(!Pages.isGone(try fixture(page)), "\(page) is there")
        }
    }
}
