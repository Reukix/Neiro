import Foundation
import Observation
import YTMKit

/// Lyrics and Related for the song playing, shared across Now Playing, Mini Player and the menu bar.
/// The song's watch-next ids are fetched once, each tab's page the first time it shows, and kept until
/// another song plays.
@MainActor @Observable
final class SongExtras {
    /// The song these are for.
    private(set) var videoID: String?
    /// Nil while loading; `.success(nil)` when the song has no lyrics.
    private(set) var lyrics: Result<Lyrics?, any Error>?
    /// Per-song lyrics timing adjustment in seconds (positive advances lyrics earlier).
    private(set) var lyricsOffset: Double = 0
    /// Rendered menu bar text, updated only when the displayed string actually changes (avoiding 10 Hz
    /// SwiftUI/NSStatusItem redraws on every player time tick).
    private(set) var menuBarText: String?
    /// Nil while loading; `.success(nil)` when it has no Related tab.
    private(set) var related: Result<RelatedPage?, any Error>?
    /// Nil while loading; `.success(nil)` when the track has no description/credits.
    private(set) var trackDescription: Result<String?, any Error>?
    /// Nil while loading; `.success(nil)` when the track has no linked album.
    private(set) var albumDetails: Result<CollectionPage?, any Error>?
    /// Nil while loading; `.success(nil)` when the artist has no details page.
    private(set) var artistDetails: Result<ArtistPage?, any Error>?

    private var menuBarDisplayMode = MenuBarDisplayMode.current()
    private var menuBarPrefersTranslation = MenuBarDisplayMode.prefersTranslation()

    @ObservationIgnored private let lyricsCache: LyricsCache
    @ObservationIgnored private let offsetStore: LyricsOffsetStore
    @ObservationIgnored private var ids: WatchNext?
    /// Cache key `lyrics` was fetched for (`v3_videoID_preference_tr/std`), so changing source or translation reloads.
    @ObservationIgnored private var loadedLyricsKey: String?
    /// In-flight lyrics fetch key and owned task, preventing duplicate requests and view-cancellation deadlocks.
    @ObservationIgnored private var loadingLyricsKey: String?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    /// Background preloader for the upcoming track so track transitions show synced lyrics immediately.
    @ObservationIgnored private var preloadNextTask: Task<Void, Never>?
    @ObservationIgnored private var preloadedNextKey: String?
    /// Last observed lyrics/menu-bar defaults snapshot to ignore unrelated `UserDefaults` writes.
    @ObservationIgnored private var lastLyricsSettingsKey: String = ""
    @ObservationIgnored private weak var watchedPlayer: Player?
    @ObservationIgnored private var menuBarPreloadTask: Task<Void, Never>?
    @ObservationIgnored private var upNextPreloadTask: Task<Void, Never>?
    @ObservationIgnored private var menuBarTextTask: Task<Void, Never>?
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?

    init(lyricsCache: LyricsCache = .shared, offsetStore: LyricsOffsetStore = LyricsOffsetStore()) {
        self.lyricsCache = lyricsCache
        self.offsetStore = offsetStore
    }

    /// What the Lyrics tab shows for `videoID`: nil until it's loaded, or while another song's is showing.
    func lyrics(for videoID: String?) -> Result<Lyrics?, any Error>? {
        videoID == self.videoID ? lyrics : nil
    }

    /// Loaded lyrics for `videoID`, or nil if loading, unavailable or failed.
    func loadedLyrics(for videoID: String?) -> Lyrics? {
        guard videoID == self.videoID, case .success(let value) = lyrics else { return nil }
        return value
    }

    /// Per-song timing offset for `videoID` (0 while switching tracks).
    func lyricsOffset(for videoID: String?) -> Double {
        videoID == self.videoID ? lyricsOffset : offsetStore.offset(for: videoID)
    }

    /// Nudges the current song's lyrics timing by `delta` seconds (e.g. `±0.5 s`) and saves it.
    func adjustLyricsOffset(by delta: Double, for videoID: String?) {
        guard let videoID else { return }
        begin(videoID)
        lyricsOffset = offsetStore.setOffset(lyricsOffset + delta, for: videoID)
    }

    /// Resets the current song's lyrics timing offset back to `0.0 s`.
    func resetLyricsOffset(for videoID: String?) {
        guard let videoID else { return }
        begin(videoID)
        lyricsOffset = offsetStore.setOffset(0, for: videoID)
    }

    /// Bumped whenever the lyrics cache is cleared so open Lyrics panels reload immediately.
    private(set) var cacheGeneration = 0

    /// Empties cached lyrics (both memory and disk) and reloads the active song's lyrics if applicable.
    func clearLyricsCache() async {
        lyricsTask?.cancel()
        lyricsTask = nil
        loadingLyricsKey = nil
        preloadNextTask?.cancel()
        preloadNextTask = nil
        preloadedNextKey = nil
        await lyricsCache.clear()
        loadedLyricsKey = nil
        lyrics = nil
        cacheGeneration += 1
        if let song = watchedPlayer?.current {
            await preloadMenuBarLyricsIfNeeded(for: song)
        }
    }

    /// Keeps lyrics warm and publishes `menuBarText` only when the visible menu bar line changes.
    /// In `.iconOnly`, `.title`, paused, or unsynced states, `player.position` isn't observed at all (0 Hz).
    func watchForMenuBar(player: Player) {
        guard menuBarPreloadTask == nil else { return }
        watchedPlayer = player
        _ = syncMenuBarSettings()
        menuBarText = computeMenuBarText(for: player)

        menuBarPreloadTask = Task { [weak self] in
            await observeChanges { player.current } _: { song in
                await self?.preloadMenuBarLyricsIfNeeded(for: song)
            }
        }
        upNextPreloadTask = Task { [weak self] in
            await observeChanges { player.upNext } _: { nextSong in
                self?.scheduleUpNextPreload(for: nextSong)
            }
        }
        menuBarTextTask = Task { [weak self] in
            await observeChanges { [weak self] () -> String?? in
                guard let self else { return nil }
                return .some(self.computeMenuBarText(for: player))
            } _: { [weak self] result in
                guard let self, let next = result else { return }
                if self.menuBarText != next { self.menuBarText = next }
            }
        }
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: UserDefaults.standard, queue: .main
        ) { [weak self, weak player] _ in
            MainActor.assumeIsolated {
                guard let self, self.syncMenuBarSettings() else { return }
                if let song = player?.current {
                    Task { await self.preloadMenuBarLyricsIfNeeded(for: song) }
                }
                if let nextSong = player?.upNext {
                    self.scheduleUpNextPreload(for: nextSong)
                }
            }
        }
    }

    /// Syncs menu-bar and lyrics defaults, returning `true` only when a relevant setting changed.
    private func syncMenuBarSettings() -> Bool {
        let defaults = UserDefaults.standard
        let mode = MenuBarDisplayMode.current(in: defaults)
        if menuBarDisplayMode != mode { menuBarDisplayMode = mode }
        let preferTranslation = MenuBarDisplayMode.prefersTranslation(in: defaults)
        if menuBarPrefersTranslation != preferTranslation { menuBarPrefersTranslation = preferTranslation }
        let showsMenuBar = defaults.object(forKey: "menuBarExtra") as? Bool ?? true
        let source = defaults.string(forKey: "lyricsSource") ?? LyricsPreference.automatic.rawValue
        let showInLyrics = defaults.object(forKey: "showLyricsTranslation") as? Bool ?? true
        let snapshot = "\(showsMenuBar)|\(mode.rawValue)|\(preferTranslation)|\(source)|\(showInLyrics)"
        guard snapshot != lastLyricsSettingsKey else { return false }
        lastLyricsSettingsKey = snapshot
        return true
    }

    /// Quietly warms `LyricsCache` for the next track in the queue after a short debounce so rapid
    /// skipping does not trigger unnecessary requests.
    private func scheduleUpNextPreload(for song: QueueItem?) {
        preloadNextTask?.cancel()
        preloadNextTask = nil
        guard let song else { return }
        let defaults = UserDefaults.standard
        let preference = defaults.string(forKey: "lyricsSource").flatMap(LyricsPreference.init) ?? .automatic
        let preferTranslation = Self.prefersTranslation(in: defaults)
        let key = LyricsCache.key(videoID: song.videoID, preference: preference, preferTranslation: preferTranslation)
        guard key != preloadedNextKey else { return }
        preloadedNextKey = key

        let cache = lyricsCache
        preloadNextTask = Task(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            if await cache.get(key: key) != nil { return }
            let value = try? await ytm.lyrics(
                browseID: { try? await ytm.watchNext(videoID: song.videoID).lyricsID },
                title: song.title,
                artist: song.artist,
                album: song.album,
                duration: song.duration,
                preferring: preference,
                preferTranslation: preferTranslation
            )
            guard !Task.isCancelled, let value else { return }
            await cache.set(value, for: key)
        }
    }

    private func computeMenuBarText(for player: Player) -> String? {
        let mode = menuBarDisplayMode
        guard mode != .iconOnly else { return nil }
        let song = player.current
        guard let song else { return nil }
        if mode == .title {
            return MenuBarDisplay.text(mode: .title, song: song, isPlaying: false, lyrics: nil, position: 0)
        }
        let isPlaying = player.isPlaying
        guard isPlaying else {
            return MenuBarDisplay.text(mode: .lyrics, song: song, isPlaying: false, lyrics: nil, position: 0)
        }
        let loaded = loadedLyrics(for: song.videoID)
        guard let loaded, loaded.isSynced else {
            return MenuBarDisplay.text(mode: .lyrics, song: song, isPlaying: true, lyrics: nil, position: 0)
        }
        let effectivePosition = player.position + lyricsOffset
        return MenuBarDisplay.text(
            mode: .lyrics,
            song: song,
            isPlaying: true,
            lyrics: loaded,
            position: effectivePosition,
            preferTranslation: menuBarPrefersTranslation
        )
    }

    private func preloadMenuBarLyricsIfNeeded(for song: QueueItem?) async {
        guard let song else { return }
        let defaults = UserDefaults.standard
        let showsMenuBar = defaults.object(forKey: "menuBarExtra") as? Bool ?? true
        guard showsMenuBar, MenuBarDisplayMode.current(in: defaults) == .lyrics else { return }
        let preference = defaults.string(forKey: "lyricsSource").flatMap(LyricsPreference.init) ?? .automatic
        let preferTranslation = Self.prefersTranslation(in: defaults)
        await loadLyrics(for: song, preferring: preference, preferTranslation: preferTranslation)
    }

    static func prefersTranslation(in defaults: UserDefaults = .standard) -> Bool {
        let showInLyrics = defaults.object(forKey: "showLyricsTranslation") as? Bool ?? true
        return showInLyrics || MenuBarDisplayMode.prefersTranslation(in: defaults)
    }

    func related(for videoID: String?) -> Result<RelatedPage?, any Error>? {
        videoID == self.videoID ? related : nil
    }

    func trackDescription(for videoID: String?) -> Result<String?, any Error>? {
        videoID == self.videoID ? trackDescription : nil
    }

    func albumDetails(for videoID: String?) -> Result<CollectionPage?, any Error>? {
        videoID == self.videoID ? albumDetails : nil
    }

    func artistDetails(for videoID: String?) -> Result<ArtistPage?, any Error>? {
        videoID == self.videoID ? artistDetails : nil
    }

    /// The song's lyrics from the sources in the order `preference` gives (see `YTMClient.lyrics`),
    /// backed by an in-memory + disk cache for instant revisits. Runs inside an owned single-flight
    /// task so closing a transient popover (e.g. menu bar) never leaves another lyrics panel stuck.
    func loadLyrics(
        for song: QueueItem?,
        preferring preference: LyricsPreference,
        preferTranslation: Bool = SongExtras.prefersTranslation()
    ) async {
        guard let song else { return }
        let videoID = song.videoID
        begin(videoID)
        let key = LyricsCache.key(videoID: videoID, preference: preference, preferTranslation: preferTranslation)
        // Kept until another source or translation mode is chosen; a failure retries next time.
        if case .success = lyrics, key == loadedLyricsKey { return }
        if loadingLyricsKey == key, let existing = lyricsTask {
            await existing.value
            return
        }

        lyricsTask?.cancel()
        loadingLyricsKey = key
        loadedLyricsKey = key

        let fallbackDuration: Double? = if watchedPlayer?.current?.videoID == videoID,
                                           let liveDuration = watchedPlayer?.duration, liveDuration > 0 {
            liveDuration
        } else {
            nil
        }
        let duration = song.duration ?? fallbackDuration
        let cache = lyricsCache

        let task = Task { [weak self] in
            defer {
                if let self, self.loadingLyricsKey == key {
                    self.loadingLyricsKey = nil
                    self.lyricsTask = nil
                }
            }
            if let cached = await cache.get(key: key) {
                if let self, !Task.isCancelled, self.videoID == videoID, self.loadedLyricsKey == key {
                    self.lyrics = .success(cached)
                }
                return
            }

            if let self, self.videoID == videoID, self.loadedLyricsKey == key {
                self.lyrics = nil
            }
            do {
                let value = try await ytm.lyrics(
                    browseID: { [weak self] in
                        guard let self else { return nil }
                        if preference == .youTubeMusic {
                            return try await self.tabIDs(videoID).lyricsID
                        }
                        return try? await self.tabIDs(videoID).lyricsID
                    },
                    title: song.title,
                    artist: song.artist,
                    album: song.album,
                    duration: duration,
                    preferring: preference,
                    preferTranslation: preferTranslation
                )
                guard !Task.isCancelled else { return }
                await cache.set(value, for: key)
                if let self, !Task.isCancelled, self.videoID == videoID, self.loadedLyricsKey == key {
                    self.lyrics = .success(value)
                }
            } catch {
                if let self, !Task.isCancelled, self.videoID == videoID, self.loadedLyricsKey == key {
                    self.lyrics = .failure(error)
                }
            }
        }
        lyricsTask = task
        await task.value
    }

    func loadRelated(for song: QueueItem?) async {
        guard let song else { return }
        let videoID = song.videoID
        begin(videoID)
        if case .success = related { return }   // a failure is tried again the next time the tab shows
        related = nil
        do {
            let id = try await tabIDs(videoID).relatedID
            var value: RelatedPage? = if let id { try await ytm.related(id) } else { nil }
            // The artist's own albums are the cover's Artist tab (as its About), not Related.
            value = value.map { page in
                RelatedPage(shelves: page.shelves.filter { !Self.isArtistDiscography($0, artist: song.artist) },
                            about: page.about)
            }
            if value?.shelves.isEmpty ?? true,
               let similar = try? await ytm.radio(videoID: videoID).tracks.filter({ $0.videoID != videoID }),
               !similar.isEmpty {
                // YouTube Music has nothing related (a long live set, an upload): its radio is what's like it, what
                // its Autoplay plays after it.
                value = RelatedPage(shelves: [Shelf(title: String(localized: "Similar to this"),
                                                    items: similar.map(ShelfItem.track))], about: value?.about)
            }
            if videoID == self.videoID { related = .success(value) }
        } catch where !Task.isCancelled && videoID == self.videoID {
            related = .failure(error)
        } catch {}
    }

    func loadTrackDescription(for videoID: String?) async {
        guard let videoID else { return }
        begin(videoID)
        if case .success = trackDescription { return }
        trackDescription = nil
        do {
            let value = try await ytm.trackDescription(videoID: videoID)
            if videoID == self.videoID { trackDescription = .success(value) }
        } catch where !Task.isCancelled && videoID == self.videoID {
            trackDescription = .failure(error)
        } catch {}
    }

    func loadAlbumDetails(for song: QueueItem?) async {
        guard let song else { return }
        let videoID = song.videoID
        begin(videoID)
        if case .success = albumDetails { return }
        guard let albumID = song.albumID else {
            albumDetails = .success(nil)
            return
        }
        albumDetails = nil
        do {
            let value = try await ytm.collection(albumID)
            if videoID == self.videoID { albumDetails = .success(value) }
        } catch where !Task.isCancelled && videoID == self.videoID {
            albumDetails = .failure(error)
        } catch {}
    }

    func loadArtistDetails(for song: QueueItem?) async {
        guard let song else { return }
        let videoID = song.videoID
        begin(videoID)
        if case .success = artistDetails { return }
        guard let artistID = song.artistID else {
            artistDetails = .success(nil)
            return
        }
        artistDetails = nil
        do {
            let value = try await ytm.artist(artistID)
            if videoID == self.videoID { artistDetails = .success(value) }
        } catch where !Task.isCancelled && videoID == self.videoID {
            artistDetails = .failure(error)
        } catch {}
    }

    /// The artist's discography shelf: titled with their name, or "More from …".
    private static func isArtistDiscography(_ shelf: Shelf, artist: String) -> Bool {
        guard let title = shelf.title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return false
        }
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return title.hasPrefix("more from ") || (!artist.isEmpty && title == artist)
    }

    /// Starts over when another song plays.
    private func begin(_ videoID: String) {
        guard videoID != self.videoID else { return }
        lyricsTask?.cancel()
        lyricsTask = nil
        loadingLyricsKey = nil
        self.videoID = videoID
        ids = nil
        lyrics = nil
        loadedLyricsKey = nil
        lyricsOffset = offsetStore.offset(for: videoID)
        related = nil
        trackDescription = nil
        albumDetails = nil
        artistDetails = nil
    }

    /// The song's watch-next tabs, asked once a song.
    func tabIDs(_ videoID: String) async throws -> WatchNext {
        if let ids, videoID == self.videoID { return ids }
        let fetched = try await ytm.watchNext(videoID: videoID)
        if videoID == self.videoID { ids = fetched }
        return fetched
    }
}
