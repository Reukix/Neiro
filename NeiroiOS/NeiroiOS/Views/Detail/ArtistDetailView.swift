import SwiftUI
import YTMKit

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

    var body: some View {
        Group {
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
                    .padding(.bottom, player.current != nil ? 92 : 24)
                }
            }
        }
        .navigationTitle(page?.name ?? initialName ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
    }

    private func artistHeader(_ page: ArtistPage) -> some View {
        VStack(spacing: 14) {
            ArtworkView(
                url: QueueItem.highResArtworkURL(from: page.portrait.last?.url ?? page.banner.last?.url),
                isCircular: !page.isChannel
            )
            .frame(width: 150, height: 150)
            .shadow(color: .black.opacity(0.22), radius: 14, y: 6)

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
        .padding(.top, 12)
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
