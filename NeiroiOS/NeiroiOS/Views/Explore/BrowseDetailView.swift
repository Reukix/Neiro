import SwiftUI
import YTMKit

/// Drill-down browse page for Explore buttons (Charts, New Releases, Moods & Genres) and See All links.
struct BrowseDetailView: View {
    let ytm: YTMClient
    let browseID: String
    let params: String?
    let initialTitle: String?
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player

    @State private var page: BrowsePage?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading && page == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, page == nil {
                ContentUnavailableView {
                    Label("Couldn't Load Page", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else if let page {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(page.shelves) { shelf in
                            ShelfSectionView(shelf: shelf, isDetailPage: true, onNavigate: onNavigate)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, player.current != nil ? 92 : 24)
                }
            }
        }
        .navigationTitle(page?.title ?? initialTitle ?? "")
        .navigationBarTitleDisplayMode(.large)
        .toolbarVisibility(.visible, for: .navigationBar)
        .task {
            await load()
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            page = try await ytm.browse(browseID, params: params)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
