import SwiftUI
import YTMKit

struct HomeTabView: View {
    let ytm: YTMClient
    let onNavigate: (NavigationRoute) -> Void

    @Environment(AccountStore.self) private var account
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme

    @State private var chips: [MoodChip] = []
    @State private var selectedChip: MoodChip?
    @State private var shelves: [Shelf] = []
    @State private var continuation: String?
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading && shelves.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, shelves.isEmpty {
                ContentUnavailableView {
                    Label("Couldn't Load Home", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { Task { await loadHome(chip: selectedChip) } }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        if !chips.isEmpty {
                            moodChipBar
                        }

                        ForEach(shelves) { shelf in
                            ShelfSectionView(shelf: shelf, onNavigate: onNavigate)
                        }

                        if continuation != nil {
                            HStack {
                                Spacer()
                                ProgressView()
                                    .task { await loadMore() }
                                Spacer()
                            }
                            .padding(.vertical, 12)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, player.current != nil ? 92 : 24)
                }
                .refreshable {
                    await loadHome(chip: selectedChip)
                }
            }
        }
        .navigationTitle("Home")
        .toolbar {
            if let photo = account.info?.photo {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        coordinator.showSettings = true
                    } label: {
                        ArtworkView(url: photo, isCircular: true)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Settings")
                }
                .hideSharedGlassBackground()
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        coordinator.showSettings = true
                    } label: {
                        Image(systemName: account.isSignedIn ? "person.crop.circle.fill" : "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
        .task(id: account.sessionVersion) {
            await loadHome(chip: selectedChip)
        }
    }

    private var moodChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.params) { chip in
                    let active = selectedChip?.params == chip.params
                    Button {
                        let next = active ? nil : chip
                        selectedChip = next
                        Task { await loadHome(chip: next) }
                    } label: {
                        Text(chip.title)
                            .font(.subheadline.weight(.medium))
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
            .padding(.horizontal, 16)
        }
    }

    private func loadHome(chip: MoodChip?) async {
        isLoading = true
        errorMessage = nil
        do {
            let page = try await ytm.home(chip: chip)
            if chip == nil || chips.isEmpty {
                chips = page.chips
            }
            shelves = page.shelves
            continuation = page.continuation
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let more = try? await ytm.home(continuation: token) {
            shelves.append(contentsOf: more.shelves)
            continuation = more.continuation
        } else {
            continuation = nil
        }
    }
}
