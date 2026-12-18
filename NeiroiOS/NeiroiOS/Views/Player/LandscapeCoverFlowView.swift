import SwiftUI
import UIKit
import YTMKit

/// Classic iPod / Apple Music-inspired 3D Cover Flow browsing experience automatically shown when
/// an iPhone is rotated to landscape (`verticalSizeClass == .compact`), featuring perspective-tilted
/// covers, mirrored glossy floor reflections, haptic snap physics, and a floating bottom dock.
struct LandscapeCoverFlowView: View {
    enum DeckKind: String, CaseIterable, Identifiable {
        case home
        case explore
        case library
        case liked
        case history
        case queue

        var id: String { rawValue }

        var title: String {
            switch self {
            case .home: String(localized: "Home")
            case .explore: String(localized: "Explore")
            case .library: String(localized: "Library")
            case .liked: String(localized: "Liked Songs")
            case .history: String(localized: "History")
            case .queue: String(localized: "Up Next")
            }
        }
    }

    struct Entry: Identifiable, Hashable {
        enum Payload: Hashable {
            case track(Track)
            case collection(browseID: String, isAlbum: Bool)
            case artist(browseID: String)
            case queueIndex(Int)
        }

        let id: String
        let title: String
        let subtitle: String
        let artworkURL: URL?
        let badgeIcon: String
        let payload: Payload
    }

    let ytm: YTMClient

    @Environment(AccountStore.self) private var account
    @Environment(PlayerEngine.self) private var player
    @Environment(DownloadStore.self) private var downloads
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(ThemeStore.self) private var theme
    @Environment(\.colorScheme) private var colorScheme

    private enum DragAxisLock {
        case horizontal
        case vertical
    }

    @State private var activeDeck: DeckKind = .home
    @State private var deckCache: [DeckKind: [Entry]] = [:]
    @State private var deckErrors: [DeckKind: String] = [:]
    @State private var loadedSessionVersion: Int = -1
    @State private var reloadTick = 0
    @State private var isLoading = false
    @State private var selectedIndex: Int = 0
    @State private var dragProgress: Double = 0
    @State private var dragAxisLock: DragAxisLock?
    @State private var lastHapticIndex: Int = 0
    @State private var resolvingPlayID: String?
    @State private var flippedEntryID: String?
    @State private var flippedTracksCache: [String: [Track]] = [:]
    @State private var loadingFlipID: String?
    @State private var presentedRoute: NavigationRoute?
    @State private var sheetPath: [NavigationRoute] = []

    private var entries: [Entry] {
        if activeDeck == .queue {
            return player.queue.enumerated().map { idx, item in
                Entry(
                    id: "q_\(item.id)",
                    title: item.title,
                    subtitle: item.artist,
                    artworkURL: item.artworkURL,
                    badgeIcon: "music.note",
                    payload: .queueIndex(idx)
                )
            }
        }
        return deckCache[activeDeck] ?? []
    }

    private var currentPosition: Double {
        let count = entries.count
        guard count > 0 else { return 0 }
        let raw = Double(selectedIndex) + dragProgress
        // Subtle rubber-banding past first/last card.
        if raw < 0 { return raw * 0.28 }
        let maxPos = Double(count - 1)
        if raw > maxPos { return maxPos + (raw - maxPos) * 0.28 }
        return raw
    }

    private var focusedIndex: Int {
        guard !entries.isEmpty else { return 0 }
        return min(max(Int(currentPosition.rounded()), 0), entries.count - 1)
    }

    private var stageBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.04, green: 0.04, blue: 0.06)
            : Color(uiColor: .systemBackground)
    }

    var body: some View {
        GeometryReader { geo in
            let height = max(geo.size.height, 320)
            let cardSize = min(max(height * 0.50, 142), 206)
            let reflectionHeight = cardSize * 0.42

            ZStack {
                stageBackground
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Centered top section header
                    Text(activeDeck.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    // 3D Cover Flow Stage (bleeds edge-to-edge behind Dynamic Island like classic Cover Flow)
                    ZStack {
                        if entries.isEmpty {
                            emptyOrLoadingStage
                        } else {
                            coverFlowCarousel(
                                stageWidth: geo.size.width,
                                cardSize: cardSize,
                                reflectionHeight: reflectionHeight
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(edges: .horizontal)

                    // Floating Bottom Capsule Dock (Home / Explore / Library + Mini-Player + Quick Filters)
                    bottomFloatingDock
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                }
            }
        }
        .onAppear {
            syncInitialDeck()
            if activeDeck == .queue, let currentIdx = player.currentIndex {
                selectedIndex = currentIdx
            }
        }
        .onChange(of: account.sessionVersion) { _, newVersion in
            loadedSessionVersion = newVersion
            deckCache = [:]
            deckErrors = [:]
            flippedTracksCache = [:]
            flippedEntryID = nil
        }
        .onChange(of: coordinator.pendingRoute, initial: true) { _, nextRoute in
            guard let nextRoute else { return }
            coordinator.pendingRoute = nil
            if presentedRoute == nil {
                sheetPath = []
                presentedRoute = nextRoute
            } else if sheetPath.last != nextRoute {
                sheetPath.append(nextRoute)
            }
        }
        .task(id: "\(activeDeck.rawValue)|\(account.sessionVersion)|\(reloadTick)") {
            await loadDeck(activeDeck)
        }
        .sheet(item: $presentedRoute, onDismiss: {
            sheetPath = []
        }) { route in
            NavigationStack(path: $sheetPath) {
                routeDestination(route)
                    .navigationDestination(for: NavigationRoute.self) { nested in
                        routeDestination(nested)
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { presentedRoute = nil }
                        }
                    }
            }
            .environment(account)
            .environment(player)
            .environment(downloads)
            .environment(coordinator)
            .environment(theme)
            .tint(theme.accent)
            .onAppear { coordinator.isPresentingModalDetail = true }
            .onDisappear { coordinator.isPresentingModalDetail = false }
            .sheet(item: Binding(
                get: { coordinator.playlistPickerTrack },
                set: { coordinator.playlistPickerTrack = $0 }
            )) { track in
                AddToPlaylistSheet(track: track, ytm: ytm)
                    .environment(account)
                    .environment(theme)
                    .tint(theme.accent)
            }
        }
    }

    // MARK: - 3D Cover Flow Carousel

    private func coverFlowCarousel(
        stageWidth: CGFloat,
        cardSize: CGFloat,
        reflectionHeight: CGFloat
    ) -> some View {
        let position = currentPosition
        let activeEntry = entries.indices.contains(focusedIndex) ? entries[focusedIndex] : nil
        let centerSpacing = cardSize * 0.80
        let fanSpacing = cardSize * 0.25

        return ZStack {
            // Glossy subtle horizon floor gradient
            VStack(spacing: 0) {
                Color.clear
                LinearGradient(
                    colors: [
                        colorScheme == .dark ? Color.white.opacity(0.04) : Color.black.opacity(0.035),
                        Color.clear,
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: reflectionHeight + 18)
            }
            .allowsHitTesting(false)

            // Visible window of perspective-fanned cards (up to 6 on each side for crisp 120Hz performance)
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                let d = Double(index) - position
                if abs(d) <= 6.5 {
                    let absD = abs(d)
                    let sign = d >= 0 ? 1.0 : -1.0
                    let clampedD = max(-1.0, min(1.0, d))
                    // Left cards (d < 0) rotate +58° facing inward right; right cards (d > 0) rotate -58° facing inward left.
                    let angle = -clampedD * 58.0
                    let xOffset: CGFloat = absD <= 1.0
                        ? CGFloat(d) * centerSpacing
                        : CGFloat(sign) * (centerSpacing + CGFloat(absD - 1.0) * fanSpacing)
                    let scale = 1.0 - min(absD, 1.0) * 0.13
                    let opacity = absD > 5.2 ? max(0, 1 - (absD - 5.2) / 1.3) : 1.0
                    let isCenter = absD < 0.35

                    let isFlipped = isCenter && flippedEntryID == entry.id

                    CoverFlowCardSurface(
                        entry: entry,
                        cardSize: cardSize,
                        reflectionHeight: reflectionHeight,
                        isCenter: isCenter,
                        isFlipped: isFlipped,
                        flippedTracks: flippedTracksCache[entry.id] ?? [],
                        isLoadingFlipTracks: loadingFlipID == entry.id,
                        playingVideoID: player.current?.videoID,
                        accentColor: theme.accent,
                        showShadow: absD < 1.5,
                        isResolvingPlay: resolvingPlayID == entry.id,
                        colorScheme: colorScheme,
                        onTapCard: {
                            if isCenter {
                                openOrFlipEntry(entry, at: index)
                            } else {
                                UISelectionFeedbackGenerator().selectionChanged()
                                withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) {
                                    flippedEntryID = nil
                                    selectedIndex = index
                                    dragProgress = 0
                                }
                                lastHapticIndex = index
                            }
                        },
                        onTapPlay: {
                            playEntry(entry, at: index)
                        },
                        onCloseFlip: {
                            withAnimation(.spring(response: 0.44, dampingFraction: 0.82)) {
                                flippedEntryID = nil
                            }
                        },
                        onSelectFlippedTrack: { tracks, trackIdx in
                            player.play(tracks, startingAt: trackIdx)
                        }
                    )
                    .rotation3DEffect(
                        .degrees(angle),
                        axis: (x: 0, y: 1, z: 0),
                        anchor: .center,
                        perspective: 0.48
                    )
                    .scaleEffect(scale)
                    .offset(x: xOffset, y: -(reflectionHeight * 0.22))
                    .opacity(opacity)
                    .zIndex(isFlipped ? 250.0 : (100.0 - absD))
                }
            }

            // Focused item Title + Subtitle resting over the soft lower reflection
            if let activeEntry, flippedEntryID != activeEntry.id {
                VStack(spacing: 2) {
                    Text(activeEntry.title)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !activeEntry.subtitle.isEmpty {
                        Text(activeEntry.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(stageBackground.opacity(0.84))
                )
                .frame(maxWidth: min(stageWidth * 0.48, 340))
                .offset(y: cardSize * 0.50 + 18)
                .zIndex(200)
                .allowsHitTesting(false)
                .animation(.easeOut(duration: 0.16), value: activeEntry.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 10)
                .onChanged { value in
                    let tx = value.translation.width
                    let ty = value.translation.height
                    if dragAxisLock == nil {
                        guard hypot(tx, ty) >= 10 else { return }
                        if abs(tx) > abs(ty) * 1.15 {
                            dragAxisLock = .horizontal
                        } else {
                            dragAxisLock = .vertical
                        }
                    }
                    guard dragAxisLock == .horizontal else { return }
                    if flippedEntryID != nil {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            flippedEntryID = nil
                        }
                    }
                    let step = max(cardSize * 0.54, 96)
                    dragProgress = -Double(tx / step)
                    let nearest = focusedIndex
                    if nearest != lastHapticIndex {
                        lastHapticIndex = nearest
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                }
                .onEnded { value in
                    let lock = dragAxisLock
                    dragAxisLock = nil
                    guard lock == .horizontal else { return }
                    let step = max(cardSize * 0.54, 96)
                    let predicted = -Double(value.predictedEndTranslation.width / step)
                    // Cap single-fling jump to ±4 cards so fast swipes feel controlled and tactile.
                    let clampedDelta = max(-4.0, min(4.0, predicted))
                    let target = min(max(Int((Double(selectedIndex) + clampedDelta).rounded()), 0), max(entries.count - 1, 0))
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) {
                        selectedIndex = target
                        dragProgress = 0
                    }
                    lastHapticIndex = target
                }
        )
    }

    @ViewBuilder
    private var emptyOrLoadingStage: some View {
        if isLoading {
            ProgressView()
                .controlSize(.large)
        } else if !account.isSignedIn && (activeDeck == .library || activeDeck == .liked || activeDeck == .history) {
            VStack(spacing: 10) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Sign in to browse \(activeDeck.title)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Sign In") {
                    coordinator.showSignIn = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else if let error = deckErrors[activeDeck] {
            ContentUnavailableView {
                Label("Couldn't Load", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button("Retry") {
                    deckErrors[activeDeck] = nil
                    deckCache[activeDeck] = nil
                    reloadTick += 1
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView(
                activeDeck == .queue ? "Queue is empty" : "Nothing Here Yet",
                systemImage: "music.note.list"
            )
        }
    }

    // MARK: - Bottom Floating Capsule Dock

    private var bottomFloatingDock: some View {
        HStack(spacing: 10) {
            // Left navigation pills (Home / Explore / Library)
            dockIconButton(icon: activeDeck == .home ? "house.fill" : "house", active: activeDeck == .home, label: "Home") {
                switchDeck(.home)
                coordinator.selectedTab = .home
            }
            dockIconButton(icon: activeDeck == .explore ? "safari.fill" : "safari", active: activeDeck == .explore, label: "Explore") {
                switchDeck(.explore)
                coordinator.selectedTab = .explore
            }
            dockIconButton(icon: "music.note.list", active: activeDeck == .library, label: "Library") {
                switchDeck(.library)
                coordinator.selectedTab = .library
            }

            // Center Floating Mini-Player Pill
            centerMiniPlayerPill

            // Right quick-filter & settings pills (Liked / History / Queue / Settings)
            dockIconButton(icon: activeDeck == .liked ? "heart.fill" : "heart", active: activeDeck == .liked, label: "Liked Songs") {
                switchDeck(.liked)
            }
            dockIconButton(icon: activeDeck == .history ? "clock.fill" : "clock", active: activeDeck == .history, label: "History") {
                switchDeck(.history)
            }
            dockIconButton(icon: "list.bullet", active: activeDeck == .queue, label: "Up Next") {
                switchDeck(.queue)
            }
            dockIconButton(icon: "gearshape", active: false, label: "Settings") {
                coordinator.showSettings = true
            }
        }
    }

    private var centerMiniPlayerPill: some View {
        HStack(spacing: 10) {
            Button {
                if player.current != nil {
                    coordinator.showNowPlaying = true
                }
            } label: {
                HStack(spacing: 10) {
                    ArtworkView(url: player.current?.smallArtworkURL ?? player.current?.artworkURL, cornerRadius: 8, pixelSize: 180)
                        .frame(width: 34, height: 34)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(player.current?.title ?? String(localized: "Nothing Playing"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(player.current?.artist ?? "Neiro")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 14) {
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .disabled(player.current == nil)

                Button { player.togglePlayPause() } label: {
                    if player.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 24, height: 24)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3.weight(.bold))
                            .frame(width: 24, height: 24)
                    }
                }
                .buttonStyle(.plain)
                .disabled(player.current == nil)

                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .disabled(player.current == nil)
            }
            .foregroundStyle(.primary)
            .padding(.trailing, 4)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: 380)
        .frame(height: 46)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.06),
                    lineWidth: 0.75
                )
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.42 : 0.10), radius: 12, y: 4)
    }

    private func dockIconButton(
        icon: String,
        active: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(active ? theme.accent : .primary)
                .frame(width: 42, height: 42)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(
                            active
                                ? theme.accent.opacity(0.45)
                                : (colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.06)),
                            lineWidth: active ? 1.2 : 0.75
                        )
                )
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.36 : 0.08), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(LocalizedStringKey(label))
    }

    // MARK: - Actions & Deck Loading

    private func syncInitialDeck() {
        switch coordinator.selectedTab {
        case .home: activeDeck = .home
        case .explore: activeDeck = .explore
        case .library: activeDeck = account.isSignedIn ? .library : .home
        case .search: activeDeck = player.queue.isEmpty ? .home : .queue
        }
    }

    private func switchDeck(_ next: DeckKind) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        flippedEntryID = nil
        activeDeck = next
        dragProgress = 0
        if next == .queue {
            let idx = player.currentIndex ?? 0
            selectedIndex = min(max(idx, 0), max(player.queue.count - 1, 0))
        } else {
            let count = deckCache[next]?.count ?? 0
            selectedIndex = count > 2 ? min(2, count - 1) : 0
        }
        lastHapticIndex = selectedIndex
    }

    /// Classic iPod Cover Flow touch: tracks play immediately, albums/playlists flip 180° in 3D
    /// to reveal their interactive tracklist right on the back of the cover!
    private func openOrFlipEntry(_ entry: Entry, at index: Int) {
        switch entry.payload {
        case .track, .queueIndex:
            playEntry(entry, at: index)
        case .collection(let browseID, _):
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.46, dampingFraction: 0.80)) {
                flippedEntryID = flippedEntryID == entry.id ? nil : entry.id
            }
            if flippedTracksCache[entry.id] == nil {
                loadingFlipID = entry.id
                Task {
                    defer { if loadingFlipID == entry.id { loadingFlipID = nil } }
                    if let page = try? await ytm.collection(browseID) {
                        flippedTracksCache[entry.id] = page.tracks
                    }
                }
            }
        case .artist(let browseID):
            presentedRoute = .artist(browseID: browseID, name: entry.title)
        }
    }

    private func playEntry(_ entry: Entry, at index: Int) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        switch entry.payload {
        case .queueIndex(let qIdx):
            player.jump(to: qIdx)
        case .track(let track):
            let deckTracks = entries.compactMap { item -> Track? in
                if case .track(let t) = item.payload { return t }
                return nil
            }
            if let pos = deckTracks.firstIndex(of: track) {
                player.play(deckTracks, startingAt: pos)
            } else {
                player.play(track)
            }
        case .collection(let browseID, _):
            resolvingPlayID = entry.id
            Task {
                defer { if resolvingPlayID == entry.id { resolvingPlayID = nil } }
                if let page = try? await ytm.collection(browseID), !page.tracks.isEmpty {
                    player.play(page.tracks, startingAt: 0)
                }
            }
        case .artist(let browseID):
            resolvingPlayID = entry.id
            Task {
                defer { if resolvingPlayID == entry.id { resolvingPlayID = nil } }
                if let artist = try? await ytm.artist(browseID),
                   let radioID = artist.radio,
                   let radioTracks = try? await ytm.radio(playlistID: radioID),
                   !radioTracks.isEmpty {
                    player.play(radioTracks, startingAt: 0)
                } else {
                    presentedRoute = .artist(browseID: browseID, name: entry.title)
                }
            }
        }
    }

    @ViewBuilder
    private func routeDestination(_ route: NavigationRoute) -> some View {
        switch route {
        case .collection(let browseID, let title):
            CollectionDetailView(ytm: ytm, browseID: browseID, initialTitle: title) { next in
                sheetPath.append(next)
            }
        case .artist(let browseID, let name):
            ArtistDetailView(ytm: ytm, browseID: browseID, initialName: name) { next in
                sheetPath.append(next)
            }
        case .browse(let browseID, let params, let title):
            BrowseDetailView(ytm: ytm, browseID: browseID, params: params, initialTitle: title) { next in
                sheetPath.append(next)
            }
        case .likedSongs:
            LikedSongsView(ytm: ytm) { sheetPath.append($0) }
        case .history:
            HistoryView(ytm: ytm) { sheetPath.append($0) }
        case .downloads:
            DownloadsView()
        case .librarySection(let section, let title):
            LibrarySectionView(ytm: ytm, section: section, title: title) { sheetPath.append($0) }
        }
    }

    private func loadDeck(_ deck: DeckKind) async {
        if loadedSessionVersion != account.sessionVersion {
            loadedSessionVersion = account.sessionVersion
            deckCache = [:]
            deckErrors = [:]
            flippedTracksCache = [:]
            flippedEntryID = nil
        }
        guard deck != .queue else { return }
        if let existing = deckCache[deck], !existing.isEmpty {
            if selectedIndex >= existing.count { selectedIndex = 0 }
            return
        }
        if !account.isSignedIn && (deck == .library || deck == .liked || deck == .history) {
            return
        }

        isLoading = true
        deckErrors[deck] = nil
        defer { isLoading = false }

        var built: [Entry] = []
        var seen = Set<String>()

        func appendUnique(_ entry: Entry) {
            if seen.insert(entry.id).inserted {
                built.append(entry)
            }
        }

        do {
            switch deck {
            case .home:
                let page = try await ytm.home(chip: nil)
                for shelf in page.shelves {
                    for item in shelf.items {
                        if let entry = Self.entry(from: item) {
                            appendUnique(entry)
                        }
                    }
                }
            case .explore:
                let page = try await ytm.browse("FEmusic_explore")
                for shelf in page.shelves {
                    for item in shelf.items {
                        if let entry = Self.entry(from: item) {
                            appendUnique(entry)
                        }
                    }
                }
            case .library:
                var firstError: Error?
                do {
                    let playlists = try await ytm.playlists()
                    for playlist in playlists {
                        appendUnique(Entry(
                            id: "pl_\(playlist.browseID)",
                            title: playlist.title,
                            subtitle: playlist.subtitle,
                            artworkURL: playlist.thumbnails.last?.url ?? playlist.thumbnails.first?.url,
                            badgeIcon: playlist.browseID == "VLLM" ? "heart.fill" : "music.note.list",
                            payload: .collection(browseID: playlist.browseID, isAlbum: false)
                        ))
                    }
                } catch {
                    firstError = error
                }
                do {
                    let albumsPage = try await ytm.library(.albums, sort: nil)
                    for item in albumsPage.items {
                        if let entry = Self.entry(from: item) {
                            appendUnique(entry)
                        }
                    }
                } catch {
                    if firstError == nil { firstError = error }
                }
                if built.isEmpty, let firstError {
                    throw firstError
                }
            case .liked:
                let tracks = try await ytm.likedSongs()
                for track in tracks.prefix(60) {
                    appendUnique(Entry(
                        id: "tr_\(track.videoID)",
                        title: track.title,
                        subtitle: track.artists.map(\.name).joined(separator: ", "),
                        artworkURL: track.thumbnails.last?.url ?? track.thumbnails.first?.url,
                        badgeIcon: "heart.fill",
                        payload: .track(track)
                    ))
                }
            case .history:
                let sections = try await ytm.history()
                for section in sections {
                    for item in section.items {
                        let track = item.track
                        appendUnique(Entry(
                            id: "tr_\(track.videoID)",
                            title: track.title,
                            subtitle: track.artists.map(\.name).joined(separator: ", "),
                            artworkURL: track.thumbnails.last?.url ?? track.thumbnails.first?.url,
                            badgeIcon: "clock.fill",
                            payload: .track(track)
                        ))
                        if built.count >= 60 { break }
                    }
                    if built.count >= 60 { break }
                }
            case .queue:
                break
            }

            guard !Task.isCancelled else { return }
            deckCache[deck] = built
            deckErrors[deck] = nil
            if activeDeck == deck {
                selectedIndex = built.count > 2 ? min(2, built.count - 1) : 0
                lastHapticIndex = selectedIndex
            }
        } catch {
            guard !Task.isCancelled else { return }
            deckErrors[deck] = error.localizedDescription
        }
    }

    private static func entry(from item: ShelfItem) -> Entry? {
        switch item {
        case .album(let album):
            Entry(
                id: "al_\(album.browseID)",
                title: album.title,
                subtitle: album.subtitle,
                artworkURL: album.thumbnails.last?.url ?? album.thumbnails.first?.url,
                badgeIcon: "square.stack.fill",
                payload: .collection(browseID: album.browseID, isAlbum: true)
            )
        case .playlist(let playlist):
            Entry(
                id: "pl_\(playlist.browseID)",
                title: playlist.title,
                subtitle: playlist.subtitle,
                artworkURL: playlist.thumbnails.last?.url ?? playlist.thumbnails.first?.url,
                badgeIcon: "music.note.list",
                payload: .collection(browseID: playlist.browseID, isAlbum: false)
            )
        case .track(let track):
            Entry(
                id: "tr_\(track.videoID)",
                title: track.title,
                subtitle: track.artists.map(\.name).joined(separator: ", "),
                artworkURL: track.thumbnails.last?.url ?? track.thumbnails.first?.url,
                badgeIcon: "music.note",
                payload: .track(track)
            )
        case .artist(let artist):
            Entry(
                id: "ar_\(artist.browseID)",
                title: artist.name,
                subtitle: artist.subtitle,
                artworkURL: artist.thumbnails.last?.url ?? artist.thumbnails.first?.url,
                badgeIcon: "person.fill",
                payload: .artist(browseID: artist.browseID)
            )
        case .button:
            nil
        }
    }
}

/// Hardware-composited 3D Cover Flow card + mirrored reflection backed by a single cached `UIImage`
/// lookup per card, supporting classic 180° 3D flip-back tracklist inspection on albums & playlists.
private struct CoverFlowCardSurface: View {
    let entry: LandscapeCoverFlowView.Entry
    let cardSize: CGFloat
    let reflectionHeight: CGFloat
    let isCenter: Bool
    let isFlipped: Bool
    let flippedTracks: [Track]
    let isLoadingFlipTracks: Bool
    let playingVideoID: String?
    let accentColor: Color
    let showShadow: Bool
    let isResolvingPlay: Bool
    let colorScheme: ColorScheme
    let onTapCard: () -> Void
    let onTapPlay: () -> Void
    let onCloseFlip: () -> Void
    let onSelectFlippedTrack: ([Track], Int) -> Void

    @State private var loadedImage: UIImage?
    @State private var loadedKey: URL?

    var body: some View {
        let upgraded = entry.artworkURL?.upgradedArtworkURL(pixels: 544)
        let displayed = (loadedKey == upgraded ? loadedImage : nil) ?? upgraded.flatMap(ArtworkImageCache.cachedImage)
        let flipWidth = max(cardSize * 1.48, 286)
        let flipHeight = max(cardSize * 1.16, 218)

        ZStack(alignment: .top) {
            if isFlipped {
                // Back face: interactive tracklist panel (counter-rotated 180° so text reads naturally)
                flippedBackFace(width: flipWidth, height: flipHeight)
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
            } else {
                // Front face: pure SwiftUI cover + mirrored reflection flattened to a single Metal quad
                ZStack(alignment: .top) {
                    VStack(spacing: 1) {
                        coverArtwork(displayed)
                            .frame(width: cardSize, height: cardSize)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(
                                        colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                                        lineWidth: 0.6
                                    )
                            )

                        coverArtwork(displayed)
                            .frame(width: cardSize, height: cardSize)
                            .scaleEffect(y: -1)
                            .frame(width: cardSize, height: reflectionHeight, alignment: .top)
                            .clipped()
                            .opacity(colorScheme == .dark ? 0.34 : 0.42)
                            .mask(
                                LinearGradient(
                                    colors: [.black.opacity(0.9), .black.opacity(0.32), .clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .allowsHitTesting(false)
                    }
                    .drawingGroup(opaque: false)
                    .shadow(
                        color: showShadow ? .black.opacity(isCenter ? (colorScheme == .dark ? 0.55 : 0.24) : 0.14) : .clear,
                        radius: isCenter ? 14 : 5,
                        y: isCenter ? 7 : 2
                    )

                    // Interactive top tap target & badges kept outside drawingGroup so UIKit ProgressView renders cleanly.
                    VStack {
                        HStack {
                            Image(systemName: entry.badgeIcon)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(.black.opacity(0.32), in: Circle())

                            Spacer()

                            if isCenter {
                                Button(action: onTapPlay) {
                                    ZStack {
                                        Circle()
                                            .fill(.black.opacity(0.62))
                                            .frame(width: 32, height: 32)
                                            .overlay(
                                                Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.75)
                                            )
                                        if isResolvingPlay {
                                            ProgressView()
                                                .tint(.white)
                                                .scaleEffect(0.7)
                                        } else {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(.white)
                                                .offset(x: 1)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Play")
                            }
                        }
                        .padding(8)
                        Spacer()
                    }
                    .frame(width: cardSize, height: cardSize)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTapCard)
                }
            }
        }
        .rotation3DEffect(
            .degrees(isFlipped ? 180 : 0),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.45
        )
        .task(id: upgraded) {
            guard let raw = entry.artworkURL, let key = upgraded else {
                loadedImage = nil
                loadedKey = nil
                return
            }
            if let hit = ArtworkImageCache.cachedImage(for: key) {
                loadedImage = hit
                loadedKey = key
                return
            }
            let fetched = await ArtworkImageCache.shared.image(for: raw, pixels: 544)
            guard !Task.isCancelled else { return }
            loadedImage = fetched
            loadedKey = key
        }
    }

    private func flippedBackFace(width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.title)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    if !entry.subtitle.isEmpty {
                        Text(entry.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Button(action: onTapPlay) {
                    Image(systemName: "play.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(accentColor, in: Circle())
                }
                .buttonStyle(.plain)

                Button(action: onCloseFlip) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            if isLoadingFlipTracks && flippedTracks.isEmpty {
                Spacer()
                ProgressView()
                Spacer()
            } else if flippedTracks.isEmpty {
                Spacer()
                Text("No Tracks")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(flippedTracks.enumerated()), id: \.offset) { idx, track in
                            let active = track.videoID == playingVideoID
                            Button {
                                onSelectFlippedTrack(flippedTracks, idx)
                            } label: {
                                HStack(spacing: 8) {
                                    Text("\(idx + 1)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(active ? accentColor : .secondary)
                                        .frame(width: 18, alignment: .trailing)
                                    Text(track.title)
                                        .font(.caption.weight(active ? .semibold : .regular))
                                        .foregroundStyle(active ? accentColor : .primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if let dur = track.duration, dur > 0 {
                                        Text(NeiroTheme.formatTime(dur))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx + 1 < flippedTracks.count {
                                Divider().padding(.leading, 36)
                            }
                        }
                    }
                }
            }
        }
        .frame(width: width, height: height)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.08),
                    lineWidth: 0.75
                )
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.55 : 0.22), radius: 18, y: 8)
    }

    @ViewBuilder
    private func coverArtwork(_ image: UIImage?) -> some View {
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: entry.badgeIcon)
                                .font(.title2)
                                .foregroundStyle(.tertiary)
                        }
                }
            }
            .clipped()
    }
}
