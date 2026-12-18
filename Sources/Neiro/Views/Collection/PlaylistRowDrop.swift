import SwiftUI
import UniformTypeIdentifiers

/// Rows of the account's own playlist dragged to a new place in it, or songs dragged in from the rest of the page (a
/// suggestion, a search result). The rows are all one height, so where the pointer is says which gap it's over:
/// `gap` (0 is above the first row), which the table draws as a line. Sorted, the playlist puts songs in its sort's
/// place, so there's no line, and its rows stay put.
struct PlaylistRowDrop: DropDelegate {
    /// The rows' own type, this app's alone: the page's link drop and other apps leave it be.
    static let type = UTType(exportedAs: "dev.neiro.macos.playlist-rows")

    let rowHeight: CGFloat
    let rows: Int
    /// The account's own playlist the table shows; nil on any other page, or while it loads, which take nothing.
    let playlist: String?
    /// Manual ordering.
    let ordered: Bool
    @Binding var gap: Int?
    /// Where they were let go (nil, sorted), and whether they're its own rows moving.
    let drop: (_ gap: Int?, _ moving: Bool) -> Void

    private func moving(_ info: DropInfo) -> Bool { info.hasItemsConforming(to: [Self.type]) }

    func validateDrop(info: DropInfo) -> Bool {
        guard let playlist else { return false }
        let takes = moving(info) ? ordered : SongDrag.from != playlist
        if !takes { devLog("drop: refused on \(playlist), moving \(moving(info)), ordered \(ordered)") }
        return takes
    }

    /// The gap nearest `y` down the rows: 0 above the first, `rows` below the last.
    static func gap(atY y: CGFloat, rowHeight: CGFloat, rows: Int) -> Int {
        min(rows, max(0, Int((y / rowHeight).rounded())))
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if ordered { gap = Self.gap(atY: info.location.y, rowHeight: rowHeight, rows: rows) }
        return DropProposal(operation: moving(info) ? .move : .copy)
    }

    func dropExited(info: DropInfo) { gap = nil }

    func performDrop(info: DropInfo) -> Bool {
        let target = gap ?? (ordered ? Self.gap(atY: info.location.y, rowHeight: rowHeight, rows: rows) : nil)
        gap = nil
        drop(target, moving(info))
        return true
    }
}
