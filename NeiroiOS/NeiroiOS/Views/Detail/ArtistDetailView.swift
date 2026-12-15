import SwiftUI
import YTMKit

/// Artist detail page with a Telegram-style circular portrait that merges organically into the
/// Dynamic Island on scroll up.
struct ArtistDetailView: View {
    let ytm: YTMClient
    let browseID: String
    let initialName: String?
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(AccountStore.self) private var account
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var page: ArtistPage?
    @State private var isSubscribed = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var scrollOffset: CGFloat = 0
    @State private var navTopInset: CGFloat = 56
    @State private var containerSize: CGSize = CGSize(width: 393, height: 844)

    private var isWide: Bool {
        DuoLayout.isWide(width: containerSize.width, horizontalSizeClass: horizontalSizeClass)
    }

    private var portraitSize: CGFloat {
        DuoLayout.isShortHeight(containerSize.height) ? 144 : 164
    }
    private let portraitTopGap: CGFloat = 6

    private var mergeProgress: CGFloat {
        if isWide { return scrollOffset > 80 ? 1 : 0 }
        let travel = max(navTopInset + portraitTopGap + portraitSize / 2 - 29.5, 80)
        return min(max(scrollOffset / travel, 0), 1)
    }

    var body: some View {
        ZStack(alignment: .top) {
            contentView

            if let page, !isWide {
                DynamicIslandMergeOverlay(
                    artworkURL: page.portrait.last?.url ?? page.banner.last?.url,
                    baseSize: portraitSize,
                    baseCornerRadius: page.isChannel ? 18 : portraitSize / 2,
                    isCircular: !page.isChannel,
                    scrollOffset: scrollOffset,
                    navTopInset: navTopInset,
                    topGap: portraitTopGap
                )
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            if size.width > 0 && size.height > 0 {
                containerSize = size
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .toolbarBackground((isWide || mergeProgress > 0.85) ? .automatic : .hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(page?.name ?? initialName ?? "")
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(isWide ? (scrollOffset > 120 ? 1 : 0) : Double(min(max((mergeProgress - 0.78) / 0.22, 0), 1)))
            }
        }
        .task {
            await load()
        }
    }

    @ViewBuilder
    private var contentView: some View {
        if isLoading && page == nil {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage, page == nil {
            ContentUnavailableView {
                Label("Couldn't Load Artist", systemImage: "wifi.exclamationmark")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("Retry") { Task { await load() } }
                    .buttonStyle(.borderedProminent)
            }
        } else if let page {
            let hPad = DuoLayout.horizontalMargin(isWide: isWide)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if isWide {
                        wideArtistHeader(page)
                            .padding(.horizontal, hPad)
                            .padding(.top, 12)
                    } else {
                        artistHeader(page)
                    }

                    ForEach(page.shelves) { shelf in
                        ShelfSectionView(shelf: shelf, onNavigate: onNavigate)
                    }

                    if let bio = page.bio, !bio.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("About")
                                .font(.title3.bold())
                            Text(bio)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if let views = page.views {
                                Text(views)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.horizontal, hPad)
                    }
                }
                .padding(.bottom, player.current != nil ? 96 : 28)
            }
            .onScrollGeometryChange(for: ArtistScrollMetrics.self) { geo in
                ArtistScrollMetrics(
                    offset: geo.contentOffset.y + geo.contentInsets.top,
                    topInset: geo.contentInsets.top
                )
            } action: { _, metrics in
                scrollOffset = metrics.offset
                if metrics.topInset > 0 {
                    navTopInset = metrics.topInset
                }
            }
            .refreshable {
                await load()
            }
        }
    }

    /// Horizontal artist hero banner for unfolded iPhone Duo & iPad.
    private func wideArtistHeader(_ page: ArtistPage) -> some View {
        HStack(alignment: .center, spacing: 24) {
            ArtworkView(
                url: page.portrait.last?.url ?? page.banner.last?.url,
                cornerRadius: page.isChannel ? 20 : 78,
                isCircular: !page.isChannel,
                pixelSize: 1080
            )
            .frame(width: 156, height: 156)
            .shadow(color: .black.opacity(0.24), radius: 16, y: 8)

            VStack(alignment: .leading, spacing: 10) {
                Text(page.name)
                    .font(.largeTitle.bold())
                    .lineLimit(2)
                if let stats = page.audience ?? page.subscribers {
                    Text(stats)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    if let radioID = page.radio {
                        Button {
                            Task {
                                if let radioTracks = try? await ytm.radio(playlistID: radioID), !radioTracks.isEmpty {
                                    player.play(radioTracks, startingAt: 0)
                                }
                            }
                        } label: {
                            Label("Radio", systemImage: "dot.radiowaves.left.and.right")
                                .fontWeight(.semibold)
                                .frame(minWidth: 124)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if account.isSignedIn, let channelID = page.channelID {
                        Button {
                            let next = !isSubscribed
                            isSubscribed = next
                            Task {
                                do {
                                    try await ytm.subscribe(channelID, next)
                                } catch {
                                    isSubscribed = !next
                                }
                            }
                        } label: {
                            Label(isSubscribed ? "Subscribed" : "Subscribe",
                                  systemImage: isSubscribed ? "checkmark" : "plus")
                                .fontWeight(.semibold)
                                .frame(minWidth: 124)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func artistHeader(_ page: ArtistPage) -> some View {
        VStack(spacing: 14) {
            // Space occupied by the floating `DynamicIslandMergeOverlay` portrait at rest.
            Color.clear
                .frame(height: portraitTopGap + portraitSize)

            VStack(spacing: 4) {
                Text(page.name)
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                if let stats = page.audience ?? page.subscribers {
                    Text(stats)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                if let radioID = page.radio {
                    Button {
                        Task {
                            if let radioTracks = try? await ytm.radio(playlistID: radioID), !radioTracks.isEmpty {
                                player.play(radioTracks, startingAt: 0)
                            }
                        }
                    } label: {
                        Label("Radio", systemImage: "dot.radiowaves.left.and.right")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if account.isSignedIn, let channelID = page.channelID {
                    Button {
                        let next = !isSubscribed
                        isSubscribed = next
                        Task {
                            do {
                                try await ytm.subscribe(channelID, next)
                            } catch {
                                isSubscribed = !next
                            }
                        }
                    } label: {
                        Label(isSubscribed ? "Subscribed" : "Subscribe",
                              systemImage: isSubscribed ? "checkmark" : "plus")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let fetched = try await ytm.artist(browseID)
            page = fetched
            isSubscribed = fetched.isSubscribed
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

private struct ArtistScrollMetrics: Equatable {
    let offset: CGFloat
    let topInset: CGFloat
}
