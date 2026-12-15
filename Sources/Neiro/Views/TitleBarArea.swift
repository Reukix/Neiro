import AppKit
import SwiftUI

extension View {
    /// Empty space standing in for the title bar: a drag moves the window, and a double-click does what
    /// a title bar's does (System Settings › Desktop & Dock): zoom, minimise or nothing.
    func titleBarArea() -> some View {
        overlay(TitleBarDragArea())
    }
}

/// Moves the window itself, as Tic's notes do: each step puts it where it started plus how far the pointer has
/// gone. macOS's own drag (SwiftUI's `WindowDragGesture`, the hidden title bar's) lost the pointer between
/// displays: each time the window crossed, AppKit put it back where it last was on that display
/// (`_saveWindowLayoutFrame:forScreen:`) and the drag carried on from there. So macOS may not move it at all.
private struct TitleBarDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView {
        /// A title bar drags its window even before it's in front.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        /// Nor by its hidden title bar, a press on a toolbar button included. Code can still move it.
        override func viewDidMoveToWindow() {
            window?.isMovable = false
        }

        override func mouseDown(with event: NSEvent) {
            guard let window, !window.styleMask.contains(.fullScreen) else { return }
            if event.clickCount == 2 { return TitleBarDoubleClick.perform(on: window) }
            let start = window.convertPoint(toScreen: event.locationInWindow), origin = window.frame.origin
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]),
                  next.type == .leftMouseDragged {
                let pointer = NSEvent.mouseLocation
                var moved = NSPoint(x: origin.x + pointer.x - start.x, y: origin.y + pointer.y - start.y)
                // The top stays below the menu bar, as a title bar's drag keeps it.
                if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) {
                    moved.y = min(moved.y, screen.visibleFrame.maxY - window.frame.height)
                }
                window.setFrameOrigin(moved)
            }
        }
    }
}

@MainActor
enum TitleBarDoubleClick {
    static func perform(on window: NSWindow) {
        let defaults = UserDefaults.standard
        let legacy = defaults.bool(forKey: "AppleMiniaturizeOnDoubleClick") ? "Minimize" : "Maximize"
        switch defaults.string(forKey: "AppleActionOnDoubleClick") ?? legacy {
        case "Minimize": window.miniaturize(nil)
        case "None": break
        // ponytail: "Fill" zooms too, which fills the screen here; Window › Fill has no public API.
        default: window.zoom(nil)
        }
    }
}
