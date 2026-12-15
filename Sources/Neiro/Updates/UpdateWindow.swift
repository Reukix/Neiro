import AppKit
import SwiftUI

/// The update window (`UpdateView`), from the menu bar panel, the notification, Settings or
/// Check for Updates…, brought forward: opening a window doesn't make Neiro the active app.
@MainActor
enum UpdateWindow {
    static let id = "update"

    static func show(_ openWindow: OpenWindowAction) {
        openWindow(id: id)
        NSApp.activate()
    }
}
