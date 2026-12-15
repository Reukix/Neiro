import SwiftUI

/// The next few songs in the menu bar popover: cover, title, length. Clicking one plays it.
struct MenuBarUpNext: View {
    let items: [QueueItem]
    @Environment(Player.self) private var player

    var body: some View {
        if items.isEmpty {
            Text("No upcoming songs")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(items) { item in
                        Button { play(item) } label: {
                            HStack(spacing: 10) {
                                ArtworkView(url: item.artworkURL)
                                    .frame(width: 26, height: 26)
                                    .clipShape(.rect(cornerRadius: 5))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)
                                    if !item.artist.isEmpty {
                                        Text(item.artist)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 8)
                                if let duration = item.duration {
                                    Text(timeText(duration))
                                        .font(.system(size: 11))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(MenuRowStyle(height: 36))
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func play(_ item: QueueItem) {
        if let index = player.queue.firstIndex(where: { $0.id == item.id }) { player.start(index) }
    }
}
