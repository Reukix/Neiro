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

    @State private var page: ArtistPage?
    @State private var isSubscribed = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var scrollOffset: CGFloat = 0
    @State private var navTopInset: CGFloat = 104

    private let portraitSize: CGFloat = 164
    private let portraitTopGap: CGFloat = 6

    private var mergeProgress: CGFloat {
        let travel = max(navTopInset + portraitTopGap + portraitSize / 2 - 29.5, 80)
        return min(max(scrollOffset / travel, 0), 1)
    }

    var body: some View {
        ZStack(alignment: .top) {
            contentView

            if let page {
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
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .toolbarBackground(mergeProgress > 0.85 ? .automatic : .hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(page?.name ?? initialName ?? "")
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(Double(min(max((mergeProgress - 0.78) / 0.22, 0), 1)))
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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    artistHeader(page)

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
                        .padding(.horizontal, 16)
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
