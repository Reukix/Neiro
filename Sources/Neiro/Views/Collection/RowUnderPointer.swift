import AppKit

/// A song table's right-click (or Control-click) on a row not chosen chooses it first, as Finder and Music do. A
/// SwiftUI context menu says nothing as it opens, so a local event monitor hears the click; the row is the one
/// the pointer is over, which the table keeps here as the pointer moves (not observed: no redraw for it).
@MainActor
final class RowUnderPointer {
    var row: SongRow.ID?
    private var monitor: Any?

    func start(_ pick: @escaping @MainActor (SongRow.ID) -> Void) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            if event.type == .rightMouseDown || event.modifierFlags.contains(.control), let row = self?.row {
                pick(row)
            }
            return event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
