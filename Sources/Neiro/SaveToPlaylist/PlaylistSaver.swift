import SwiftUI
import YTMKit

/// Save to Playlist, wherever it's asked from (the + beside Like, the song menu, ⇧⌘S): adds songs to one of
/// the account's playlists or takes them out, makes a new one with them, and remembers which were used last.
/// Each change shows the main window's banner and can be taken back there, or with Edit ▸ Undo (⌘Z).
@MainActor @Observable
final class PlaylistSaver {
    private enum Edit {
        case add, remove
        var inverse: Edit { self == .add ? .remove : .add }
    }

    /// The banner's: the last change, until it hides.
    private(set) var change: PlaylistChange?
    /// This account's, for Recent.
    private(set) var recents = RecentPlaylists()
    /// Per song, which playlists hold it.
    private var holdings: [String: PlaylistHoldings] = [:]
    /// Songs added (+) and taken out (−) here, per playlist, so its "10 songs" keeps up.
    private var countChanges: [String: Int] = [:]
    /// Changes made here, per playlist: its page, if open, loads again on each.
    private var revisions: [String: Int] = [:]
    /// Song-and-playlist pairs with an edit on its way: a second click on any of them waits for it.
    @ObservationIgnored private var pending: Set<String> = []
    /// The main window's: Edit ▸ Undo and the banner's Undo take changes back through it.
    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored private var scope = ""
    @ObservationIgnored private unowned let account: Account

    init(account: Account) { self.account = account }

    /// Shows `account`'s Recent: `Account.recentlyPlayedScope`.
    func scope(to account: String) {
        scope = account
        recents = RecentPlaylists(UserDefaults.standard.stringArray(forKey: recentsKey) ?? [])
    }

    /// Signed out: what this account's playlists held goes with it.
    func forget() {
        holdings = [:]
        countChanges = [:]
        change = nil
    }

    /// Goes up with each change made here to the playlist (`VL…` or bare id), so its open page can reload.
    func revision(of browseID: String) -> Int { revisions[String(browseID.trimmingPrefix("VL")), default: 0] }

    func holds(_ videoID: String, _ playlist: PlaylistCard) -> Bool {
        holdings[videoID]?.holds(playlist.playlistID) ?? false
    }

    /// Every one of the songs is in the playlist: Save to Playlist's checkmark, for one song or several.
    func holds(_ songs: [QueueItem], _ playlist: PlaylistCard) -> Bool {
        !songs.isEmpty && songs.allSatisfy { holds($0.videoID, playlist) }
    }

    /// The playlist's count as YouTube Music last listed it, with the changes made here since.
    func songCount(of playlist: PlaylistCard) -> Int? {
        playlist.songCount.map { max(0, $0 + countChanges[playlist.playlistID, default: 0]) }
    }

    /// Asks YouTube which playlists hold the songs, as Save to Playlist opens. Without an answer there are
    /// no checkmarks, and nothing else is wrong, so a failure is only logged.
    func loadHoldings(of songs: [QueueItem]) async {
        let ids = songs.map(\.videoID).uniqued(by: \.self)
        guard !ids.isEmpty else { return }
        do {
            let held = try await ytm.playlists(holding: ids)
            for id in ids { holdings[id, default: PlaylistHoldings()].heard(held, alone: ids.count == 1) }
        } catch {
            devLog("which playlists hold \(Self.describe(ids)): \(error.localizedDescription)")
        }
    }

    /// A row in Save to Playlist: adds the songs the playlist doesn't have, or takes them all out if it has
    /// every one.
    func toggle(_ songs: [QueueItem], in playlist: PlaylistCard) async {
        await edit(holds(songs, playlist) ? .remove : .add, songs, playlist)
    }

    func add(_ songs: [QueueItem], to playlist: PlaylistCard) async {
        await edit(.add, songs, playlist)
    }

    /// New Playlist, with the songs in it, each once; `.saved` for a saved queue, which can't be undone.
    /// Nil, and the account's alert says why, if YouTube says no.
    @discardableResult
    func create(title: String, description: String = "", privacy: PlaylistPrivacy, with songs: [QueueItem],
                as kind: PlaylistChange.Kind = .added) async -> PlaylistCard? {
        let songs = songs.uniqued(by: \.videoID)
        guard let playlist = await account.createPlaylist(title: title, description: description,
                                                          privacy: privacy, videoIDs: songs.map(\.videoID))
        else { return nil }
        use(playlist)
        mark(songs, in: playlist, held: true)
        revisions[playlist.playlistID, default: 0] += 1
        let change = PlaylistChange(kind: kind, songs: songs, playlist: playlist.title)
        show(change)
        if change.canUndo { registerUndo(of: .add, songs, playlist, named: String(localized: "Add to Playlist")) }
        return playlist
    }

    /// Songs the playlist's own page took out itself (`PlaylistSongs`): the checkmarks and count keep up, and the
    /// banner shows it. Undo is the page's.
    func took(_ songs: [QueueItem], outOf playlist: PlaylistCard) {
        mark(songs, in: playlist, held: false)
        countChanges[playlist.playlistID, default: 0] -= songs.count
        show(PlaylistChange(kind: .removed, songs: songs, playlist: playlist.title))
    }

    /// Those songs put back by Undo: no banner.
    func put(_ songs: [QueueItem], backInto playlist: PlaylistCard) {
        mark(songs, in: playlist, held: true)
        countChanges[playlist.playlistID, default: 0] += songs.count
        change = nil
    }

    /// The banner's Undo: the same as Edit ▸ Undo.
    func undo() {
        change = nil
        undoManager?.undo()
    }

    func hide(_ id: PlaylistChange.ID) {
        if change?.id == id { change = nil }
    }

    /// The checkmarks change at once; if YouTube says no, they change back and the account's alert says why.
    /// An add leaves out songs the playlist has; what it did put in is what Undo takes out. An undo or redo
    /// (`quietly`) changes the playlist without a banner of its own.
    private func edit(_ edit: Edit, _ songs: [QueueItem], _ playlist: PlaylistCard, quietly: Bool = false) async {
        let songs = songs.uniqued(by: \.videoID), ids = songs.map(\.videoID), id = playlist.playlistID
        let keys = ids.map { $0 + playlist.browseID }
        guard !songs.isEmpty, !keys.contains(where: pending.contains) else { return }
        pending.formUnion(keys)
        defer { pending.subtract(keys) }
        let before = ids.map { holdings[$0]?.edits[id] }
        mark(songs, in: playlist, held: edit == .add)
        let changed: [QueueItem]
        do {
            switch edit {
            case .add:
                if !quietly { use(playlist) }
                let added = Set(try await ytm.addToPlaylist(playlist.browseID, videoIDs: ids))
                changed = songs.filter { added.contains($0.videoID) }
            case .remove:
                try await ytm.removeFromPlaylist(playlist.browseID, videoIDs: ids)
                changed = songs
            }
        } catch {
            for (videoID, was) in zip(ids, before) { holdings[videoID]?.edits[id] = was }
            account.fail("\(edit) \(Self.describe(ids)) in \(playlist.browseID)", error)
            return
        }
        guard !changed.isEmpty else {
            devLog("\(Self.describe(ids)) in \(playlist.browseID) already")
            if !quietly { show(PlaylistChange(kind: .alreadyIn, songs: songs, playlist: playlist.title)) }
            return
        }
        devLog("\(edit) \(Self.describe(changed.map(\.videoID))) in \(playlist.browseID)")
        countChanges[id, default: 0] += edit == .add ? changed.count : -changed.count
        revisions[id, default: 0] += 1
        guard !quietly else {
            change = nil
            return
        }
        show(PlaylistChange(kind: edit == .add ? .added : .removed, songs: changed, playlist: playlist.title))
        let name = edit == .add ? String(localized: "Add to Playlist") : String(localized: "Remove from Playlist")
        registerUndo(of: edit, changed, playlist, named: name)
    }

    /// The checkmarks for the songs in the playlist, before YouTube's answer catches up.
    private func mark(_ songs: [QueueItem], in playlist: PlaylistCard, held: Bool) {
        for song in songs { holdings[song.videoID, default: PlaylistHoldings()].edits[playlist.playlistID] = held }
    }

    /// For the log: the song, or how many.
    private static func describe(_ ids: [String]) -> String {
        ids.count == 1 ? loggedSong(nil, ids[0]) : "\(ids.count) songs"
    }

    /// Offers to take `edit` back; taking it back offers to make it again (Redo), under the same name.
    private func registerUndo(of edit: Edit, _ songs: [QueueItem], _ playlist: PlaylistCard, named name: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { saver in
            saver.registerUndo(of: edit.inverse, songs, playlist, named: name)
            Task { await saver.edit(edit.inverse, songs, playlist, quietly: true) }
        }
        undoManager.setActionName(name)
    }

    /// The banner for a page YouTube Music no longer has (`GonePage`).
    func tellGone(_ name: String, art: URL?) {
        show(PlaylistChange(kind: .gone, songs: [], playlist: name, art: art))
    }

    private func show(_ change: PlaylistChange) {
        self.change = change
        AccessibilityNotification.Announcement(change.announcement).post()
    }

    private func use(_ playlist: PlaylistCard) {
        recents.use(playlist.browseID)
        UserDefaults.standard.set(recents.ids, forKey: recentsKey)
    }

    private var recentsKey: String { "recentPlaylists." + scope }
}
