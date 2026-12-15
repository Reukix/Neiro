import SwiftUI
import YTMKit

struct ExploreTabView: View {
    let ytm: YTMClient
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player

    @State private var shelves: [Shelf] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading && shelves.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, shelves.isEmpty {
                ContentUnavailableView {
                    Label("Couldn't Load Explore", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(shelves) { shelf in
                            ShelfSectionView(shelf: shelf, onNavigate: onNavigate)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, player.current != nil ? 92 : 24)
                }
                .refreshable {
                    await load()
                }
            }
        }
        .navigationTitle("Explore")
        .task {
            if shelves.isEmpty { await load() }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let page = try await ytm.browse("FEmusic_explore")
            shelves = page.shelves
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
