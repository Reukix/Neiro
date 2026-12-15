import AppKit
import SwiftUI

/// Getting to the mini player. It takes the main window's place, hiding it rather than closing it, so
/// Open Neiro (`MainWindow.show`, which closes the mini player) brings it back as it was.
@MainActor
enum MiniPlayer {
    static let id = "mini"

    /// The mini player in the main window's place.
    static func show(_ openWindow: OpenWindowAction) {
        openWindow(id: id)
        for window in NSApp.windows where window.identifier?.rawValue.hasPrefix("main") == true {
            window.orderOut(nil)
        }
    }

    /// Whether the mini player is open (on screen or minimised), for reopening it at the next launch.
    /// A closed one can linger in `NSApp.windows`, invisible.
    static var isOpen: Bool {
        NSApp.windows.contains {
            ($0.isVisible || $0.isMiniaturized) && $0.identifier?.rawValue.hasPrefix(id) == true
        }
    }
}
