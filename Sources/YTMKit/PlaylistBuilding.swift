import Foundation

/// The account's own playlists, shaped: their songs moved and taken out one entry at a time, renamed, described,
/// made private or public, deleted; and the songs YouTube Music suggests for one.
extension YTMClient {
    /// Moves a playlist's entries (`Track.setVideoID`), one after another, each to just before another or to the
    /// end, as YouTube Music's own drag sends them.
    public func movePlaylistEntries(_ playlistID: String, _ moves: [PlaylistMove]) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        for batch in stride(from: 0, to: moves.count, by: Self.batchSize) {
            let body = Self.moveBody(playlistID: playlistID,
                                     moves: Array(moves[batch..<min(batch + Self.batchSize, moves.count)]))
            // Nothing reloads after a move, so one that wasn't made would go unseen: it has to say it was.
            try Self.confirm(try await call("browse/edit_playlist", body))
        }
    }

    /// Puts songs back in a playlist, at its end, even those it has (a song can be in it twice): their new
    /// entries, in order, when the answer lists them, so they can be moved back where they were.
    public func addPlaylistEntries(_ playlistID: String, videoIDs: [String]) async throws -> [String] {
        guard auth != nil else { throw YTMError.signedOut }
        var entries: [String] = []
        for batch in Self.batches(videoIDs) {
            var body = Self.addBody(playlistID: playlistID, videoIDs: batch)
            body["actions"] = .array(batch.map {
                JSON.object(["action": "ACTION_ADD_VIDEO", "addedVideoId": .string($0),
                             "dedupeOption": "DEDUPE_OPTION_SKIP"])
            })
            let answer = try await call("browse/edit_playlist", body)
            try Self.confirm(answer)
            entries += answer["playlistEditResults"].array.compactMap {
                $0["playlistEditVideoAddedResultData"]["setVideoId"].string
            }
        }
        return entries
    }

    /// Takes entries out of a playlist: those ones, where a song is in it twice.
    public func removePlaylistEntries(_ playlistID: String, _ songs: [Track]) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        for batch in stride(from: 0, to: songs.count, by: Self.batchSize) {
            let body = Self.removeEntriesBody(playlistID: playlistID,
                                              songs: Array(songs[batch..<min(batch + Self.batchSize, songs.count)]))
            try Self.confirm(try await call("browse/edit_playlist", body))
        }
    }

    /// Renames a playlist, describes it or says who sees it: whichever are given, in one request.
    public func editPlaylist(_ playlistID: String, title: String? = nil, description: String? = nil,
                             privacy: PlaylistPrivacy? = nil) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        let body = Self.editBody(playlistID: playlistID, title: title, description: description, privacy: privacy)
        try Self.confirm(try await call("browse/edit_playlist", body))
    }

    /// Orders the playlist as YouTube Music's Sort menu does: a setting of the playlist, so a page loaded after
    /// has its songs in that order.
    public func sortPlaylist(_ sort: PlaylistSort) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        try Self.confirm(try await call("browse/edit_playlist", sort.edit))
    }

    public func deletePlaylist(_ playlistID: String) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        let id = String(playlistID.trimmingPrefix("VL"))
        let answer = try await call("playlist/delete", ["playlistId": .string(id)])
        let deleted = answer["command"]["commandExecutorCommand"]["commands"].array
            .lazy.compactMap { $0["handlePlaylistDeletionCommand"]["playlistId"].string }.first
        guard deleted == id else { throw YTMError.badResponse("the playlist wasn't deleted") }
    }

    /// Songs YouTube Music suggests for one of the account's playlists, from `CollectionPage.suggestions` or a
    /// Refresh (`PlaylistSuggestions.refresh`): a handful each time.
    public func playlistSuggestions(_ token: String) async throws -> PlaylistSuggestions {
        Pages.suggestions(try await call("browse", ["continuation": .string(token)]))
    }

    /// `browse/edit_playlist`'s moves: each entry just before another, or to the end.
    static func moveBody(playlistID: String, moves: [PlaylistMove]) -> [String: JSON] {
        let actions = moves.map { move in
            var action: [String: JSON] = ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": .string(move.entry)]
            if let before = move.before { action["movedSetVideoIdSuccessor"] = .string(before) }
            return JSON.object(action)
        }
        return ["playlistId": .string(String(playlistID.trimmingPrefix("VL"))), "actions": .array(actions)]
    }

    /// The fewest moves, one entry at a time, that put `old` in the order of `new` (the same entries): the longest
    /// run already in order stays, and from the end each of the others goes just before the one that follows it
    /// there. A block dragged elsewhere takes a move per song in it, Move to Top one.
    public static func moves(from old: [String], to new: [String]) -> [PlaylistMove] {
        let place = Dictionary(old.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let stays = Self.longestRun(new.map { place[$0] ?? -1 }).map { new[$0] }
        let staying = Set(stays)
        return new.indices.reversed().compactMap { n in
            staying.contains(new[n]) ? nil : PlaylistMove(entry: new[n], before: n + 1 < new.count ? new[n + 1] : nil)
        }
    }

    /// Where the longest increasing run in `values` is (patience sorting): its indices, in order.
    static func longestRun(_ values: [Int]) -> [Int] {
        var tails: [Int] = [], previous = [Int](repeating: -1, count: values.count)
        for (i, value) in values.enumerated() {
            var low = 0, high = tails.count
            while low < high {
                let mid = (low + high) / 2
                if values[tails[mid]] < value { low = mid + 1 } else { high = mid }
            }
            if low > 0 { previous[i] = tails[low - 1] }
            if low == tails.count { tails.append(i) } else { tails[low] = i }
        }
        var run: [Int] = [], at = tails.last ?? -1
        while at >= 0 {
            run.append(at)
            at = previous[at]
        }
        return run.reversed()
    }

    /// `browse/edit_playlist`'s removes, by entry; a song without one goes wherever it is.
    static func removeEntriesBody(playlistID: String, songs: [Track]) -> [String: JSON] {
        let removes = songs.map { song in
            guard let entry = song.setVideoID else {
                return JSON.object(["action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID",
                                    "removedVideoId": .string(song.videoID)])
            }
            return JSON.object(["action": "ACTION_REMOVE_VIDEO", "removedVideoId": .string(song.videoID),
                                "setVideoId": .string(entry)])
        }
        return ["playlistId": .string(String(playlistID.trimmingPrefix("VL"))), "actions": .array(removes)]
    }

    /// `browse/edit_playlist`'s name, description and privacy, those given; `<` and `>` go, as in `createBody`.
    static func editBody(playlistID: String, title: String?, description: String?,
                         privacy: PlaylistPrivacy?) -> [String: JSON] {
        let plain = { (text: String) in JSON.string(text.filter { $0 != "<" && $0 != ">" }) }
        var actions: [JSON] = []
        if let title { actions.append(.object(["action": "ACTION_SET_PLAYLIST_NAME", "playlistName": plain(title)])) }
        if let description {
            actions.append(.object(["action": "ACTION_SET_PLAYLIST_DESCRIPTION",
                                    "playlistDescription": plain(description)]))
        }
        if let privacy {
            actions.append(.object(["action": "ACTION_SET_PLAYLIST_PRIVACY",
                                    "playlistPrivacy": .string(privacy.rawValue)]))
        }
        return ["playlistId": .string(String(playlistID.trimmingPrefix("VL"))), "actions": .array(actions)]
    }

    /// An edit's answer has to say `STATUS_SUCCEEDED`.
    static func confirm(_ answer: JSON) throws {
        guard let status = answer["status"].string, status.contains("SUCCEEDED") else {
            throw EditRefused(status: answer["status"].string ?? "no status")
        }
    }
}

/// One entry of a playlist moved: just before another, or to the end (`before` nil).
public struct PlaylistMove: Sendable, Hashable {
    public let entry: String
    public let before: String?

    public init(entry: String, before: String?) {
        self.entry = entry
        self.before = before
    }
}

/// Songs suggested for a playlist, and the token for the next handful.
public struct PlaylistSuggestions: Sendable, Hashable {
    public let tracks: [Track]
    /// For `playlistSuggestions(_:)`: Refresh.
    public let refresh: String?
}

extension Pages {
    /// The suggestions shelf: first as part of the playlist page's second column, then on its own after a Refresh.
    static func suggestions(_ v: JSON) -> PlaylistSuggestions {
        let first = v["continuationContents"]["sectionListContinuation"]["contents"][0]["musicShelfRenderer"]
        let shelf = first.isNull ? v["continuationContents"]["musicShelfContinuation"] : first
        let tracks = shelf["contents"].array.compactMap { row -> Track? in
            if case .track(let track)? = item(row, labelled: false) { track } else { nil }
        }
        return PlaylistSuggestions(tracks: tracks,
                                   refresh: shelf["continuations"][0]["reloadContinuationData"]["continuation"].string)
    }
}
