import AppKit
import SwiftUI

/// The mini player's window as its ⋯ menu sets it: above other apps' windows or not, on every Space
/// (and beside full-screen apps) or only this one. Its close, minimise and zoom buttons stay hidden:
/// a hidden title bar would leave them over the cover, which has its own Close.
struct MiniPlayerWindowStyle: NSViewRepresentable {
    let keepsOnTop: Bool
    let onAllSpaces: Bool

    func makeNSView(context: Context) -> Hook { Hook() }

    func updateNSView(_ hook: Hook, context: Context) {
        hook.style = self
        hook.apply()
    }

    final class Hook: NSView {
        var style: MiniPlayerWindowStyle?

        override func viewDidMoveToWindow() { apply() }

        func apply() {
            guard let window, let style else { return }
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(button)?.isHidden = true
            }
            window.level = style.keepsOnTop ? .floating : .normal
            let everywhere: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            if style.onAllSpaces {
                window.collectionBehavior.formUnion(everywhere)
            } else {
                window.collectionBehavior.subtract(everywhere)
            }
        }
    }
}
