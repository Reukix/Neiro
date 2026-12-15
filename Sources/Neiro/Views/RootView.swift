import SwiftUI

enum SidebarItem: Hashable, Codable {
    case home, explore, liked, albums, artists, history, downloads, search
    /// An album (`MPREb_…`) or a playlist (`VL…`).
    case collection(String)
    /// An artist (`UC…`).
    case artist(String)
    /// A page Explore's buttons open: New releases, Charts, Moods & genres, one mood or genre.
    case browse(String, params: String?)
}

extension EnvironmentValues {
    /// The page the main window shows: cards and links set it to open theirs.
    @Entry var page: Binding<SidebarItem>?
    /// How far in from the scroll view's sides the page's own column is. Its scroll view runs on under the
    /// sidebar and Up Next to the window's edges, so the blur macOS draws under the top bar spans the window;
    /// its content is kept in the column by content margins, not the safe area (the blur stops at the safe area).
    @Entry var pageMargins = EdgeInsets()
}

extension View {
    /// The page's loading, empty or error state over it, centred on the page's column.
    func pageStatus(@ViewBuilder _ status: () -> some View) -> some View {
        modifier(PageStatus(status: status()))
    }

    /// How many shelf columns fit across the page's column, as it's resized.
    func shelfColumns(_ columns: Binding<Int>) -> some View {
        modifier(ShelfColumns(columns: columns))
    }
}

private struct PageStatus<Status: View>: ViewModifier {
    let status: Status
    @Environment(\.pageMargins) private var margins

    func body(content: Content) -> some View {
        content.overlay { status.padding(margins) }
    }
}

private struct ShelfColumns: ViewModifier {
    @Binding var columns: Int
    @Environment(\.pageMargins) private var margins

    func body(content: Content) -> some View {
        let sides = margins.leading + margins.trailing
        content.onGeometryChange(for: Int.self) { ShelfView.columns(across: $0.size.width - 8 - sides) } action: {
            columns = $0
        }
    }
}

/// The main window, laid out as in the design: the sidebar as a glass panel inset from the
/// window's edges, the bar of controls across the top of the content, the page under it, and
/// Up Next as a glass panel beside the page.
struct RootView: View {
    private static let panelAnimation = Animation.snappy(duration: 0.3)
    private static let sidebarWidth: CGFloat = 244
    private static let sidebarInset: CGFloat = 8
    private static let collapsedLeadingInset = WindowChrome.sideInset

    /// From the content's leading edge (the bar's, the page's) to the window's: the sidebar's column and the
    /// insets around it.
    private var contentLeading: CGFloat {
        showsSidebar ? Self.sidebarWidth + 3 * Self.sidebarInset : Self.collapsedLeadingInset
    }

    /// From the page's leading edge to the window's.
    private var pageReach: CGFloat { 4 + contentLeading }

    /// From the page's trailing edge to the window's: Up Next's column while it shows, and the inset.
    private var pageTrailingReach: CGFloat {
        4 + WindowChrome.sideInset + (showsUpNext ? WindowChrome.panelWidth + 16 : 0)
    }

    @State private var selection = SidebarItem.atLaunch
    /// Pages visited before and after this one, for Back and Forward.
    @State private var back: [SidebarItem] = []
    @State private var forward: [SidebarItem] = []
    @State private var traveling = false
    @State private var showsSidebar = true
    @State private var showsUpNext = false
    @State private var showsNowPlaying = false
    @State private var isFullScreen = false
    /// ⇧⌘S: the + of the player on screen opens Save to Playlist.
    @State private var savesToPlaylist = false
    /// The New Playlist sheet, from ⌘N, the sidebar's +, a song menu or Save Queue as Playlist….
    @State private var newPlaylist: NewPlaylistRequest?
    /// The Open Link sheet, from File › Open Link… (⌘U) or ⌘V with a link copied.
    @State private var openLink: OpenLinkRequest?
    /// Full screen's window buttons coming down with the menu bar.
    @State private var reveal = FullScreenReveal()
    @Environment(Account.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager
    @State private var query = ""
    @State private var submittedQuery = ""
    @State private var searchFocusRequest = 0
    @AppStorage("playerStyle") private var style = PlayerStyle.toolbar
    @FocusState private var pageHasFocus: Bool
    @Namespace private var cover

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(alignment: .top, spacing: 16) {
                page
                    .id(selection)
                    .transition(.rise(reduceMotion: reduceMotion))
                    // Its scroll view runs on under the sidebar and Up Next to the window's edges, its content
                    // where it was (pageMargins): the blur macOS draws under the top bar spans a scroll view.
                    .contentMargins(.leading, pageReach, for: .scrollContent)
                    .contentMargins(.trailing, pageTrailingReach, for: .scrollContent)
                    .environment(\.pageMargins,
                                 EdgeInsets(top: 0, leading: pageReach, bottom: 0, trailing: pageTrailingReach))
                    .padding(.leading, -pageReach)
                    .padding(.trailing, -pageTrailingReach)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scrollBounceBehavior(.basedOnSize)
                    // Up Next or Sidebar coming or going: the page takes its new width at once and
                    // only the panel moves. Animated, a grid reflowed mid-way and its cards wobbled.
                    .transaction(value: showsUpNext) { $0.animation = nil }
                    .transaction(value: showsSidebar) { $0.animation = nil }
                    // The window's first focus, and again on each new page (its old one going
                    // took focus with it): not the search field (Space would type into it) nor,
                    // with keyboard navigation on, Shuffle. defaultFocus alone loses.
                    .focusable()
                    .focusEffectDisabled()
                    .focused($pageHasFocus)
                    // Again when it's built anew (Home, signing in at launch: its old one going took focus
                    // with it, to the sidebar's first row). A moment after: asked for at once, it's ignored
                    // when the deployment target is macOS 15, and focus stays where macOS put it.
                    .task(id: pageIdentity) {
                        await Task.yield()
                        pageHasFocus = true
                    }
                    .linkDrop(.play, cornerRadius: 16)
                if showsUpNext {
                    // Built only while it shows: hidden, it still rebuilt on every queue change.
                    UpNextView { showsUpNext = false }
                        .linkDrop(.addToQueue, cornerRadius: WindowChrome.panelCornerRadius)
                        .frame(width: WindowChrome.panelWidth)
                        .padding(.bottom, WindowChrome.sideInset)
                        .transition(.slide(reduceMotion: reduceMotion))
                }
            }
            .animation(.spring(duration: 0.4, bounce: 0.2), value: selection)
            .overlay(alignment: .bottom) {   // above the floating bar, centred under the page
                if !showsNowPlaying { PlaylistChangeBanner().padding(.bottom, 22) }
            }
            // As in the design, the floating bar runs the whole width, under Up Next too.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if style == .bar { PlayerBar(showsUpNext: $showsUpNext, cover: cover) }
            }
            .padding(.leading, contentLeading)
            .padding(.trailing, WindowChrome.sideInset)
            // The bar over the page: the page scrolls on under its glass and macOS's soft blur, its content
            // starting below it. Stacked above the page, it stopped at the bar's edge (on macOS 26 a hard cut).
            // On the whole window, the sidebar laid over it: macOS draws the blur only as wide as the view
            // the bar is on.
            .topBar(spacing: WindowChrome.panelGap) {
                TopBar(canGoBack: !back.isEmpty, canGoForward: !forward.isEmpty,
                       goBack: { travel(from: &back, to: &forward) },
                       goForward: { travel(from: &forward, to: &back) },
                       showsSidebar: showsSidebar, showSidebar: { showsSidebar = true },
                       showsUpNext: $showsUpNext, cover: cover)
                    .padding(.top, WindowChrome.topInset)
                    // Full screen: below the menu bar, on a sheet of blur over the page.
                    .background(alignment: .bottom) {
                        MenuBarBackdrop(reveal: reveal, barHeight: WindowChrome.topInset + WindowChrome.toolbarHeight)
                            .padding(.horizontal, -16)
                    }
                    .followsMenuBar(reveal)
                    .padding(.leading, contentLeading)
                    .padding(.trailing, WindowChrome.sideInset)
            }
            if showsSidebar {
                Sidebar(selection: $selection, query: $query, searchFocusRequest: searchFocusRequest,
                        search: search, cover: cover, showsUpNext: $showsUpNext)
                    .frame(width: Self.sidebarWidth)
                    .padding(Self.sidebarInset)
                    .followsMenuBar(reveal)   // full screen: the window buttons land in its top row
                    .zIndex(1)   // over the page while the cover flies back into its player card
                    .transition(.slide(from: .leading, reduceMotion: reduceMotion).animation(Self.panelAnimation))
            }
        }
        .animation(Self.panelAnimation, value: showsUpNext)
        .overlay(alignment: .topLeading) {
            if showsSidebar && !showsNowPlaying {
                SidebarToggle(showsSidebar: true) { showsSidebar = false }
                    .padding(.top, WindowChrome.topInset + (WindowChrome.toolbarHeight - SidebarToggle.size) / 2)
                    .padding(.leading, 206)
                    .followsMenuBar(reveal)
            }
        }
        .background { WindowWash() }
        .background {
            Button("Search") {
                if showsSidebar {
                    searchFocusRequest += 1
                } else {
                    // Once it's in: a SearchField takes the count it's made with as already seen.
                    withAnimation(Self.panelAnimation) { showsSidebar = true } completion: { searchFocusRequest += 1 }
                }
            }
            .keyboardShortcut("f")
            .buttonStyle(.plain)
            .opacity(0)
            .accessibilityHidden(true)
        }
        .ignoresSafeArea()
        .toolbar {
            // Keep a permanent 1×1 principal item so macOS always uses the tall toolbar titlebar
            // (locking the traffic lights to x=19..79, y=19..33 in every state and avoiding any
            // titlebar-height jump when Now Playing closes), without overlapping the collapsed
            // sidebar toggle or Now Playing's close button at x=104..140.
            ToolbarItem(placement: .principal) {
                FullScreenToolbarHook(reveal: reveal)
                    .frame(width: 1, height: 1)
                    .accessibilityHidden(true)
            }
            .sharedBackgroundHidden()
            // Now Playing's Close, just after the window's buttons: the toolbar takes clicks there. In full
            // screen it comes down with the menu bar, beside them, while the header's steps back (NowPlayingView).
            if showsNowPlaying {
                ToolbarItem(placement: .navigation) {
                    Button("Close Now Playing", systemImage: "chevron.down") { showsNowPlaying = false }
                        .keyboardShortcut(isFullScreen ? nil : .cancelAction)
                }
            }
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        // Full screen: no band (FullScreenToolbarHook). The window buttons come down with the menu
        // bar; the sidebar and the bar of controls move down for them, the page stays still.
        .windowToolbarFullScreenVisibility(.onHover)
        .background { FullScreenReader(isFullScreen: $isFullScreen) }
        .onChange(of: showsNowPlaying) { _, shows in
            if !shows { pageHasFocus = true }   // back to the page, not the toolbar's first button
        }
        .onChange(of: selection) { old, _ in
            if traveling {
                traveling = false
            } else {
                back.append(old)
                forward.removeAll()
            }
        }
        .onChange(of: selection) { _, page in page.remember() }
        .onChange(of: account.identity) { old, new in
            // Another account: Home, and Back starts over (a page of the last one's may not be this one's).
            guard old != nil, new != nil else { return }
            if selection != .home {
                traveling = true
                selection = .home
            }
            back.removeAll()
            forward.removeAll()
        }
        .overlay {
            if showsNowPlaying {
                // A quick fade, while the cover flies between the bar and its place here.
                NowPlayingView(cover: cover)
                    .ignoresSafeArea()
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.15), value: showsNowPlaying)
        .overlay(alignment: .bottom) {
            if showsNowPlaying { PlaylistChangeBanner().padding(.bottom, 22) }
        }
        .environment(\.showsNowPlaying, $showsNowPlaying)
        .environment(\.isFullScreen, isFullScreen)
        .environment(reveal)
        .environment(\.page, $selection)
        .environment(\.saveToPlaylistRequest, $savesToPlaylist)
        .environment(\.newPlaylist, $newPlaylist)
        .sheet(item: $newPlaylist, content: NewPlaylistSheet.init)
        .openLinkSheet($openLink)
        .focusedSceneValue(\.nowPlaying, $showsNowPlaying)
        .focusedSceneValue(\.showsSidebar, $showsSidebar)
        .focusedSceneValue(\.saveToPlaylist, $savesToPlaylist)
        .focusedSceneValue(\.newPlaylist, $newPlaylist)
        // Save to Playlist's changes go on this window's undo list, wherever they were made.
        .onChange(of: undoManager, initial: true) { account.saver.undoManager = undoManager }
        #if DEBUG
        .modifier(DevWindowHooks(selection: $selection, showsUpNext: $showsUpNext, showsNowPlaying: $showsNowPlaying,
                                 query: $query, submittedQuery: submittedQuery, search: search))
        #endif
    }

    /// Which page shows, and what builds it anew in place (`page`'s ids).
    private var pageIdentity: [AnyHashable] { [selection, account.identity, account.restrictedMode] }

    @ViewBuilder private var page: some View {
        switch selection {
        case .home:
            // Signing in or out, or another account, reloads Home, as does Restricted Mode.
            HomeView().id([account.identity as AnyHashable, account.restrictedMode])
        case .liked:
            LikedSongsView()
        case .albums:
            LibraryView(section: .albums, title: "Albums").id(account.identity)
        case .artists:
            LibraryView(section: .artists, title: "Artists").id(account.identity)
        case .history:
            HistoryView()
        case .downloads:
            DownloadsView()
        case .search:
            SearchView(query: submittedQuery)
        case .collection(let id):
            CollectionView(browseID: id)
        case .artist(let id):
            ArtistView(browseID: id)
        case .explore:
            BrowseView(browseID: "FEmusic_explore", title: String(localized: "Explore"))
        case .browse(let id, let params):
            BrowseView(browseID: id, params: params)
        }
    }

    private func search() {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        submittedQuery = query
        selection = .search
    }

    /// Back or Forward: the page we leave goes on the other list.
    private func travel(from: inout [SidebarItem], to: inout [SidebarItem]) {
        guard let page = from.popLast() else { return }
        to.append(selection)
        traveling = true
        selection = page
    }
}

/// The window's ground: the playing song's cover, blurred into a wash of its colours across the
/// top, fading into the ground below. The sidebar's and the bar's glass pick it up. It reads the
/// song itself, so a new song redraws just this, not the window around it.
private struct WindowWash: View {
    @Environment(Player.self) private var player

    var body: some View {
        Color.canvas
            .overlay(alignment: .top) {
                GeometryReader { geo in
                    let width = max(geo.size.width + 240, 240)
                    let base: CGFloat = 160
                    let scale = width / base
                    let artHeight = 620 / scale
                    let blurPad = 80 / scale
                    // Blurred small, flattened, then scaled up (as in NowPlayingView's LivingArtwork):
                    // avoids running a live 80 pt blur across the window behind every 120 Hz scroll frame.
                    ArtworkView(url: player.current?.artworkURL)
                        .frame(width: base, height: artHeight)
                        .padding(.bottom, blurPad)
                        .blur(radius: blurPad)
                        .saturation(1.3)
                        .drawingGroup()
                        .scaleEffect(scale, anchor: .topLeading)
                        .offset(x: -120, y: -220)
                        .opacity(0.45)
                        .id(player.current?.artworkURL)
                        .transition(.opacity)
                }
                .frame(height: 470)
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                             .init(color: .clear, location: 0.92)],
                                     startPoint: .top, endPoint: .bottom))
                .animation(.easeInOut(duration: 0.8), value: player.current?.artworkURL)
            }
            .accessibilityHidden(true)
    }
}
