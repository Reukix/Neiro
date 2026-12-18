import SwiftUI
import YTMKit

/// The songs after the playing one. Offsets here start after it; the queue's start at its top. A row drags to a new
/// place among them, or out onto a sidebar playlist. (A List's rows wouldn't lift off with a drag of their own.)
struct UpcomingList: View {
    /// A QueueRow's: its 34 pt cover and padding. One height, so the pointer's height says which gap it's over.
    private static let rowHeight: CGFloat = 46
    @Environment(Player.self) private var player
    /// The gap a dragged row is over.
    @State private var gap: Int?

    var body: some View {
        let currentIndex = player.index ?? 0
        // ponytail: the last 50 played, as below; more if anyone scrolls back for them.
        let previous = Array(player.queue.enumerated().prefix(currentIndex).suffix(50))
        let base = (player.index ?? -1) + 1
        // ponytail: the next 200, so a whole library played as one queue stays quick to show and
        // reorder; more if anyone wants to reorder further down.
        let upcoming = Array(player.queue.enumerated().dropFirst(base).prefix(200))
        let more = player.queue.count - base - upcoming.count
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !previous.isEmpty {
                        Text("History")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(EdgeInsets(top: 4, leading: 6, bottom: 2, trailing: 6))
                        LazyVStack(spacing: 0) {
                            ForEach(previous, id: \.element.id) { i, item in
                                Button { player.start(i) } label: {
                                    QueueRow(item: item, showsHandle: false)
                                        .frame(height: Self.rowHeight)
                                        .opacity(0.6)
                                }
                                .buttonStyle(.plain)
                                .focusEffectDisabled()
                                .contextMenu { SongMenu(track: Track(item)) }
                            }
                        }
                    }
                    if !upcoming.isEmpty {
                        if !previous.isEmpty {
                            Divider()
                                .padding(.horizontal, 6)
                                .padding(.top, 6)
                        }
                        Text("Up Next")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(EdgeInsets(top: 12, leading: 6, bottom: 4, trailing: 6))
                            .accessibilityAddTraits(.isHeader)
                            .id("up-next-anchor")
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(upcoming, id: \.element.id) { i, item in
                            Button { player.start(i) } label: {
                                QueueRow(item: item, showsHandle: true).frame(height: Self.rowHeight)
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .songDrag(queued: item.id) { [Track(item)] }
                            .contextMenu {
                                Button("Remove from Queue", role: .destructive) {
                                    if let liveIndex = player.queue.firstIndex(where: { $0.id == item.id }) {
                                        player.remove(atOffsets: [liveIndex])
                                    }
                                }
                                Divider()
                                SongMenu(track: Track(item), showsAddToQueue: false, showsRating: false)
                            }
                        }
                    }
                    .contentShape(.rect)
                    .onDrop(of: [SongDrag.type], delegate: QueueRowDrop(
                        rowHeight: Self.rowHeight, rows: upcoming.count, gap: $gap
                    ) { id, gap in
                        guard let from = player.queue.firstIndex(where: { $0.id == id }) else { return }
                        player.move(fromOffsets: [from], toOffset: base + gap)
                    })
                    .overlay(alignment: .topLeading) {
                        if let gap {
                            Capsule()
                                .fill(.tint)
                                .frame(height: 3)
                                .offset(y: CGFloat(gap) * Self.rowHeight - 1.5)
                                .allowsHitTesting(false)
                        }
                    }
                    if more > 0 {
                        Text("and \(more) more")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .overlay {
                if upcoming.isEmpty, previous.isEmpty, !player.queue.isEmpty {
                    ContentUnavailableView("Nothing next", systemImage: "list.bullet",
                                           description: Text("Songs you queue show up here."))
                }
            }
            .onAppear {
                if !upcoming.isEmpty { scroller.scrollTo("up-next-anchor", anchor: .top) }
            }
            .onChange(of: player.index) { _, _ in
                if !upcoming.isEmpty { scroller.scrollTo("up-next-anchor", anchor: .top) }
            }
        }
    }
}
