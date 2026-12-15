import SwiftUI

/// Physical hinge posture of a foldable device such as iPhone Duo (iOS 27.1+).
enum DuoHingePosture: Equatable, Sendable {
    case none
    case closed
    case partiallyOpen(angleDegrees: Double)
    case fullyOpen

    var isPartiallyOpen: Bool {
        if case .partiallyOpen = self { return true }
        return false
    }
}

/// Active hinge/crease division rect reported by iOS 27.1+ `ReservedRegion.Kind.division`.
struct DuoHingeDivision: Equatable, Sendable {
    let frame: CGRect

    /// True when the hinge runs horizontally across the screen (tabletop / flex posture).
    var isHorizontal: Bool { frame.width > frame.height }

    /// True when the hinge runs vertically down the screen (book-style dual-pane posture).
    var isVertical: Bool { frame.height >= frame.width }
}

/// Centralized adaptive layout metrics for iPhone, iPhone Duo folded cover display (`466×678 pt`),
/// iPhone Duo unfolded inner display (`951×669 pt` / `669×951 pt`), and iPad.
enum DuoLayout {
    /// Cover screen on iPhone Duo (`466×678 pt`) and landscape unfolded (`951×669 pt`) are both
    /// significantly shorter vertically than a standard tall iPhone (`852–956 pt`).
    static func isShortHeight(_ height: CGFloat) -> Bool {
        height > 0 && height < 740
    }

    /// True on unfolded iPhone Duo (`669 pt` portrait / `951 pt` landscape) and iPad.
    static func isWide(width: CGFloat, horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
        horizontalSizeClass == .regular || width >= 600
    }

    /// Standard horizontal page margin (`24 pt` on unfolded wide screens, `16 pt` on compact screens).
    static func horizontalMargin(isWide: Bool) -> CGFloat {
        isWide ? 24 : 16
    }
}

extension GeometryProxy {
    /// Returns the active division region (hinge crease) on iOS 27.1+ foldable hardware, if any.
    var duoDivision: DuoHingeDivision? {
        if #available(iOS 27.1, *) {
            if let region = reservedRegions(kind: .division).first(where: \.isActive) {
                return DuoHingeDivision(frame: region.frame)
            }
        }
        return nil
    }
}

extension View {
    /// Observes hardware hinge posture changes on iPhone Duo (iOS 27.1+) while compiling cleanly
    /// on iOS 18–27.0.
    @ViewBuilder
    func observeDuoHinge(_ onChange: @escaping (DuoHingePosture) -> Void) -> some View {
        if #available(iOS 27.1, *) {
            self.onHingeChange { _, context in
                guard let hinge = context.hinge else {
                    onChange(.none)
                    return
                }
                switch hinge.status {
                case .closed:
                    onChange(.closed)
                case .partiallyOpen:
                    onChange(.partiallyOpen(angleDegrees: hinge.angle.degrees))
                case .fullyOpen:
                    onChange(.fullyOpen)
                default:
                    onChange(.none)
                }
            }
        } else {
            self
        }
    }

    /// Disables the iPhone Duo cover-screen vertical bar on fullscreen media players (per Apple HIG)
    /// so Now Playing uses the full centered horizontal width.
    @ViewBuilder
    func disableVerticalBarIfSupported() -> some View {
        if #available(iOS 27.1, *) {
            self.toolbarVerticalBehavior(.disabled)
        } else {
            self
        }
    }

    /// Keeps the primary tab bar prioritized inside iPhone Duo's vertical bar (iOS 27.1+).
    @ViewBuilder
    func preferTabBarInVerticalToolbar() -> some View {
        if #available(iOS 27.1, *) {
            self.toolbarVerticalCompressionBehavior(.prefersTabBar)
        } else {
            self
        }
    }

    /// Adds scroll-end clearance on the edge occupied by iPhone Duo's floating vertical bar so the
    /// final item in horizontal carousels can always scroll completely clear of the bar.
    @ViewBuilder
    func duoHorizontalCarouselPadding(base: CGFloat) -> some View {
        if #available(iOS 27.1, *) {
            modifier(DuoCarouselVerticalBarPaddingModifier(base: base))
        } else {
            self.padding(.horizontal, base)
        }
    }

    /// Adds gentle top breathing room on screens where iPhone Duo moves the status bar to a vertical edge.
    @ViewBuilder
    func duoVerticalBarTopPadding(standard: CGFloat, verticalBar: CGFloat) -> some View {
        if #available(iOS 27.1, *) {
            modifier(DuoVerticalBarTopPaddingModifier(standard: standard, verticalBar: verticalBar))
        } else {
            self.padding(.top, standard)
        }
    }
}

@available(iOS 27.1, *)
private struct DuoCarouselVerticalBarPaddingModifier: ViewModifier {
    let base: CGFloat
    @Environment(\.toolbarVerticalEdge) private var verticalEdge

    func body(content: Content) -> some View {
        content
            .padding(.leading, verticalEdge == .leading ? base + 76 : base)
            .padding(.trailing, verticalEdge == .trailing ? base + 76 : base)
    }
}

@available(iOS 27.1, *)
private struct DuoVerticalBarTopPaddingModifier: ViewModifier {
    let standard: CGFloat
    let verticalBar: CGFloat
    @Environment(\.toolbarVerticalEdge) private var verticalEdge

    func body(content: Content) -> some View {
        content.padding(.top, verticalEdge != nil ? verticalBar : standard)
    }
}
