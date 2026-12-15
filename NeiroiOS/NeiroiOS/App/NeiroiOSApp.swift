import SwiftUI
import YTMKit

@main
struct NeiroiOSApp: App {
    @State private var ytm: YTMClient
    @State private var account: AccountStore
    @State private var player: PlayerEngine
    @State private var lyrics: LyricsStore
    @State private var coordinator = AppCoordinator()

    init() {
        let lang = Locale.current.language.languageCode?.identifier ?? "en"
        let region = Locale.current.region?.identifier ?? "US"
        let client = YTMClient(hl: lang, gl: region)
        let accountStore = AccountStore(ytm: client)
        let playerEngine = PlayerEngine(ytm: client)
        let lyricsStore = LyricsStore(ytm: client)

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

        _ytm = State(initialValue: client)
        _account = State(initialValue: accountStore)
        _player = State(initialValue: playerEngine)
        _lyrics = State(initialValue: lyricsStore)
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(ytm: ytm)
                .environment(account)
                .environment(player)
                .environment(lyrics)
                .environment(coordinator)
                .tint(NeiroTheme.moonGold)
                .task {
                    await account.restoreIfAvailable()
                }
                .onChange(of: player.current?.videoID) {
                    Task {
                        await lyrics.load(for: player.current, liveDuration: player.duration)
                        lyrics.preloadUpNext(player.upNext)
                        lyrics.loadRelated(for: player.current?.videoID)
                    }
                }
                .onChange(of: player.upNext?.videoID) {
                    lyrics.preloadUpNext(player.upNext)
                }
        }
    }
}
