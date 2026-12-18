import SwiftUI
import YTMKit

/// Top-level iOS tab layout with a persistent floating mini-player bar above the tab bar,
/// optional unfolded iPhone Duo / iPad side lyrics drawer, landscape 3D Cover Flow,
/// and full-screen Now Playing presentation.
struct RootTabView: View {
    let ytm: YTMClient

    @Environment(AccountStore.self) private var account
    @Environment(PlayerEngine.self) private var player
    @Environment(LyricsStore.self) private var lyrics
    @Environment(DownloadStore.self) private var downloads
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(ThemeStore.self) private var theme
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var rootSize: CGSize = CGSize(width: 393, height: 852)

    /// Activates classic 3D Cover Flow mode when a standard iPhone rotates to landscape
    /// (`verticalSizeClass == .compact`), while leaving unfolded iPhone Duo and iPad in adaptive tabs.
    private var isPhoneLandscape: Bool {
        verticalSizeClass == .compact && rootSize.width > rootSize.height
    }

    /// Shows the optional side-by-side Live Lyrics / Queue drawer on unfolded iPhone Duo (`951×669`) and iPad.
    private var showsDuoSideDrawer: Bool {
        !isPhoneLandscape
            && verticalSizeClass == .regular
            && rootSize.width >= 660
            && coordinator.showDuoSidePanel
            && player.current != nil
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        ZStack {
            HStack(spacing: 0) {
                tabViewWithMiniPlayer(selection: $coordinator.selectedTab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if showsDuoSideDrawer {
                    DuoSidePlayerPanel()
                        .frame(width: min(max(rootSize.width * 0.34, 300), 370))
                        .padding(.vertical, 10)
                        .padding(.trailing, 12)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: showsDuoSideDrawer)
            .opacity(isPhoneLandscape ? 0 : 1)
            .allowsHitTesting(!isPhoneLandscape)

            if isPhoneLandscape {
                LandscapeCoverFlowView(ytm: ytm)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: isPhoneLandscape)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            if size.width > 0 && size.height > 0 {
                rootSize = size
            }
        }
        .fullScreenCover(isPresented: $coordinator.showNowPlaying) {
            NowPlayingSheet()
                .environment(account)
                .environment(player)
                .environment(lyrics)
                .environment(downloads)
                .environment(coordinator)
                .environment(theme)
                .tint(theme.accent)
                .presentationBackground(.clear)
        }
        .sheet(isPresented: $coordinator.showSignIn) {
            SignInSheet { cookies in
                Task { await account.signIn(cookies: cookies) }
            }
            .tint(theme.accent)
        }
        .sheet(isPresented: $coordinator.showSettings, onDismiss: {
            if coordinator.pendingSignInAfterSettings {
                coordinator.pendingSignInAfterSettings = false
                coordinator.showSignIn = true
            }
        }) {
            SettingsSheet()
                .environment(account)
                .environment(player)
                .environment(lyrics)
                .environment(downloads)
                .environment(coordinator)
                .environment(theme)
                .tint(theme.accent)
        }
        .sheet(item: Binding(
            get: { coordinator.isPresentingModalDetail ? nil : coordinator.playlistPickerTrack },
            set: { coordinator.playlistPickerTrack = $0 }
        )) { track in
            AddToPlaylistSheet(track: track, ytm: ytm)
                .environment(account)
                .environment(theme)
                .tint(theme.accent)
        }
    }

    @ViewBuilder
    private func tabViewWithMiniPlayer(selection: Binding<AppTab>) -> some View {
        let tabs = TabView(selection: selection) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                tabStack(for: .home) { path in
                    HomeTabView(ytm: ytm) { route in path.wrappedValue.append(route) }
                }
            }

            Tab("Explore", systemImage: "safari.fill", value: AppTab.explore) {
                tabStack(for: .explore) { path in
                    ExploreTabView(ytm: ytm) { route in path.wrappedValue.append(route) }
                }
            }

            Tab("Library", systemImage: "music.note.list", value: AppTab.library) {
                tabStack(for: .library) { path in
                    LibraryTabView(ytm: ytm) { route in path.wrappedValue.append(route) }
                }
            }

            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                tabStack(for: .search) { path in
                    SearchTabView(ytm: ytm) { route in path.wrappedValue.append(route) }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)

        if #available(iOS 26.1, *) {
            tabs
                .preferTabBarInVerticalToolbar()
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory(isEnabled: player.current != nil && !showsDuoSideDrawer) {
                    GlassMiniPlayerAccessory {
                        coordinator.showNowPlaying = true
                    }
                }
        } else {
            tabs
                .overlay(alignment: .bottom) {
                    if player.current != nil && !showsDuoSideDrawer {
                        MiniPlayerBar {
                            coordinator.showNowPlaying = true
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 54)
                    }
                }
        }
    }

    private func tabStack<Content: View>(
        for tab: AppTab,
        @ViewBuilder content: @escaping (Binding<[NavigationRoute]>) -> Content
    ) -> some View {
        TabNavigationContainer(
            tab: tab,
            ytm: ytm,
            isLandscapeCoverFlowActive: isPhoneLandscape,
            content: content
        )
    }
}

private struct TabNavigationContainer<Content: View>: View {
    let tab: AppTab
    let ytm: YTMClient
    let isLandscapeCoverFlowActive: Bool
    @ViewBuilder let content: (Binding<[NavigationRoute]>) -> Content

    @Environment(AppCoordinator.self) private var coordinator
    @State private var path: [NavigationRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            content($path)
                .navigationDestination(for: NavigationRoute.self) { route in
                    switch route {
                    case .collection(let browseID, let title):
                        CollectionDetailView(ytm: ytm, browseID: browseID, initialTitle: title) {
                            path.append($0)
                        }
                    case .artist(let browseID, let name):
                        ArtistDetailView(ytm: ytm, browseID: browseID, initialName: name) {
                            path.append($0)
                        }
                    case .browse(let browseID, let params, let title):
                        BrowseDetailView(ytm: ytm, browseID: browseID, params: params, initialTitle: title) {
                            path.append($0)
                        }
                    case .likedSongs:
                        LikedSongsView(ytm: ytm) { path.append($0) }
                    case .history:
                        HistoryView(ytm: ytm) { path.append($0) }
                    case .downloads:
                        DownloadsView()
                    case .librarySection(let section, let title):
                        LibrarySectionView(ytm: ytm, section: section, title: title) { path.append($0) }
                    }
                }
        }
        .onChange(of: coordinator.pendingRoute, initial: true) { _, nextRoute in
            guard !isLandscapeCoverFlowActive, let nextRoute, coordinator.selectedTab == tab else { return }
            coordinator.pendingRoute = nil
            if path.last != nextRoute {
                path.append(nextRoute)
            }
        }
        .onChange(of: coordinator.selectedTab) { _, activeTab in
            guard !isLandscapeCoverFlowActive, activeTab == tab, let nextRoute = coordinator.pendingRoute else { return }
            coordinator.pendingRoute = nil
            if path.last != nextRoute {
                path.append(nextRoute)
            }
        }
        .onChange(of: isLandscapeCoverFlowActive) { _, isLandscape in
            guard !isLandscape, coordinator.selectedTab == tab, let nextRoute = coordinator.pendingRoute else { return }
            coordinator.pendingRoute = nil
            if path.last != nextRoute {
                path.append(nextRoute)
            }
        }
    }
}
