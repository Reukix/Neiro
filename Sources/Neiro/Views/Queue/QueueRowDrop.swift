import SwiftUI

/// An Up Next row dragged to a new place among the others. The rows are all one height, so where the pointer is says
/// which gap it's over: `gap` (0 is above the first row), which the list draws as a line. Songs from anywhere else
/// aren't taken here.
struct QueueRowDrop: DropDelegate {
    let rowHeight: CGFloat
    let rows: Int
    @Binding var gap: Int?
    /// Moves the lifted row, the queue's item, to the gap.
    let drop: (_ item: QueueItem.ID, _ gap: Int) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        SongDrag.queued != nil && info.hasItemsConforming(to: [SongDrag.type])
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        gap = PlaylistRowDrop.gap(atY: info.location.y, rowHeight: rowHeight, rows: rows)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { gap = nil }

    func performDrop(info: DropInfo) -> Bool {
        let target = gap ?? PlaylistRowDrop.gap(atY: info.location.y, rowHeight: rowHeight, rows: rows)
        gap = nil
        guard let item = SongDrag.queued else { return false }
        drop(item, target)
        return true
    }
}
