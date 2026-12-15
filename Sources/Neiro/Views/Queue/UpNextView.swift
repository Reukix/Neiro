import SwiftUI
import YTMKit

/// Up Next, a glass panel beside the page: where the queue came from, the playing song, then
/// what plays next. Click a song to jump to it, drag to reorder.
struct UpNextView: View {
    var close: (() -> Void)?
    @Environment(Player.self) private var player

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Up Next").font(.system(size: 15, weight: .bold))
                    if let source = player.source {
                        Text("Playing from \(source)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                UpNextMenu()
                if let close {
                    Button("Close Up Next", systemImage: "xmark", action: close)
                        .labelStyle(.iconOnly)
                        .buttonStyle(GlyphButtonStyle(size: 28))
                }
            }
            .padding(EdgeInsets(top: 0, leading: 4, bottom: 10, trailing: 4))

            if let current = player.current {
                QueueRow(item: current, isCurrent: true)
                    .songDrag { [Track(current)] }
            }
            UpcomingList()
            AutoplayToggle()
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay {
            if player.queue.isEmpty {
                ContentUnavailableView("Nothing queued", systemImage: "text.alignleft",
                                       description: Text("Songs you play show up here."))
            }
        }
        .modifier(PlayerSurface(cornerRadius: 24))
    }
}
