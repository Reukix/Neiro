import SwiftUI
import YTMKit

@main
struct NeiroApp: App {
    @State private var player: Player
    @State private var account: Account
    @State private var downloads: Downloads
    @State private var sleepTimer: SleepTimer
    @State private var extras: SongExtras
    @State private var discordPresence: DiscordPresence
    @State private var updates: UpdateChecker
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @AppStorage("menuBarExtra") private var showsMenuBarExtra = true
    @AppStorage("appearance") private var appearance = AppearanceMode.automatic
    @AppStorage("accent") private var accent = AccentChoice.gold
    @State private var hasLoaded = false

    /// Neiro's own data (what was playing, Recently played); nil if it won't open, and they aren't kept.
    private let database = NeiroApp.openDatabase()
    /// The mini player was open at quit: it opens alone, in the main window's place. Read once, at launch.
    private static let opensMiniPlayer = UserDefaults.standard.bool(forKey: AppDelegate.miniPlayerOpenKey)

    private static func openDatabase() -> AppDatabase? {
        do { return try AppDatabase(at: AppDatabase.file) } catch {
            devLog("database: \(error)")
            return nil
        }
    }

    /// A downloaded song plays from its file, offline, and isn't reported to History.
    nonisolated private static func stream(_ videoID: String, downloads: Downloads) async throws -> ResolvedStream {
        if let local = await downloads.localStream(videoID) { return local }
        let stream = try await ytm.stream(videoID: videoID, opus: true)
        // Opus plays from OpusServer; where that won't start, AAC does.
        if stream.opusInitSegment != nil, await !OpusServer.shared.start() {
            return try await ytm.stream(videoID: videoID)
        }
        return stream
    }

    /// Plays reach the account's History unless Settings › General says not to.
    nonisolated private static func report(_ tracking: PlaybackTracking, played: TimeInterval) async {
        guard UserDefaults.standard.object(forKey: "reportHistory") as? Bool ?? true else { return }
        do {
            try await ytm.reportPlayback(tracking, played: played)
            await devLog("history: reported \(Int(played))s played")
        } catch {
            await devLog("history report failed: \(error.localizedDescription)")
        }
    }

    nonisolated private static func radio(_ from: Player.RadioFrom) async throws -> Player.RadioSongs {
        let page = switch from {
        case .song(let videoID): try await ytm.radio(videoID: videoID)
        case .more(let continuation): try await ytm.radio(continuation: continuation)
        }
        return Player.RadioSongs(items: page.tracks.map(QueueItem.init), more: page.continuation)
    }

    init() {
        #if DEBUG
        HangWatch.shared.start()   // from the first moment, so a slow launch shows too
        #endif
        // Artwork comes through AsyncImage → URLSession.shared; give it room to stay cached.
        URLCache.shared = URLCache(memoryCapacity: 64 << 20, diskCapacity: 512 << 20)
        let downloads = Downloads()
        _downloads = State(initialValue: downloads)
        let player = Player(resolve: { try await NeiroApp.stream($0, downloads: downloads) },
                            radio: NeiroApp.radio, report: NeiroApp.report, musicEdge: MusicEdges.find)
        let account = Account()
        if let database {
            do {
                if let saved = try database.savedQueue() { player.restore(saved) }
            } catch {
                devLog("database: couldn't read the saved queue: \(error)")
            }
            player.recent.load(from: database)
            account.searches.load(from: database)
        }
        _player = State(initialValue: player)
        _account = State(initialValue: account)
        _sleepTimer = State(initialValue: SleepTimer(player: player))
        let extras = SongExtras()
        extras.watchForMenuBar(player: player)
        _extras = State(initialValue: extras)
        SongNotifications.watch(player)
        let discordPresence = DiscordPresence(player: player)
        discordPresence.start()
        _discordPresence = State(initialValue: discordPresence)
        let updates = UpdateChecker()
        updates.start()
        _updates = State(initialValue: updates)
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .frame(minWidth: 980, minHeight: 600)
                .environment(player)
                .environment(account)
                .environment(downloads)
                .environment(extras)
                .tint(accent.tint)
                // NSApp's appearance reaches every window (Settings, the mini player, the menu bar
                // item); preferredColorScheme would only reach this one.
                .onChange(of: appearance, initial: true) { NSApp.appearance = appearance.nsAppearance }
                .onAppear(perform: wireUp)
                .onChange(of: account.recentlyPlayedScope, initial: true, scopeRecentlyPlayed)
                .task { await load() }
                .alert("Couldn't Download", isPresented: $downloads.showsProblem, presenting: downloads.problem) { _ in
                    Button("OK", role: .cancel) {}
                } message: { Text($0) }
        }
        .defaultLaunchBehavior(Self.opensMiniPlayer ? .suppressed : .presented)
        .commands {
            PlayerCommands(player: player, account: account)
            SaveToPlaylistCommands(player: player, account: account)
            OpenLinkCommands()
            UpdateCommands(updates: updates)
        }
        // Its level and Spaces follow its ⋯ menu (MiniPlayerWindowStyle). Back at launch if it was open
        // at quit (AppDelegate); Window › Switch to Mini Player stands in for the menu item it would add.
        Window("Mini Player", id: MiniPlayer.id) {
            MiniPlayerView()
                .environment(player)
                .environment(account)
                .environment(downloads)   // SongMenu's, in its Up Next and Track Info
                .environment(extras)
                .tint(accent.tint)
                .onChange(of: appearance, initial: true) { NSApp.appearance = appearance.nsAppearance }
                .onAppear(perform: wireUp)
                .onChange(of: account.recentlyPlayedScope, initial: true, scopeRecentlyPlayed)
                .task { await load() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .defaultPosition(.topTrailing)
        .defaultLaunchBehavior(Self.opensMiniPlayer ? .presented : .suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()
        // Floating, like Tic's: it's waiting on an answer. Never restored or in the Window menu: it only
        // means something while there's an update or a check to show.
        Window("Software Update", id: UpdateWindow.id) {
            UpdateView().environment(updates).tint(accent.tint)
        }
        .windowLevel(.floating)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()
        Settings {
            SettingsView()
                .environment(player)
                .environment(account)
                .environment(extras)
                .environment(updates)
                .tint(accent.tint)
        }
        MenuBarExtra(isInserted: $showsMenuBarExtra) {
            MenuBarPlayer()
                .environment(player)
                .environment(account)
                .environment(sleepTimer)
                .environment(extras)
                .environment(updates)
                .tint(accent.tint)
        } label: {
            MenuBarLabel(extras: extras, updates: updates)
        }
        .menuBarExtraStyle(.window)
    }

    /// Whichever window opens first (the main one, or the mini player on its own) hands the app's
    /// pieces to the Dock menu and the key monitor. Each step is safe to repeat.
    private func wireUp() {
        SpaceToPlay.install(player)
        appDelegate.player = player
        appDelegate.database = database
        appDelegate.account = account
        appDelegate.updates = updates
        appDelegate.openWindow = openWindow
        #if DEBUG
        DevHarness.start(player: player, account: account)
        #endif
    }

    /// Each account's own Recently played; signed in but not yet known, the last one's stays.
    private func scopeRecentlyPlayed(_: String?, _ scope: String?) {
        guard let scope else { return }
        player.recent.scope(to: scope)
        account.searches.scope(to: scope)
        account.saver.scope(to: scope)
    }

    /// Downloads, the account and its playlists, once per launch, from whichever window opens first.
    private func load() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await downloads.load()   // first: offline, it's all there is to play
        await account.restore()
        await downloads.refreshPlaylists()
    }

}
