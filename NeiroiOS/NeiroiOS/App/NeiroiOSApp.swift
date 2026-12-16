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
        }
    }
}
