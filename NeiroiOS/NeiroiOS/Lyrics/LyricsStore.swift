import Foundation
import Observation
import YTMKit

/// Coordinates synced bilingual lyrics fetching, caching, timing offsets, and up-next preloading.
@MainActor @Observable
final class LyricsStore {
    private static let sourceKey = "neiro.ios.lyricsSource"
    private static let translationKey = "neiro.ios.showLyricsTranslation"
    private static let nowPlayingLyricsKey = "neiro.ios.nowPlayingLyrics"
    private static let nowPlayingTranslationKey = "neiro.ios.nowPlayingLyricsTranslation"

    let ytm: YTMClient

    var preference: LyricsPreference {
        didSet { UserDefaults.standard.set(preference.rawValue, forKey: Self.sourceKey) }
    }
    var showTranslation: Bool {
        didSet { UserDefaults.standard.set(showTranslation, forKey: Self.translationKey) }
    }
    var showLiveLyricsInNowPlaying: Bool {
        didSet {
            UserDefaults.standard.set(showLiveLyricsInNowPlaying, forKey: Self.nowPlayingLyricsKey)
            onLyricsChanged?()
        }
    }
    var preferTranslationInNowPlaying: Bool {
        didSet {
            UserDefaults.standard.set(preferTranslationInNowPlaying, forKey: Self.nowPlayingTranslationKey)
            onLyricsChanged?()
        }
    }

    @ObservationIgnored var onLyricsChanged: (() -> Void)?

    private(set) var videoID: String?
    private(set) var lyrics: Lyrics?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var offset: Double = 0
    private(set) var relatedTracks: [Track] = []

    @ObservationIgnored private let cache: LyricsCache
    @ObservationIgnored private let offsetStore = LyricsOffsetStore()
    @ObservationIgnored private var loadedKey: String?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var preloadTask: Task<Void, Never>?
    @ObservationIgnored private var relatedTask: Task<Void, Never>?

    init(ytm: YTMClient, cache: LyricsCache = .shared) {
        self.ytm = ytm
        self.cache = cache
        let defaults = UserDefaults.standard
        self.preference = defaults.string(forKey: Self.sourceKey)
            .flatMap(LyricsPreference.init) ?? .automatic
        self.showTranslation = defaults.object(forKey: Self.translationKey) as? Bool ?? true
        self.showLiveLyricsInNowPlaying = defaults.object(forKey: Self.nowPlayingLyricsKey) as? Bool ?? true
        self.preferTranslationInNowPlaying = defaults.object(forKey: Self.nowPlayingTranslationKey) as? Bool ?? false
    }

    /// Returns both original and translated synced lyric lines for Live Activity / Dynamic Island cards.
    func activeLyricPair(at position: TimeInterval) -> (primary: String, translation: String?)? {
        guard showLiveLyricsInNowPlaying,
              let lyrics, lyrics.isSynced,
              let index = lyrics.line(at: position + offset),
              lyrics.lines.indices.contains(index) else { return nil }
        let line = lyrics.lines[index]
        let primary = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !primary.isEmpty else { return nil }
        let trans = showTranslation ? line.translation?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let cleanTrans = (trans?.isEmpty == false) ? trans : nil
        if preferTranslationInNowPlaying, let cleanTrans {
            return (cleanTrans, primary)
        }
        return (primary, cleanTrans)
    }

    /// Returns the active synced lyric line for Dynamic Island & Lock Screen Now Playing, or `nil`
    /// when disabled, unsynced, before the first line, or during an instrumental pause.
    func activeLyricLine(at position: TimeInterval) -> String? {
        guard showLiveLyricsInNowPlaying,
              let lyrics, lyrics.isSynced,
              let index = lyrics.line(at: position + offset),
              lyrics.lines.indices.contains(index) else { return nil }
        let line = lyrics.lines[index]
        let primary = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !primary.isEmpty else { return nil }
        if preferTranslationInNowPlaying,
           let translation = line.translation?.trimmingCharacters(in: .whitespacesAndNewlines),
           !translation.isEmpty {
            return translation
        }
        return primary
    }

    func load(for song: QueueItem?, liveDuration: TimeInterval?) async {
        guard let song else {
            reset()
            return
        }
        let targetID = song.videoID
        let key = LyricsCache.key(videoID: targetID, preference: preference, preferTranslation: showTranslation)
        if videoID == targetID && loadedKey == key && !isLoading {
            return
        }

        loadTask?.cancel()
        videoID = targetID
        offset = offsetStore.offset(for: targetID)
        loadedKey = key
        errorMessage = nil

        if let cached = await cache.get(key: key) {
            guard videoID == targetID, loadedKey == key else { return }
            lyrics = cached
            isLoading = false
            onLyricsChanged?()
            return
        }

        lyrics = nil
        isLoading = true

        let duration = song.duration ?? (liveDuration.flatMap { $0 > 0 ? $0 : nil })
        let pref = preference
        let wantTrans = showTranslation

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let fetched = try await ytm.lyrics(
                    browseID: { [ytm] in
                        if pref == .youTubeMusic {
                            return try await ytm.watchNext(videoID: targetID).lyricsID
                        }
                        return try? await ytm.watchNext(videoID: targetID).lyricsID
                    },
                    title: song.title,
                    artist: song.artist,
                    album: song.album,
                    duration: duration,
                    preferring: pref,
                    preferTranslation: wantTrans
                )
                await cache.set(fetched, for: key)
                guard !Task.isCancelled, self.videoID == targetID, self.loadedKey == key else { return }
                self.lyrics = fetched
                self.isLoading = false
                self.onLyricsChanged?()
            } catch {
                guard !Task.isCancelled, self.videoID == targetID, self.loadedKey == key else { return }
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
        loadTask = task
        await task.value
    }

    func preloadUpNext(_ song: QueueItem?) {
        preloadTask?.cancel()
        guard let song else { return }
        let pref = preference
        let wantTrans = showTranslation
        let key = LyricsCache.key(videoID: song.videoID, preference: pref, preferTranslation: wantTrans)
        preloadTask = Task(priority: .utility) { [ytm, cache] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            if await cache.get(key: key) != nil { return }
            if let fetched = try? await ytm.lyrics(
                browseID: { try? await ytm.watchNext(videoID: song.videoID).lyricsID },
                title: song.title,
                artist: song.artist,
                album: song.album,
                duration: song.duration,
                preferring: pref,
                preferTranslation: wantTrans
            ) {
                await cache.set(fetched, for: key)
            }
        }
    }

    func loadRelated(for videoID: String?) {
        relatedTask?.cancel()
        guard let videoID else {
            relatedTracks = []
            return
        }
        relatedTask = Task { [weak self] in
            guard let self else { return }
            if let radio = try? await ytm.radio(videoID: videoID), !Task.isCancelled {
                relatedTracks = Array(radio.tracks.filter { $0.videoID != videoID }.prefix(20))
            }
        }
    }

    func adjustOffset(by delta: Double) {
        guard let videoID else { return }
        offset = offsetStore.setOffset(offset + delta, for: videoID)
        onLyricsChanged?()
    }

    func resetOffset() {
        guard let videoID else { return }
        offset = offsetStore.setOffset(0, for: videoID)
        onLyricsChanged?()
    }

    func clearCache(reloading song: QueueItem?, liveDuration: TimeInterval?) async {
        loadTask?.cancel()
        preloadTask?.cancel()
        await cache.clear()
        loadedKey = nil
        lyrics = nil
        await load(for: song, liveDuration: liveDuration)
    }

    private func reset() {
        loadTask?.cancel()
        videoID = nil
        loadedKey = nil
        lyrics = nil
        isLoading = false
        errorMessage = nil
        offset = 0
        relatedTracks = []
    }
}

extension LyricsPreference {
    var displayName: String {
        switch self {
        case .automatic: String(localized: "Automatic")
        case .netease: String(localized: "NetEase Cloud Music")
        case .qqMusic: String(localized: "QQ Music")
        case .lrclib: String(localized: "LRCLib")
        case .youTubeMusic: String(localized: "YouTube Music")
        }
    }
}
