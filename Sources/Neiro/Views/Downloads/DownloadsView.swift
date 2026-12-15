import SwiftUI

/// Library › Downloads, as in the design: under the page's heading, a card saying what downloads are
/// for (with Remove All…), then a row for each song, album or playlist kept on this Mac.
struct DownloadsView: View {
    @Environment(Downloads.self) private var downloads

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Downloads")
                    .font(.system(size: 28, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                DownloadsBanner()
                LazyVStack(spacing: 0) {
                    ForEach(downloads.index.items) { item in
                        DownloadRow(item: item)
                    }
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .pageStatus {
            if downloads.index.items.isEmpty {
                ContentUnavailableView("No downloads yet", systemImage: "arrow.down.circle",
                                       description: Text("Download a song, an album or a playlist from its menu."))
            }
        }
        .navigationTitle("Downloads")
    }
}
