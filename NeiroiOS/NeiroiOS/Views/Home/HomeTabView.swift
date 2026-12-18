import SwiftUI
import UIKit
import YTMKit

struct HomeTabView: View {
    let ytm: YTMClient
    let onNavigate: (NavigationRoute) -> Void

    @Environment(AccountStore.self) private var account
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isWide: Bool { horizontalSizeClass == .regular }
    private var horizontalPadding: CGFloat { DuoLayout.horizontalMargin(isWide: isWide) }
    private var bottomScrollPadding: CGFloat {
        if #available(iOS 26.1, *) {
            return 24
        }
        return player.current != nil ? 92 : 24
    }

    private struct CachedFeed {
        var shelves: [Shelf]
        var continuation: String?
        let fetchedAt: Date
    }

    private static let defaultFeedKey = "__default__"
    private static let cacheTTL: TimeInterval = 5 * 60

    @State private var chips: [MoodChip] = []
    @State private var selectedChip: MoodChip?
    @State private var shelves: [Shelf] = []
    @State private var continuation: String?
    @State private var feedCache: [String: CachedFeed] = [:]
    @State private var loadedSessionVersion: Int?
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var isNearBottom = false
    @State private var loadMoreFailed = false
    @State private var errorMessage: String?
    @State private var loadTask: Task<Void, Never>?
    @State private var loadMoreTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !chips.isEmpty {
                    moodChipBar
                }

                if isLoading && shelves.isEmpty {
                    HomeFeedSkeleton()
                } else if let errorMessage, shelves.isEmpty {
                    ContentUnavailableView {
                        Label("Couldn't Load Home", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Retry") { startLoad(chip: selectedChip, forceRefresh: true) }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 48)
                } else {
                    ForEach(shelves) { shelf in
                        ShelfSectionView(shelf: shelf, onNavigate: onNavigate)
                    }

                    if continuation != nil {
                        HStack {
                            Spacer()
                            if loadMoreFailed {
                                Button("Retry") {
                                    loadMoreFailed = false
                                    Task { await loadMore() }
                                }
                                .buttonStyle(.bordered)
                            } else {
                                ProgressView()
                            }
                            Spacer()
                        }
                        .padding(.vertical, 12)
                    }
                }
            }
            .padding(.top, 4)
            .padding(.bottom, bottomScrollPadding)
        }
        .onScrollGeometryChange(for: Bool.self) { geo in
            guard geo.contentSize.height > 0, geo.containerSize.height > 0 else { return false }
            return geo.visibleRect.maxY >= geo.contentSize.height - 320
        } action: { _, nearBottom in
            isNearBottom = nearBottom
            triggerLoadMoreIfNeeded()
        }
        .onChange(of: continuation) {
            triggerLoadMoreIfNeeded()
        }
        .onChange(of: isLoading) {
            if !isLoading {
                triggerLoadMoreIfNeeded()
            }
        }
        .refreshable {
            await performLoad(chip: selectedChip, forceRefresh: true)
        }
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.large)
        .toolbarVisibility(.visible, for: .navigationBar)
        .toolbar {
            if isWide && player.current != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            coordinator.showDuoSidePanel.toggle()
                        }
                    } label: {
                        Image(systemName: "sidebar.right")
                            .foregroundStyle(coordinator.showDuoSidePanel ? theme.accent : .primary)
                    }
                    .accessibilityLabel("Side Lyrics Panel")
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    coordinator.showSettings = true
                } label: {
                    if let photo = account.info?.photo {
                        ArtworkView(url: photo, isCircular: true, pixelSize: 256)
                            .frame(width: 30, height: 30)
                            .clipShape(Circle())
                    } else {
                        Image(systemName: account.isSignedIn ? "person.crop.circle.fill" : "gearshape")
                    }
                }
                .accessibilityLabel("Settings")
            }
        }
        .task(id: account.sessionVersion) {
            if loadedSessionVersion != account.sessionVersion {
                loadedSessionVersion = account.sessionVersion
                feedCache.removeAll()
                selectedChip = nil
                await performLoad(chip: nil, forceRefresh: true)
            } else if shelves.isEmpty {
                await performLoad(chip: selectedChip, forceRefresh: false)
            }
        }
    }

    private var moodChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.params) { chip in
                    let active = selectedChip?.params == chip.params
                    Button {
                        selectChip(active ? nil : chip)
                    } label: {
                        HStack(spacing: 5) {
                            Text(chip.title)
                                .font(.subheadline.weight(.medium))
                            if active {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .opacity(0.85)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            active ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary.opacity(0.14)),
                            in: Capsule()
                        )
                        .foregroundStyle(active ? theme.onAccent : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .duoHorizontalCarouselPadding(base: horizontalPadding)
        }
    }

    private func cacheKey(for chip: MoodChip?) -> String {
        chip?.params ?? Self.defaultFeedKey
    }

    private func selectChip(_ next: MoodChip?) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        loadTask?.cancel()
        loadMoreTask?.cancel()
        isLoadingMore = false
        loadMoreFailed = false
        selectedChip = next
        errorMessage = nil

        let key = cacheKey(for: next)
        if let cached = feedCache[key], Date().timeIntervalSince(cached.fetchedAt) <= Self.cacheTTL {
            // Instant 0ms restore when closing a chip or switching back to a recently visited tab.
            isLoading = false
            shelves = cached.shelves
            continuation = cached.continuation
            return
        }

        shelves = []
        continuation = nil
        isLoading = true
        startLoad(chip: next, forceRefresh: false)
    }

    private func startLoad(chip: MoodChip?, forceRefresh: Bool) {
        loadTask?.cancel()
        loadTask = Task {
            await performLoad(chip: chip, forceRefresh: forceRefresh)
        }
    }

    private func performLoad(chip: MoodChip?, forceRefresh: Bool) async {
        let key = cacheKey(for: chip)
        if !forceRefresh,
           let cached = feedCache[key],
           Date().timeIntervalSince(cached.fetchedAt) <= Self.cacheTTL {
            guard selectedChip?.params == chip?.params else { return }
            shelves = cached.shelves
            continuation = cached.continuation
            isLoading = false
            return
        }

        isLoading = true
        loadMoreFailed = false
        errorMessage = nil
        do {
            let page = try await ytm.home(chip: chip)
            guard !Task.isCancelled else { return }
            if chip == nil || chips.isEmpty, !page.chips.isEmpty {
                chips = page.chips
            }
            feedCache[key] = CachedFeed(shelves: page.shelves, continuation: page.continuation, fetchedAt: .now)
            guard selectedChip?.params == chip?.params else { return }
            shelves = page.shelves
            continuation = page.continuation
        } catch {
            guard !Task.isCancelled, selectedChip?.params == chip?.params else { return }
            errorMessage = error.localizedDescription
        }
        if selectedChip?.params == chip?.params {
            isLoading = false
        }
    }

    private func triggerLoadMoreIfNeeded() {
        guard isNearBottom, !isLoading, !isLoadingMore, !loadMoreFailed,
              continuation != nil, !shelves.isEmpty else { return }
        Task { await loadMore() }
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        let activeChip = selectedChip
        let key = cacheKey(for: activeChip)
        isLoadingMore = true
        let task = Task {
            defer { isLoadingMore = false }
            do {
                let more = try await ytm.home(continuation: token)
                guard !Task.isCancelled,
                      selectedChip?.params == activeChip?.params else { return }
                shelves.append(contentsOf: more.shelves)
                let nextToken = more.continuation == token ? nil : more.continuation
                continuation = (more.shelves.isEmpty && nextToken == nil) ? nil : nextToken
                loadMoreFailed = false
                feedCache[key] = CachedFeed(shelves: shelves, continuation: continuation, fetchedAt: .now)
            } catch {
                guard !Task.isCancelled,
                      selectedChip?.params == activeChip?.params else { return }
                loadMoreFailed = true
            }
        }
        loadMoreTask = task
        await task.value
    }
}

/// Immediate lightweight placeholder skeleton shown below the mood chips while an uncached chip loads.
private struct HomeFeedSkeleton: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var pulse = false

    private var isWide: Bool { horizontalSizeClass == .regular }
    private var horizontalPadding: CGFloat { DuoLayout.horizontalMargin(isWide: isWide) }
    private var cardSize: CGFloat { isWide ? 168 : 148 }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.secondary.opacity(pulse ? 0.22 : 0.12))
                        .frame(width: 140, height: 20)
                        .padding(.horizontal, horizontalPadding)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: isWide ? 16 : 14) {
                            ForEach(0..<(isWide ? 5 : 3), id: \.self) { _ in
                                VStack(alignment: .leading, spacing: 8) {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(.secondary.opacity(pulse ? 0.22 : 0.12))
                                        .frame(width: cardSize, height: cardSize)
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(.secondary.opacity(pulse ? 0.20 : 0.10))
                                        .frame(width: cardSize * 0.8, height: 13)
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(.secondary.opacity(pulse ? 0.15 : 0.08))
                                        .frame(width: cardSize * 0.55, height: 11)
                                }
                            }
                        }
                        .padding(.horizontal, horizontalPadding)
                    }
                    .scrollDisabled(true)
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}
