import SwiftUI
import YTMKit

struct HistoryView: View {
    let ytm: YTMClient
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player

    @State private var sections: [HistorySection] = []
    @State private var filterText = ""
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var filteredSections: [HistorySection] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sections }
        return sections.compactMap { section in
            let matches = section.items.filter { entry in
                entry.track.title.localizedCaseInsensitiveContains(query)
                    || entry.track.artists.contains { $0.name.localizedCaseInsensitiveContains(query) }
                    || (entry.track.album?.name.localizedCaseInsensitiveContains(query) ?? false)
            }
            guard !matches.isEmpty else { return nil }
            var copy = section
            copy.items = matches
            return copy
        }
    }

    var body: some View {
        Group {
            if isLoading && sections.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, sections.isEmpty {
                ContentUnavailableView {
                    Label("Couldn't Load History", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else if sections.isEmpty {
                ContentUnavailableView("No History", systemImage: "clock")
            } else {
                List {
                    ForEach(filteredSections) { section in
                        Section(section.title) {
                            let tracks = section.items.map(\.track)
                            ForEach(Array(section.items.enumerated()), id: \.element.id) { idx, entry in
                                TrackRowView(
                                    track: entry.track,
                                    onPlay: { player.play(tracks, startingAt: idx) },
                                    onNavigate: onNavigate
                                )
                                .swipeActions {
                                    if let token = entry.feedbackToken {
                                        Button(role: .destructive) {
                                            Task { await remove(entry: entry, in: section.id, token: token) }
                                        } label: {
                                            Label("Remove", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .contentMargins(.bottom, player.current != nil ? 80 : 0, for: .scrollContent)
                .refreshable {
                    await load()
                }
            }
        }
        .navigationTitle("History")
        .searchable(text: $filterText, prompt: "Filter history")
        .task {
            await load()
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            sections = try await ytm.history()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func remove(entry: HistoryItem, in sectionID: UUID, token: String) async {
        do {
            try await ytm.removeFromHistory(token)
            if let sIdx = sections.firstIndex(where: { $0.id == sectionID }) {
                sections[sIdx].items.removeAll { $0.id == entry.id }
                if sections[sIdx].items.isEmpty {
                    sections.remove(at: sIdx)
                }
            }
        } catch {}
    }
}
