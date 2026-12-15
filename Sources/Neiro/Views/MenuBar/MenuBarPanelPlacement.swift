import AppKit
import SwiftUI

/// Keeps the menu bar panel under the item that was clicked. SwiftUI places it from where it thinks the item is (its
/// status bar window), but macOS now draws menu bar items itself and can show ours somewhere else: in the `»`
/// overflow, beside the app's menus, or on another screen's menu bar. There SwiftUI's panel lands hundreds of points
/// to one side. macOS doesn't pass the click on, but the pointer is where it was clicked.
struct MenuBarPanelPlacement: NSViewRepresentable {
    func makeNSView(context: Context) -> Hook { Hook() }
    func updateNSView(_ hook: Hook, context: Context) {}

    final class Hook: NSView {
        private var shown: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let shown { NotificationCenter.default.removeObserver(shown) }
            guard let window else { return }
            shown = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window,
                                                           queue: .main) { [weak self] _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.place() } }   // after SwiftUI's own
            }
        }

        // ponytail: the click is taken as the item's middle, so the panel can sit a few points off where SwiftUI
        // would put it, by as far as the click was from the middle.
        /// Opened by a click outside where SwiftUI thinks the item is: moved by as much as the item really is from
        /// there, so it sits under the item as SwiftUI meant it to. Opened from the keyboard it stays put.
        private func place() {
            guard let window else { return }
            let click = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { NSMouseInRect(click, $0.frame, false) }),
                  click.y >= screen.frame.maxY - 50
            else { return }
            guard let item = NSApp.windows.first(where: { $0.className.contains("StatusBar") })?.frame else {
                return devLog("menu bar panel: no status bar window among \(NSApp.windows.map(\.className))")
            }
            guard !NSMouseInRect(click, item.insetBy(dx: 0, dy: -8), false) else {
                return devLog("menu bar panel: SwiftUI had it right, clicked at \(Int(click.x))")
            }
            let dx = click.x - item.width / 2 - item.minX, dy = screen.frame.maxY - item.maxY
            let frame = window.frame, visible = screen.visibleFrame
            let moved = NSPoint(x: min(max(frame.minX + dx, visible.minX + 6), visible.maxX - frame.width - 6),
                                y: min(frame.minY + dy, visible.maxY - frame.height))
            devLog("menu bar panel: clicked at \(Int(click.x)),\(Int(click.y)); SwiftUI thought the item at "
                   + "\(Int(item.minX)),\(Int(item.minY)) (\(Int(item.width)) wide); panel \(Int(frame.minX)) → "
                   + "\(Int(moved.x)),\(Int(moved.y))")
            window.setFrameOrigin(moved)
        }
    }
}
