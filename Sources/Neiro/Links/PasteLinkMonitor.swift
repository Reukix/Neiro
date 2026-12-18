import AppKit
import SwiftUI
import YTMKit

/// ⌘V in its window, outside a text field, with a YouTube or YouTube Music link copied: `paste` with the link.
/// Anything else goes on as it would. The pasteboard is only read on that ⌘V, as a paste.
struct PasteLinkMonitor: NSViewRepresentable {
    let paste: (String) -> Void

    func makeNSView(context: Context) -> Monitor { Monitor() }

    func updateNSView(_ monitor: Monitor, context: Context) { monitor.paste = paste }

    final class Monitor: NSView {
        var paste: ((String) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
                guard let self, let window = self.window, event.window === window, window.attachedSheet == nil,
                      modifiers == .command,
                      event.charactersIgnoringModifiers?.lowercased() == "v",
                      !(window.firstResponder is NSText),   // a text field's editor pastes for itself
                      let text = NSPasteboard.general.string(forType: .string), YouTubeLink(text) != nil
                else { return event }
                self.paste?(text)
                return nil
            }
        }
    }
}
