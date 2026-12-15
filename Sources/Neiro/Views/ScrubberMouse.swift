import AppKit
import SwiftUI

/// Takes the mouse for a scrubber, laid over its line, so a drag on it scrubs and never moves the window.
/// The window server drags a window by its title bar (where the toolbar's song display sits) or by its
/// background (the mini player) on its own, from the moment the button goes down, whatever view is under
/// the pointer. What it does heed is NSWindow.isMovable, so while the pointer is over the line the window
/// is held still. It reports where along the line the pointer is, 0...1: while the button is down, and
/// where it's let go.
struct ScrubberMouse: NSViewRepresentable {
    var onChange: (Double) -> Void = { _ in }
    let onEnd: (Double) -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }

    func updateNSView(_ catcher: Catcher, context: Context) {
        catcher.onChange = onChange
        catcher.onEnd = onEnd
    }

    final class Catcher: NSView {
        var onChange: (Double) -> Void = { _ in }
        var onEnd: (Double) -> Void = { _ in }
        /// Whether the window was movable before the pointer came onto the line; nil while it isn't on it.
        private var wasMovable: Bool?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        /// Checked on every move, not only on entering: one that shows up under the pointer gets no entry,
        /// and one that's covered or switched off (allowsHitTesting) mustn't hold the window, nor let go of
        /// it under one that's taking the clicks.
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect]
            addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self))
            if let window { holdWindow(takesPress(at: window.mouseLocationOutsideOfEventStream)) }
        }

        override func mouseEntered(with event: NSEvent) { holdWindow(takesPress(at: event.locationInWindow)) }
        override func mouseMoved(with event: NSEvent) { holdWindow(takesPress(at: event.locationInWindow)) }
        override func mouseExited(with event: NSEvent) { holdWindow(false) }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            holdWindow(false)
            super.viewWillMove(toWindow: newWindow)
        }

        /// Follows the drag right here, as NSSlider does, taking its events off the queue so nothing else
        /// acts on them. A pointer that leaves the line meanwhile lets the window go after the release.
        override func mouseDown(with event: NSEvent) {
            onChange(fraction(of: event))
            while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                guard next.type == .leftMouseDragged else { return onEnd(fraction(of: next)) }
                onChange(fraction(of: next))
            }
        }

        private func holdWindow(_ hold: Bool) {
            guard let window else { return }
            if hold, wasMovable == nil {
                wasMovable = window.isMovable
                window.isMovable = false
            } else if !hold, let wasMovable {
                window.isMovable = wasMovable
                self.wasMovable = nil
            }
        }

        /// Whether a press at this point in the window would come here.
        private func takesPress(at point: NSPoint) -> Bool {
            window?.contentView?.hitTest(point) === self
        }

        private func fraction(of event: NSEvent) -> Double {
            let x = convert(event.locationInWindow, from: nil).x
            return bounds.width > 0 ? min(1, max(0, x / bounds.width)) : 0
        }
    }
}
