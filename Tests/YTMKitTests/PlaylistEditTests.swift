import Foundation
import Testing
@testable import YTMKit

/// Adding a song to a playlist and making one. The bodies are built apart so they can be checked
/// here; the answers are hand-made minimal shapes, since recording real ones writes to an account.
@Suite struct PlaylistEdits {
    /// The library's own playlists carry Edit playlist in their menu (`library_playlists`: menu items
    /// as sent, scrubbed and cut to that one); a saved playlist and Liked Music don't.
    @Test func ownPlaylistsAreEditable() throws {
        let page = Pages.library(try fixture("library_playlists"))
        let editable = page.items.compactMap { item -> Bool? in if case .playlist(let p) = item { p.isEditable } else { nil } }
        #expect(editable == [false, true, false], "Liked Music, Playlist One (mine), Playlist Two (saved)")
    }

    @Test func addBody() {
        let body = YTMClient.addBody(playlistID: "VLPLabc", videoIDs: ["vid1"])
        #expect(JSON.object(body) == [
            "playlistId": "PLabc",
            "actions": [["action": "ACTION_ADD_VIDEO", "addedVideoId": "vid1", "dedupeOption": "DEDUPE_OPTION_CHECK"]],
        ], "no VL; YouTube Music checks for the song, so it's never added twice")
        #expect(YTMClient.addBody(playlistID: "PLabc", videoIDs: ["vid1"])["playlistId"] == "PLabc")
    }

    /// Several songs: one action each. With the check, any already there refuses the lot; dropping
    /// duplicates adds the rest and leaves those out, never adding one twice.
    @Test func addSeveralBody() {
        let add = { (id: String, option: String) -> JSON in
            ["action": "ACTION_ADD_VIDEO", "addedVideoId": .string(id), "dedupeOption": .string(option)]
        }
        #expect(YTMClient.addBody(playlistID: "PLabc", videoIDs: ["a", "b"])["actions"]
                == [add("a", "DEDUPE_OPTION_CHECK"), add("b", "DEDUPE_OPTION_CHECK")])
        #expect(YTMClient.addBody(playlistID: "PLabc", videoIDs: ["a", "b"], droppingDuplicates: true)["actions"]
                == [add("a", "DEDUPE_OPTION_DROP_DUPLICATE"), add("b", "DEDUPE_OPTION_DROP_DUPLICATE")])
    }

    /// 200 songs a request, as ytm-rs sends them: `playlist/create` takes the first, adds take the rest.
    @Test func batchesOf200() {
        let ids = (0..<450).map { "v\($0)" }
        #expect(YTMClient.batches(ids).map(\.count) == [200, 200, 50])
        #expect(YTMClient.batches(ids).flatMap { $0 } == ids, "in order, none lost")
        #expect(YTMClient.batches([]).isEmpty, "an empty playlist is made with none")
    }

    @Test func uniquedKeepsTheFirst() {
        #expect(["a", "b", "a", "c", "b"].uniqued(by: \.self) == ["a", "b", "c"])
    }

    @Test func holdingBody() {
        #expect(JSON.object(YTMClient.holdingBody(["a", "b"])) == ["videoIds": ["a", "b"], "excludeWatchLater": true])
    }

    @Test func createBody() {
        let body = YTMClient.createBody(title: "Road <trip>", description: "For <b>driving</b>", privacy: .unlisted,
                                        videoIDs: ["vid1"])
        #expect(JSON.object(body) == [
            "title": "Road trip", "description": "For bdriving/b", "privacyStatus": "UNLISTED", "videoIds": ["vid1"],
        ], "< and > dropped: YouTube Music fails on them")
        #expect(YTMClient.createBody(title: "Empty", description: "", privacy: .private, videoIDs: [])["videoIds"] == nil)
    }

    @Test func addAnswers() throws {
        #expect(try YTMClient.added(["status": "STATUS_SUCCEEDED"]))
        // Refused, offering the same add with the check skipped: the song is there already.
        let skip: JSON = ["playlistEditEndpoint": ["actions": [
            ["action": "ACTION_ADD_VIDEO", "addedVideoId": "vid1", "dedupeOption": "DEDUPE_OPTION_SKIP"],
        ]]]
        let toast: JSON = ["status": "STATUS_FAILED", "actions": [["addToToastAction": ["item": [
            "notificationActionRenderer": ["actionButton": ["buttonRenderer": ["command": skip]]],
        ]]]]]
        #expect(try YTMClient.added(toast) == false)
        // Several songs, some there: a dialog offering to skip them (drop) or add them anyway (skip the check).
        let drop: JSON = ["playlistEditEndpoint": ["actions": [
            ["action": "ACTION_ADD_VIDEO", "addedVideoId": "vid1", "dedupeOption": "DEDUPE_OPTION_DROP_DUPLICATE"],
        ]]]
        let dialog: JSON = ["status": "STATUS_FAILED", "actions": [["confirmDialogEndpoint": ["content": [
            "confirmDialogRenderer": ["cancelButton": ["buttonRenderer": ["command": drop]],
                                      "confirmButton": ["buttonRenderer": ["command": skip]]],
        ]]]]]
        #expect(try YTMClient.added(dialog) == false)
        #expect(throws: EditRefused(status: "STATUS_FAILED")) { try YTMClient.added(["status": "STATUS_FAILED"]) }
    }

    @Test func removeBody() {
        #expect(JSON.object(YTMClient.removeBody(playlistID: "VLPLabc", videoIDs: ["vid1", "vid2"])) == [
            "playlistId": "PLabc",
            "actions": [["action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID", "removedVideoId": "vid1"],
                        ["action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID", "removedVideoId": "vid2"]],
        ], "by the song alone: no entry id needed")
    }

    /// youtube.com's Save to playlist: every playlist, ticked or not, nested where the dialog puts them.
    @Test func playlistsHoldingTheSong() {
        let option = { (id: String, has: String) -> JSON in
            ["playlistAddToOptionRenderer": ["playlistId": .string(id), "containsSelectedVideos": .string(has)]]
        }
        let answer: JSON = ["contents": [["addToPlaylistRenderer": ["playlists": [
            option("PLa", "ALL"), option("VLPLb", "ALL"), option("PLc", "NONE"),
        ]]]]]
        #expect(YTMClient.holding(answer) == ["PLa", "PLb"], "ticked ones, without VL")
        #expect(YTMClient.holding(["contents": [["addToPlaylistRenderer": ["playlists": [option("PLc", "NONE")]]]]]) == [])
        #expect(YTMClient.holding(["contents": []]) == nil, "no playlists listed: no answer, not none")
    }

    @Test func createAnswers() throws {
        try YTMClient.check(["status": "STATUS_SUCCEEDED", "playlistId": "PLnew"])
        #expect(throws: EditRefused(status: "STATUS_FAILED")) { try YTMClient.check(["status": "STATUS_FAILED"]) }
    }
}
