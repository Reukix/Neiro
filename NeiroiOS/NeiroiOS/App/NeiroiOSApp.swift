import SwiftUI
import YTMKit

@main
struct NeiroiOSApp: App {
    @State private var ytm: YTMClient
    @State private var account: AccountStore
    @State private var player: PlayerEngine
    @State private var lyrics: LyricsStore
    @State private var downloads: DownloadStore
    @State private var theme = ThemeStore()
    @State private var coordinator = AppCoordinator()

    init() {
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.httpShouldSetCookies = false
        sessionConfig.httpCookieAcceptPolicy = .never
        sessionConfig.urlCache = nil
        let ytmSession = URLSession(configuration: sessionConfig)
        let client = YTMClient(session: ytmSession, locale: .current)
        let accountStore = AccountStore(ytm: client)
        let playerEngine = PlayerEngine(ytm: client)
        let lyricsStore = LyricsStore(ytm: client)
        let downloadStore = DownloadStore(ytm: client)

        playerEngine.bindLocalDownloads { [weak downloadStore] videoID in
            downloadStore?.localStream(for: videoID)
        }

        playerEngine.bindLikeActions(
            isLiked: { [weak playerEngine, weak accountStore] in
                guard let id = playerEngine?.current?.videoID, let accountStore else { return false }
                return accountStore.isLiked(id)
            },
            toggle: { [weak playerEngine, weak accountStore] in
                guard let id = playerEngine?.current?.videoID, let accountStore else { return }
                Task {
                    await accountStore.toggleLike(videoID: id)
                    playerEngine?.syncNowPlaying()
                }
            }
        )

        lyricsStore.onLyricsChanged = { [weak playerEngine] in
            playerEngine?.syncNowPlaying()
        }
        lyricsStore.onPreferencesChanged = { [weak playerEngine, weak lyricsStore] in
            guard let playerEngine, let lyricsStore, let current = playerEngine.current else { return }
            Task {
                await lyricsStore.load(for: current, liveDuration: playerEngine.duration)
            }
        }

        final class TrackChangeTracker: @unchecked Sendable {
            var task: Task<Void, Never>?
        }
        let tracker = TrackChangeTracker()

        playerEngine.bindLyrics(
            liveLine: { [weak lyricsStore, weak playerEngine] position in
                lyricsStore?.activeLyricLine(at: position, forVideoID: playerEngine?.current?.videoID)
            },
            onTrackChanged: { [weak lyricsStore, weak playerEngine] current, upNext, duration in
                tracker.task?.cancel()
                guard let lyricsStore else { return }
                let targetID = current?.videoID
                tracker.task = Task {
                    await lyricsStore.load(for: current, liveDuration: duration)
                    guard !Task.isCancelled, playerEngine?.current?.videoID == targetID else { return }
                    lyricsStore.preloadUpNext(upNext)
                    lyricsStore.loadRelated(for: targetID)
                }
            }
        )

        _ytm = State(initialValue: client)
        _account = State(initialValue: accountStore)
        _player = State(initialValue: playerEngine)
        _lyrics = State(initialValue: lyricsStore)
        _downloads = State(initialValue: downloadStore)
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(ytm: ytm)
                .environment(account)
                .environment(player)
                .environment(lyrics)
                .environment(downloads)
                .environment(theme)
                .environment(coordinator)
                .tint(theme.accent)
                .task {
                    async let restoreAccount: Void = account.restoreIfAvailable()
                    async let loadInitialLyrics: Void = { @MainActor in
                        if let current = player.current {
                            await lyrics.load(for: current, liveDuration: player.duration)
                            lyrics.preloadUpNext(player.upNext)
                            lyrics.loadRelated(for: current.videoID)
                        }
                    }()
                    _ = await (restoreAccount, loadInitialLyrics)
                    player.syncNowPlaying()
                }
                .onChange(of: player.upNext?.videoID) {
                    lyrics.preloadUpNext(player.upNext)
                }
        }
    }
}
