import AppKit
import SwiftUI

extension EnvironmentValues {
    /// Whether the main window is full screen, where its toolbar comes down only with the menu bar.
    @Entry var isFullScreen = false
}

/// Reports whether its window is full screen, from just before it goes in or comes out, so the
/// window's chrome changes on the way rather than after.
struct FullScreenReader: NSViewRepresentable {
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> Hook { Hook() }

    func updateNSView(_ hook: Hook, context: Context) {
        hook.report = { isFullScreen = $0 }
    }

    final class Hook: NSView {
        var report: ((Bool) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            let now = window.styleMask.contains(.fullScreen)
            Task { @MainActor [weak self] in self?.report?(now) }   // not during the view update
            let changes = [(NSWindow.willEnterFullScreenNotification, true),
                           (NSWindow.willExitFullScreenNotification, false)]
            for (name, full) in changes {
                let observer = NotificationCenter.default.addObserver(forName: name, object: window,
                                                                      queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report?(full) }
                }
                observers.append(observer)
            }
            #if DEBUG
            // For the layout-loop crash: each size the window is given, as it's given.
            observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification,
                                                                    object: window, queue: nil) { [weak window] _ in
                MainActor.assumeIsolated {
                    guard let window else { return }
                    let size = window.frame.size, insets = window.contentView?.safeAreaInsets
                    devLog("window: \(Int(size.width))×\(Int(size.height)), safe area top \(insets?.top ?? -1)"
                           + (window.styleMask.contains(.fullScreen) ? ", full screen" : ""))
                }
            })
            for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window,
                                                                        queue: .main) { _ in
                    MainActor.assumeIsolated { devLog("window: \(name.rawValue)") }
                })
            }
            #endif
        }
    }
}
