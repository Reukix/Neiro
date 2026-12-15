import SwiftUI
import YTMKit

@main
struct NeiroiOSApp: App {
    @State private var ytm: YTMClient
    @State private var account: AccountStore
    @State private var player: PlayerEngine
    @State private var lyrics: LyricsStore
    @State private var downloads: DownloadStore
    @State private var theme: ThemeStore
    @State private var coordinator: AppCoordinator
    @State private var liveActivity = LiveActivityManager()

    init() {
        let lang = Locale.current.language.languageCode?.identifier ?? "en"
        let region = Locale.current.region?.identifier ?? "US"
        let client = YTMClient(hl: lang, gl: region)
        let accountStore = AccountStore(ytm: client)
        let playerEngine = PlayerEngine(ytm: client)
        let lyricsStore = LyricsStore(ytm: client)
        let downloadStore = DownloadStore(ytm: client)
        let themeStore = ThemeStore()
        let appCoordinator = AppCoordinator()
        let activityManager = LiveActivityManager()

        NeiroRuntimeBridge.shared.bind(ytm: client, player: playerEngine, coordinator: appCoordinator)

        playerEngine.bindLocalDownloads { [weak downloadStore] videoID in
            downloadStore?.localStream(for: videoID)
        }

        playerEngine.bindLikeActions(
            isLiked: {
                guard let id = playerEngine.current?.videoID else { return false }
                return accountStore.isLiked(id)
            },
            toggle: {
                guard let id = playerEngine.current?.videoID else { return }
                Task {
                    await accountStore.toggleLike(videoID: id)
                    playerEngine.syncNowPlaying()
                }
            }
        )

        lyricsStore.onLyricsChanged = { [weak playerEngine] in
            playerEngine?.syncNowPlaying()
        }

        playerEngine.bindLyrics(
            liveLine: { [weak lyricsStore] position in
                lyricsStore?.activeLyricLine(at: position)
            },
            onTrackChanged: { [weak lyricsStore] current, upNext, duration in
                guard let lyricsStore else { return }
                Task {
                    await lyricsStore.load(for: current, liveDuration: duration)
                    lyricsStore.preloadUpNext(upNext)
                    lyricsStore.loadRelated(for: current?.videoID)
                }
            }
        )

        playerEngine.bindLiveActivitySync { [weak lyricsStore, weak themeStore, weak activityManager] song, isPlaying, position, duration, _ in
            guard let activityManager else { return }
            let pair = isPlaying ? lyricsStore?.activeLyricPair(at: position) : nil
            activityManager.sync(
                song: song,
                isPlaying: isPlaying,
                position: position,
                duration: duration,
                liveLyric: pair?.primary,
                translation: pair?.translation,
                accent: themeStore?.accentUIColor ?? .systemRed
            )
        }

        _ytm = State(initialValue: client)
        _account = State(initialValue: accountStore)
        _player = State(initialValue: playerEngine)
        _lyrics = State(initialValue: lyricsStore)
        _downloads = State(initialValue: downloadStore)
        _theme = State(initialValue: themeStore)
        _coordinator = State(initialValue: appCoordinator)
        _liveActivity = State(initialValue: activityManager)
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
                    await account.restoreIfAvailable()
                    if let current = player.current {
                        await lyrics.load(for: current, liveDuration: player.duration)
                        lyrics.preloadUpNext(player.upNext)
                        lyrics.loadRelated(for: current.videoID)
                    }
                }
                .onChange(of: player.upNext?.videoID) {
                    lyrics.preloadUpNext(player.upNext)
                }
                .onChange(of: theme.preset) {
                    player.syncNowPlaying()
                }
                .onOpenURL { url in
                    Task {
                        await NeiroLinkHandler.handle(url: url, ytm: ytm, player: player, coordinator: coordinator)
                    }
                }
        }
    }
}
