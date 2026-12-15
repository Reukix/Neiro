import AppKit
import SwiftUI

/// Where full screen's window buttons are: shown with the menu bar or not, and how far below the top of
/// the window they come (the menu bar's height; none where the menu bar sits beside a camera notch).
/// It changes every frame of the menu bar's slide: only what reads `offset` redraws, so read it in
/// small views (`followsMenuBar`, the bar's backdrop), not in a whole window's body.
@MainActor @Observable
final class FullScreenReveal {
    fileprivate(set) var isShown = false
    fileprivate(set) var offset: CGFloat = 0

    /// Only ever on the views that move (`.animation(_:value:)`), never `withAnimation`: an animated
    /// transaction reaches the window's own size, and leaving full screen under one sent the window's
    /// width up by the full-screen difference on every layout pass, until AppKit gave up (a hang, or
    /// a crash).
    static let slide = Animation.easeInOut(duration: 0.25)
}

extension View {
    /// Moves down with the menu bar in full screen, as it slides.
    func followsMenuBar(_ reveal: FullScreenReveal?) -> some View {
        modifier(FollowsMenuBar(reveal: reveal))
    }
}

private struct FollowsMenuBar: ViewModifier {
    let reveal: FullScreenReveal?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: reveal?.offset ?? 0)
            .animation(reduceMotion ? nil : FullScreenReveal.slide, value: reveal?.offset)
    }
}

/// Lives in the window toolbar's item. In full screen macOS moves the toolbar, the window's buttons
/// with it, into a window of its own that slides down with the menu bar, drawn on an opaque band over
/// the top of the page. This clears that band, as Rex does: AppKit's own title bar views, by name, so
/// a later macOS that renames them just shows the band again. And it follows the band down, frame by
/// frame, so the sidebar and the bar of controls make room for the buttons.
struct FullScreenToolbarHook: NSViewRepresentable {
    let reveal: FullScreenReveal

    func makeNSView(context: Context) -> Hook { Hook(reveal: reveal) }

    func updateNSView(_ hook: Hook, context: Context) {}

    final class Hook: NSView {
        private let reveal: FullScreenReveal
        private weak var mainWindow: NSWindow?
        private var observer: NSObjectProtocol?
        /// Where the band was last seen, to tell it coming down from going up.
        private var lastDrop: CGFloat = 0
        private var comingDown = false

        init(reveal: FullScreenReveal) {
            self.reveal = reveal
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            guard NSStringFromClass(type(of: window)).contains("FullScreen") else {
                mainWindow = window
                // Hide the enclosing NSToolbarItemViewer so it keeps the tall toolbar height
                // without intercepting left/right clicks over TopBar controls when the window shrinks.
                var ancestor = superview
                while let view = ancestor {
                    if NSStringFromClass(type(of: view)).contains("ToolbarItemViewer") {
                        view.isHidden = true
                        break
                    }
                    ancestor = view.superview
                }
                // Back from full screen, mid AppKit's own resize: in place at once, no animation.
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { set(shown: false, offset: 0) }
                return
            }
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window,
                                                              queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.measure() }   // a few times as it slides
            }
            measure()
        }

        /// Shown once it reaches below the top of the window. macOS says where it is only a few times
        /// as it slides, too few to follow: at the first sign of it coming down (or going up) the
        /// sidebar and the bar of controls move all the way, in one animation of their own.
        private func measure() {
            let main = mainWindow ?? NSApp.windows.first { $0.styleMask.contains(.fullScreen) }
            guard let window, let main else { return }
            Self.clearBand(of: window)
            let top = main.frame.maxY, band = window.frame
            let shown = band.minY < top - 1
            let drop = shown ? max(0, top - band.maxY).rounded() : 0
            devLog("full screen: band \(shown ? "\(drop) pt down" : "up")")
            if !shown {
                comingDown = false
            } else if !reveal.isShown || drop > lastDrop {
                comingDown = true
            } else if drop < lastDrop - 2 {   // not a wobble: on its way back up
                comingDown = false
            }
            lastDrop = drop
            set(shown: shown, offset: comingDown ? Self.fullDrop(on: main.screen) : 0)
        }

        /// How far the band comes down past the top of the window: the menu bar's height, less what of
        /// it sits beside a camera notch, above the window.
        private static func fullDrop(on screen: NSScreen?) -> CGFloat {
            let menuBar = NSApp.mainMenu?.menuBarHeight ?? 24
            return max(0, menuBar - (screen?.safeAreaInsets.top ?? 0)).rounded()
        }

        /// Only what changed: each set redraws what reads it.
        private func set(shown: Bool, offset: CGFloat) {
            if reveal.isShown != shown { reveal.isShown = shown }
            if reveal.offset != offset { reveal.offset = offset }
        }

        private static func clearBand(of window: NSWindow) {
            window.isOpaque = false
            window.backgroundColor = .clear
            var views = [window.contentView?.superview ?? window.contentView].compactMap(\.self)
            while let view = views.popLast() {
                let name = NSStringFromClass(type(of: view))
                if name == "NSTitlebarBackgroundView" || name == "_NSTitlebarDecorationView" { view.isHidden = true }
                views += view.subviews
            }
        }
    }
}

/// Behind the bar of controls while full screen's menu bar is down: a sheet of blur from the top of the
/// window to just below the bar, its lower edge soft, so the bar, moved down, doesn't sit straight on
/// the page. It comes in as the menu bar slides.
struct MenuBarBackdrop: View {
    let reveal: FullScreenReveal
    /// The bar's height, with the space above it.
    let barHeight: CGFloat
    private let fade: CGFloat = 22
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: 1 - fade / (barHeight + reveal.offset + fade)),
                                       .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(height: barHeight + reveal.offset + fade)
            .offset(y: fade)
            .opacity(min(1, reveal.offset / 12))
            .animation(reduceMotion ? nil : FullScreenReveal.slide, value: reveal.offset)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
