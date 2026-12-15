import SwiftUI
import YTMKit

/// The sidebar: a glass panel inset from the window's edges, holding the window's own close,
/// minimise and zoom buttons, the search field, and the pages.
struct Sidebar: View {
    @Binding var selection: SidebarItem
    @Binding var query: String
    let searchFocusRequest: Int
    let search: () -> Void
    let cover: Namespace.ID
    @Binding var showsUpNext: Bool
    @Environment(Account.self) private var account
    @AppStorage("playerStyle") private var style = PlayerStyle.toolbar
    @Environment(Player.self) private var player
    @State private var signingIn = false
    /// The Playlists heading's +: the New Playlist sheet, for an empty one.
    @Environment(\.newPlaylist) private var newPlaylistSheet
    @Environment(\.openLink) private var openLink
    @State private var searchClearRequest = 0
    /// The playlist whose name is being changed in its row.
    @State private var renaming: String?
    /// The playlist songs are being dragged over.
    @State private var dropTarget: String?
    /// The playlist Delete Playlist… asks about.
    @State private var doomed: PlaylistCard?
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 40)   // the window's buttons sit here; top-right holds the sidebar toggle
                .titleBarArea()
                .padding(.trailing, 42)
            searchField.padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(.home, "Home", "house")
                    row(.explore, "Explore", "safari")
                    if account.isSignedIn {
                        heading("Library")
                        row(.liked, "Liked Songs", "hand.thumbsup")
                        row(.albums, "Albums", "opticaldisc")
                        row(.artists, "Artists", "person")
                        row(.history, "History", "clock")
                        row(.downloads, "Downloads", "arrow.down.to.line")
                        PlaylistsHeading(newPlaylist: newPlaylist)
                        if account.playlists.isEmpty && account.isLoadingLibrary { PlaylistRowsLoading() }
                        ForEach(account.playlists, id: \.browseID) { playlist in
                            if renaming == playlist.browseID {
                                PlaylistRenameField(playlist: playlist) { renaming = nil }
                            } else {
                                row(.collection(playlist.browseID), Text(verbatim: playlist.title), "music.note.list",
                                    takesSongs: dropTarget == playlist.browseID)
                                    .contextMenu { playlistMenu(playlist) }
                                    .onDrop(of: [SongDrag.type, .url],
                                            delegate: PlaylistSongDrop(playlist: playlist, target: $dropTarget) {
                                                save($0, to: playlist)
                                            } link: { save($0, to: playlist) })
                            }
                        }
                    } else {
                        signInOffer.padding(.top, 14)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .scrollTargetBehavior(.viewAligned)
            if style == .sidebar { SidebarPlayerCard(cover: cover, showsUpNext: $showsUpNext) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(PlayerSurface(cornerRadius: 22))
        .confirmsDeletion(of: doomed, isPresented: $confirmingDelete) { gone in
            if selection == .collection(gone.browseID) { selection = .home }
        }
        .sheet(isPresented: $signingIn) {
            SignInView { cookies in Task { await account.signIn(cookies: cookies) } }
        }
    }

    /// A soft capsule with the search field; ⌘F, or a click anywhere on it, puts the cursor in it.
    /// While it has the cursor, suggestions hang under it (`SearchField`).
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            SearchField(text: $query, focusRequest: searchFocusRequest, clearRequest: searchClearRequest,
                        search: search, open: open,
                        link: { target, action in target.perform(action, on: player) { selection = $0 } },
                        recent: account.searches)
            if query.isEmpty {
                Text("⌘F").font(.system(size: 11)).foregroundStyle(.secondary).accessibilityHidden(true)
            } else {   // as in any macOS search field
                Button("Clear Search", systemImage: "xmark.circle.fill", action: clearSearch)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(.fill.tertiary, in: .capsule)
    }

    private func clearSearch() { searchClearRequest += 1 }

    private func newPlaylist() { newPlaylistSheet?.wrappedValue = NewPlaylistRequest() }

    /// A top hit from the search suggestions: a song plays, an artist or album opens.
    private func open(_ hit: ShelfItem) {
        if let track = hit.track {
            TrackActions.play([track], from: track, on: player)
        } else if let page = hit.page {
            selection = page
        }
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(EdgeInsets(top: 14, leading: 10, bottom: 4, trailing: 10))
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ item: SidebarItem, _ title: LocalizedStringKey, _ icon: String) -> some View {
        row(item, Text(title), icon)
    }

    /// A page's row; a playlist's, whose name isn't ours to localise, comes as `Text(verbatim:)`.
    /// `takesSongs`: songs are being dragged over it, as Finder's sidebar shows a folder about to take files.
    private func row(_ item: SidebarItem, _ title: Text, _ icon: String, takesSongs: Bool = false) -> some View {
        let selected = selection == item
        return Button { selection = item } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(takesSongs ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                    .frame(width: 18)
                    .accessibilityHidden(true)
                title.fontWeight(selected || takesSongs ? .semibold : .regular).lineLimit(1)
            }
            .foregroundStyle(takesSongs ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(.tint.opacity(takesSongs ? 1 : 0), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle(isSelected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Songs let go on a playlist's row.
    private func save(_ songs: [Track], to playlist: PlaylistCard) {
        let saver = account.saver
        Task { await saver.add(songs.map(QueueItem.init), to: playlist) }
    }

    /// A link let go on a playlist: its song goes in, or an album's or playlist's songs. One that won't play, or
    /// isn't YouTube, opens the Open Link sheet, which says why.
    private func save(_ url: URL, to playlist: PlaylistCard) {
        let text = url.absoluteString
        Task {
            do {
                guard let link = YouTubeLink(text) else { throw URLError(.unsupportedURL) }
                save(try await ytm.open(link).songs(), to: playlist)
            } catch {
                openLink?.wrappedValue = OpenLinkRequest(text: text)
            }
        }
    }

    /// A playlist row's right-click menu: Rename for the account's own, then its link.
    @ViewBuilder private func playlistMenu(_ playlist: PlaylistCard) -> some View {
        if playlist.isEditable {
            Button("Rename", systemImage: "pencil") { renaming = playlist.browseID }
            Divider()
        }
        if let link = playlist.link { PlaylistLinkItems(link: link) }
        if playlist.isEditable {
            Divider()
            Button("Delete Playlist…", systemImage: "trash", role: .destructive) {
                doomed = playlist
                confirmingDelete = true
            }
        }
    }

    private var signInOffer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your library").fontWeight(.semibold)
            Text("Sign in to see your playlists, likes and history.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Sign In…") { signingIn = true }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 14))
        .padding(.horizontal, 4)
    }
}

enum WindowChrome {
    static let toolbarHeight: CGFloat = 44
    /// The bar's centre is the window's close, minimise and zoom buttons' (y 19–33), as macOS 26 draws a toolbar.
    static let topInset: CGFloat = 26 - toolbarHeight / 2
    static let panelGap: CGFloat = 10
    static let sideInset: CGFloat = 16
    static let panelWidth: CGFloat = 304
    static let panelCornerRadius: CGFloat = 24
}

/// The bar across the top of the content: Back and Forward, the player's groups in the middle,
/// Settings and the account at the end. Its empty parts act as a title bar: drag, double-click to zoom.
struct TopBar: View {
    /// Available bar width below which Shuffle, Repeat, Lyrics and Mini Player fold into More so the
    /// song display keeps enough room without clipping the window.
    static let compactThreshold: CGFloat = 790
    /// Room for the traffic lights, the 36 pt sidebar button, and its 10 pt trailing gap. In full screen too:
    /// the traffic lights come down with the menu bar, onto the bar.
    static let hiddenSidebarLeadingInset: CGFloat = 134

    let canGoBack: Bool
    let canGoForward: Bool
    let goBack: () -> Void
    let goForward: () -> Void
    let showsSidebar: Bool
    let showSidebar: () -> Void
    @Binding var showsUpNext: Bool
    /// Where the cover flies between the bar and Now Playing.
    let cover: Namespace.ID
    @AppStorage("playerStyle") private var style = PlayerStyle.toolbar
    @Environment(\.showsNowPlaying) private var showsNowPlaying

    var body: some View {
        HStack(spacing: 0) {
            if !showsSidebar {
                let inset = Self.hiddenSidebarLeadingInset
                if showsNowPlaying?.wrappedValue == true {
                    Color.clear.frame(width: inset)
                } else {
                    SidebarToggle(showsSidebar: false, action: showSidebar)
                        .padding(.leading, inset - SidebarToggle.size - 10)
                        .padding(.trailing, 10)
                        .layoutPriority(1)
                }
            }
            controls
        }
        .labelStyle(.iconOnly)
        .frame(height: WindowChrome.toolbarHeight)
    }

    private var controls: some View {
        GeometryReader { geo in
            let compact = geo.size.width < Self.compactThreshold
            HStack(spacing: 0) {
                GlassGroup {
                    Button("Back", systemImage: "chevron.left", action: goBack)
                        .disabled(!canGoBack)
                        .keyboardShortcut("[")
                    Button("Forward", systemImage: "chevron.right", action: goForward)
                        .disabled(!canGoForward)
                        .keyboardShortcut("]")
                }
                Spacer(minLength: 10)
                    .frame(maxHeight: .infinity)
                    .overlay { Color.clear.titleBarArea() }
                // The sidebar style's player card hides with the sidebar: the bar has the player meanwhile.
                if style == .toolbar || (style == .sidebar && !showsSidebar) {
                    HStack(spacing: 10) {
                        GlassGroup { TransportButtons(compact: compact) }
                        NowPlayingLCD(cover: cover)
                            .layoutPriority(1)
                        GlassGroup { PlayerExtras(showsUpNext: $showsUpNext, compact: compact) }
                    }
                    .layoutPriority(1)   // full song display before the spacers either side
                    Spacer(minLength: 10)
                        .frame(maxHeight: .infinity)
                        .overlay { Color.clear.titleBarArea() }
                }
                HStack(spacing: 10) {
                    SettingsLink { Label("Settings", systemImage: "gearshape") }
                        .buttonStyle(GlyphButtonStyle(size: 36, onGlass: true))
                    AccountButton()
                        .buttonStyle(GlyphButtonStyle(size: 36, onGlass: true))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// The same control sits on the sidebar when open and in its own toolbar slot when closed.
struct SidebarToggle: View {
    static let size: CGFloat = 36

    let showsSidebar: Bool
    let action: () -> Void

    var body: some View {
        Button(showsSidebar ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.left", action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(GlyphButtonStyle(size: Self.size, onGlass: !showsSidebar))
            .foregroundStyle(.primary)
            .help(showsSidebar ? "Hide Sidebar (⌃⌘S)" : "Show Sidebar (⌃⌘S)")   // View › Hide Sidebar's
    }
}

/// Buttons sharing one glass capsule, as in the toolbar.
struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .buttonStyle(GlyphButtonStyle())
            .toggleStyle(GlyphToggleStyle())
            .labelStyle(.iconOnly)
            .padding(4)
            .modifier(PlayerSurface(cornerRadius: 20))
    }
}

/// A round icon button: a soft circle under the pointer, a little smaller while pressed; on a
/// glass circle of its own when it stands alone (Settings, Sign In).
struct GlyphButtonStyle: ButtonStyle {
    var size: CGFloat = 32
    var onGlass = false

    func makeBody(configuration: Configuration) -> some View {
        Glyph(configuration: configuration, size: size, onGlass: onGlass)
    }

    private struct Glyph: View {
        let configuration: Configuration
        let size: CGFloat
        let onGlass: Bool
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .frame(minWidth: size, minHeight: size)
                .background(hovering && isEnabled ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear),
                            in: .capsule)
                .background {
                    if onGlass { Color.clear.modifier(PlayerSurface(cornerRadius: size / 2)) }
                }
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.92 : 1)
                .animation(.spring(duration: 0.3, bounce: 0.5), value: configuration.isPressed)
                .contentShape(.capsule)
                .onHover { hovering = $0 }
        }
    }
}

/// An on/off icon button (Shuffle, Repeat, Up Next): the accent colour while on.
struct GlyphToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .foregroundStyle(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        }
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// A row button (sidebar, menus): a soft fill when chosen, a lighter one under the pointer.
struct RowButtonStyle: ButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(RowHighlight(isCurrent: isSelected, cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
