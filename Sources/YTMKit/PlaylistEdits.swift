import Foundation

/// The account's playlists, changed: songs added to one or taken out, a new one made with songs in it.
extension YTMClient {
    /// Songs per request: `playlist/create` and `edit_playlist` take a few hundred at most, so ytm-rs sends 200.
    static let batchSize = 200

    /// Adds a song to one of the account's playlists (`VL…` or its bare id). `false`, and nothing
    /// added, when the song is there already: YouTube Music checks, as its own Save to playlist does.
    public func addToPlaylist(_ playlistID: String, videoID: String) async throws -> Bool {
        try await !addToPlaylist(playlistID, videoIDs: [videoID]).isEmpty
    }

    /// Adds songs to one of the account's playlists (`VL…` or its bare id), each once: those it has already
    /// stay out, and none goes in twice. The ones that went in, in order; none when it had them all.
    public func addToPlaylist(_ playlistID: String, videoIDs: [String]) async throws -> [String] {
        guard auth != nil else { throw YTMError.signedOut }
        let ids = videoIDs.uniqued(by: \.self)
        guard !ids.isEmpty else { return [] }
        // One ask, with YouTube Music's check: it refuses the lot if the playlist has any of them.
        if ids.count <= Self.batchSize,
           try Self.added(try await call("browse/edit_playlist", Self.addBody(playlistID: playlistID, videoIDs: ids))) {
            return ids
        }
        guard ids.count > 1 else { return [] }
        // Some are there (or too many to ask at once): which, from the playlist itself. The rest go in with
        // duplicates dropped, should it have changed meanwhile.
        let held = try await songIDs(inPlaylist: playlistID)
        let missing = ids.filter { !held.contains($0) }
        for batch in Self.batches(missing) {
            let body = Self.addBody(playlistID: playlistID, videoIDs: batch, droppingDuplicates: true)
            try Self.check(try await call("browse/edit_playlist", body))
        }
        return missing
    }

    /// Makes a playlist holding `videoIDs`, the first 200 as it's made and the rest 200 at a time; its id,
    /// without `VL`.
    public func createPlaylist(title: String, description: String, privacy: PlaylistPrivacy,
                               videoIDs: [String]) async throws -> String {
        guard auth != nil else { throw YTMError.signedOut }
        let batches = Self.batches(videoIDs)
        let body = Self.createBody(title: title, description: description, privacy: privacy,
                                   videoIDs: batches.first ?? [])
        let answer = try await call("playlist/create", body)
        try Self.check(answer)
        guard let id = answer["playlistId"].string else { throw YTMError.badResponse("no playlistId") }
        for batch in batches.dropFirst() {
            let body = Self.addBody(playlistID: id, videoIDs: batch, droppingDuplicates: true)
            try Self.check(try await call("browse/edit_playlist", body))
        }
        return id
    }

    /// The account's playlists that have the song, by bare id: one ask for all of them, as youtube.com's "Save to
    /// playlist" ticks them. YouTube Music's own answer lists the playlists but not which have the song;
    /// youtube.com's says, for the same account. It catches up with an edit a few seconds late.
    public func playlists(holding videoID: String) async throws -> Set<String> {
        try await playlists(holding: [videoID])
    }

    /// The account's playlists that have every one of the songs (`containsSelectedVideos` ALL), by bare id.
    public func playlists(holding videoIDs: [String]) async throws -> Set<String> {
        guard auth != nil else { throw YTMError.signedOut }
        let answer = try await call("playlist/get_add_to_playlist", Self.holdingBody(videoIDs), as: .web)
        guard let held = Self.holding(answer) else { throw YTMError.badResponse("no playlists listed") }
        return held
    }

    /// Takes a song out of one of the account's playlists (`VL…` or its bare id), wherever it is in it.
    public func removeFromPlaylist(_ playlistID: String, videoID: String) async throws {
        try await removeFromPlaylist(playlistID, videoIDs: [videoID])
    }

    /// Takes songs out of one of the account's playlists, 200 a request.
    public func removeFromPlaylist(_ playlistID: String, videoIDs: [String]) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        for batch in Self.batches(videoIDs.uniqued(by: \.self)) {
            let body = Self.removeBody(playlistID: playlistID, videoIDs: batch)
            try Self.check(try await call("browse/edit_playlist", body))
        }
    }

    /// The songs in a playlist (`VL…` or its bare id), every page of it, by video id.
    func songIDs(inPlaylist playlistID: String) async throws -> Set<String> {
        let first = try await collection("VL" + playlistID.trimmingPrefix("VL"))
        var ids = Set(first.tracks.map(\.videoID)), token = first.continuation
        // ponytail: 60 pages (~6,000 songs), past YouTube's 5,000 a playlist; a guard on a looping continuation.
        for _ in 0..<60 {
            guard let next = token else { break }
            let more = try await collection(continuation: next)
            ids.formUnion(more.tracks.map(\.videoID))
            token = more.continuation
        }
        return ids
    }

    /// `ids` 200 at a time, in order.
    static func batches(_ ids: [String]) -> [[String]] {
        stride(from: 0, to: ids.count, by: batchSize).map { Array(ids[$0..<min($0 + batchSize, ids.count)]) }
    }

    /// `get_add_to_playlist`'s body: the songs it says which playlists hold.
    static func holdingBody(_ videoIDs: [String]) -> [String: JSON] {
        ["videoIds": .array(videoIDs.map(JSON.string)), "excludeWatchLater": true]
    }

    /// `browse/edit_playlist`'s remove by the song alone, no entry id: it goes wherever it is.
    static func removeBody(playlistID: String, videoIDs: [String]) -> [String: JSON] {
        let removes = videoIDs.map {
            JSON.object(["action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID", "removedVideoId": .string($0)])
        }
        return ["playlistId": .string(String(playlistID.trimmingPrefix("VL"))), "actions": .array(removes)]
    }

    /// The playlists `get_add_to_playlist` ticks (`containsSelectedVideos` ALL), by bare id, wherever its
    /// options sit in the answer; nil when it lists none at all, which is no answer.
    static func holding(_ answer: JSON) -> Set<String>? {
        var options: [JSON] = []
        func find(_ value: JSON) {
            if let object = value.object {
                if let option = object["playlistAddToOptionRenderer"] { options.append(option) } else {
                    object.values.forEach(find)
                }
            } else {
                value.array.forEach(find)
            }
        }
        find(answer)
        guard !options.isEmpty else { return nil }
        return Set(options.filter { $0["containsSelectedVideos"].string == "ALL" }
            .compactMap { $0["playlistId"].string.map { String($0.trimmingPrefix("VL")) } })
    }

    /// `browse/edit_playlist`'s add, by the bare id. `DEDUPE_OPTION_CHECK` refuses the lot if the playlist
    /// has any of them; `…_DROP_DUPLICATE` (`droppingDuplicates`) adds the rest and skips those without a word;
    /// `…_SKIP` skips the check and adds them twice.
    static func addBody(playlistID: String, videoIDs: [String], droppingDuplicates: Bool = false) -> [String: JSON] {
        let option: JSON = droppingDuplicates ? "DEDUPE_OPTION_DROP_DUPLICATE" : "DEDUPE_OPTION_CHECK"
        let adds = videoIDs.map {
            JSON.object(["action": "ACTION_ADD_VIDEO", "addedVideoId": .string($0), "dedupeOption": option])
        }
        return ["playlistId": .string(String(playlistID.trimmingPrefix("VL"))), "actions": .array(adds)]
    }

    /// `playlist/create`'s body. YouTube Music fails on `<` and `>` in a title and takes no HTML in a
    /// description, so they go from both.
    static func createBody(title: String, description: String, privacy: PlaylistPrivacy,
                           videoIDs: [String]) -> [String: JSON] {
        let plain = { (text: String) in JSON.string(text.filter { $0 != "<" && $0 != ">" }) }
        var body: [String: JSON] = ["title": plain(title), "description": plain(description),
                                    "privacyStatus": .string(privacy.rawValue)]
        if !videoIDs.isEmpty { body["videoIds"] = .array(videoIDs.map(JSON.string)) }   // an empty one: none
        return body
    }

    /// Whether an add went in: `false` when it was refused with an offer to add the song anyway (the
    /// same add with `DEDUPE_OPTION_SKIP`, in a toast or a dialog, in any language), as for a song
    /// the playlist has. Any other refusal throws.
    static func added(_ answer: JSON) throws -> Bool {
        let refused = answer["status"].string.map { !$0.contains("SUCCEEDED") } ?? false
        let offer = (try? answer["actions"].data()).flatMap { String(bytes: $0, encoding: .utf8) } ?? ""
        if refused && offer.contains("DEDUPE_OPTION_SKIP") { return false }
        try check(answer)
        return true
    }

    /// A change's answer says `STATUS_SUCCEEDED` when it was made.
    static func check(_ answer: JSON) throws {
        if let status = answer["status"].string, !status.contains("SUCCEEDED") { throw EditRefused(status: status) }
    }
}

extension Sequence {
    /// Each element once, the first time `key` gives it, in order.
    public func uniqued<Key: Hashable>(by key: (Element) -> Key) -> [Element] {
        var seen = Set<Key>()
        return filter { seen.insert(key($0)).inserted }
    }
}
