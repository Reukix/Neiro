import SwiftUI
import YTMKit

/// What a looked-up link can do, as its suggestion rows and the Open Link sheet offer it.
enum LinkAction: Hashable {
    case play, playFromStart, playNext, addToQueue, shuffle, open

    var title: String {
        switch self {
        case .play: String(localized: "Play")
        case .playFromStart: String(localized: "Play from the Start")
        case .playNext: String(localized: "Play Next")
        case .addToQueue: String(localized: "Add to Queue")
        case .shuffle: String(localized: "Shuffle")
        case .open: String(localized: "Open")
        }
    }

    var symbol: String {
        switch self {
        case .play: "play.fill"
        case .playFromStart: "backward.end"
        case .playNext: "text.line.first.and.arrowtriangle.forward"
        case .addToQueue: "text.line.last.and.arrowtriangle.forward"
        case .shuffle: "shuffle"
        case .open: "arrow.up.forward.app"
        }
    }
}

extension LinkTarget {
    /// What it offers, Return's first: a song plays (where the link starts), an album or playlist opens,
    /// an artist only opens.
    var actions: [LinkAction] {
        switch item {
        case .track: (start == nil ? [.play] : [.play, .playFromStart]) + [.playNext, .addToQueue]
        case .album, .playlist: [.open, .play, .shuffle, .addToQueue]
        default: [.open]
        }
    }

    /// "Video • Anjunadeep • 1:20:03", "Album • Marsh • 2023", "Artist".
    var kind: String {
        guard case .track(let track) = item else { return item.isArtist ? String(localized: "Artist") : item.subtitle }
        let what = track.isVideo ? String(localized: "Video") : String(localized: "Song")
        return [what, item.subtitle, track.duration.map(timeText) ?? ""].filter { !$0.isEmpty }.joined(separator: " • ")
    }

    /// A song plays as clicking one does, replacing the queue: among the list the link names, if any. An album
    /// or playlist plays, shuffles or joins Up Next with all its songs: a long playlist's other pages first.
    @MainActor func perform(_ action: LinkAction, on player: Player, open: (SidebarItem) -> Void) {
        if case .track(let track) = item {
            switch action {
            case .playNext: player.playNext([QueueItem(track)])
            case .addToQueue: player.addToQueue([QueueItem(track)])
            default:
                let songs = queue.isEmpty ? [track] : queue
                player.play(songs.map(QueueItem.init), startingAt: songs.firstIndex(of: track) ?? 0,
                            at: action == .play ? Double(start ?? 0) : 0, recording: item)
            }
            return
        }
        guard action != .open, !queue.isEmpty else { return item.page.map(open) ?? () }
        let item = item, tracks = queue, more = continuation
        switch action {
        case .shuffle, .addToQueue:   // every page first: a shuffle draws from all of it
            Task {
                let songs = await tracks + Self.songs(after: more)
                guard action == .shuffle else { return player.addToQueue(songs.map(QueueItem.init)) }
                let start = Int.random(in: songs.indices)
                player.isShuffled = true
                player.play(songs.map(QueueItem.init), startingAt: start, from: item.title,
                            recording: item.played(starting: songs[start]))
            }
        default:
            let first = tracks.map(QueueItem.init)
            player.play(first, from: item.title, recording: item.played(starting: tracks[0]))
            guard more != nil else { return }
            Task {   // a long playlist's other pages join it as they come, unless something else plays by then
                let rest = await Self.songs(after: more)
                guard player.queue.contains(where: { $0.id == first[0].id }) else { return }
                player.addToQueue(rest.map(QueueItem.init))
            }
        }
    }

    /// What goes into a playlist it's let go on: a song's link, that song; an album's or playlist's, all its
    /// songs (a long playlist's other pages too); an artist's, none.
    @MainActor func songs() async -> [Track] {
        if case .track(let track) = item { return [track] }
        return await queue + Self.songs(after: continuation)
    }

    /// A playlist's songs after its first page: up to 50 more pages (~5,000 songs), as its page loads them.
    /// A page that fails ends it, with what came.
    @MainActor private static func songs(after token: String?) async -> [Track] {
        var songs: [Track] = [], token = token
        for _ in 0..<50 {
            guard let next = token, let page = try? await ytm.collection(continuation: next) else { break }
            songs += page.tracks
            token = page.continuation
        }
        return songs
    }
}

/// Why a link won't play, as YouTube puts it ("This video is private"), or what went wrong.
func linkFailure(_ error: any Error) -> String {
    switch error {
    case YTMError.unplayable(let why), YTMError.loginRequired(let why), YTMError.premiumOnly(let why),
         YTMError.ageRestricted(let why): why
    default: error.localizedDescription
    }
}
