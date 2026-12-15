import SwiftUI
import YTMKit

/// Top-level iOS tab layout with a persistent floating mini-player bar above the tab bar and
/// full-screen Now Playing presentation.
struct RootTabView: View {
    let ytm: YTMClient

    @Environment(AccountStore.self) private var account
    @Environment(PlayerEngine.self) private var player
    @Environment(LyricsStore.self) private var lyrics
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(ThemeStore.self) private var theme
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var rootSize: CGSize = CGSize(width: 393, height: 852)

    /// Activates classic 3D Cover Flow mode when a standard iPhone rotates to landscape
    /// (`verticalSizeClass == .compact`), while leaving unfolded iPhone Duo and iPad in adaptive tabs.
    private var isPhoneLandscape: Bool {
        verticalSizeClass == .compact && rootSize.width > rootSize.height
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        ZStack {
            tabViewWithMiniPlayer(selection: $coordinator.selectedTab)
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
        .sheet(isPresented: $coordinator.showSettings) {
            SettingsSheet()
                .environment(account)
                .environment(player)
                .environment(lyrics)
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
                tabStack { path in
                    HomeTabView(ytm: ytm) { route in path.wrappedValue.append(route) }
                }
            }

            Tab("Explore", systemImage: "safari.fill", value: AppTab.explore) {
                tabStack { path in
                    ExploreTabView(ytm: ytm) { route in path.wrappedValue.append(route) }
                }
            }

            Tab("Library", systemImage: "music.note.list", value: AppTab.library) {
                tabStack { path in
                    LibraryTabView(ytm: ytm) { route in path.wrappedValue.append(route) }
                }
            }

            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                tabStack { path in
                    SearchTabView(ytm: ytm) { route in path.wrappedValue.append(route) }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)

        if #available(iOS 26.1, *) {
            tabs
                .preferTabBarInVerticalToolbar()
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory(isEnabled: player.current != nil) {
                    GlassMiniPlayerAccessory {
                        coordinator.showNowPlaying = true
                    }
                }
        } else {
            tabs
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if player.current != nil {
                        MiniPlayerBar {
                            coordinator.showNowPlaying = true
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 54)
                    }
                }
        }
    }

    private func tabStack<Content: View>(@ViewBuilder content: @escaping (Binding<[NavigationRoute]>) -> Content) -> some View {
        TabNavigationContainer(ytm: ytm, content: content)
    }
}

private struct TabNavigationContainer<Content: View>: View {
    let ytm: YTMClient
    @ViewBuilder let content: (Binding<[NavigationRoute]>) -> Content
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
                    case .librarySection(let section, let title):
                        LibrarySectionView(ytm: ytm, section: section, title: title) { path.append($0) }
                    }
                }
        }
    }
}
