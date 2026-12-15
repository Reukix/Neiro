import SwiftUI
import YTMKit

/// Library › History, as in the design: under the page's heading, what the account played lately
/// in YouTube Music's groups ("Today", "Last week", "November 2026"), a song to a row.
struct HistoryView: View {
    @Environment(Account.self) private var account
    @State private var sections: [HistorySection]?
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("History")
                    .font(.system(size: 28, weight: .heavy))
                    .padding(.bottom, 2)   // with a group's 14 over its heading, the design's 16
                    .accessibilityAddTraits(.isHeader)
                ForEach(sections ?? []) { section in
                    Section {
                        ForEach(section.items) { item in
                            HistoryRow(item: item, group: section.items, remove: remove)
                        }
                    } header: {
                        Text(section.title)
                            .font(.system(size: 15, weight: .bold))
                            .padding(.top, 14)
                            .padding(.bottom, 2)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .pageStatus {
            if !account.isSignedIn {
                ContentUnavailableView("Sign in to see your history", systemImage: "clock",
                                       description: Text("Use the account button in the toolbar."))
            } else if let error {
                ContentUnavailableView("Couldn't load History", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if sections == nil {
                ProgressView()
            } else if sections?.isEmpty == true {
                ContentUnavailableView("Nothing played yet", systemImage: "clock",
                                       description: Text("Songs you play show up here."))
            }
        }
        .navigationTitle("History")
        .task(id: account.identity) { await load() }
    }

    private func load() async {
        sections = nil
        error = nil
        guard account.isSignedIn else { return }
        do {
            sections = try await ytm.history()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Takes the song out of History; its row goes once YouTube Music has done it.
    private func remove(_ item: HistoryItem) {
        guard let token = item.feedbackToken else { return }
        Task {
            do {
                try await ytm.removeFromHistory(token)
                withAnimation {
                    sections = sections?.compactMap { section in
                        var section = section
                        section.items.removeAll { $0.id == item.id }
                        return section.items.isEmpty ? nil : section
                    }
                }
            } catch {
                account.problem = error.localizedDescription
            }
        }
    }
}
