import AppKit

/// The sitting mochi cat silhouette from Neiro's icon, drawn as a clean monochrome template image
/// for the macOS menu bar so it adapts seamlessly to light and dark menu bars.
@MainActor
enum AppMark {
    static let image = mark(badged: false)
    /// The mark with an update dot knocked out at the top right, same bounding size so nothing shifts.
    static let badged = mark(badged: true)

    private static func mark(badged: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            let scale = rect.width / 24
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * scale, y: y * scale) }
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
                NSRect(x: x * scale, y: y * scale, width: w * scale, height: h * scale)
            }

            NSColor.black.setFill()
            NSColor.black.setStroke()

            // 1. Plump sitting mochi-cat silhouette with rounded ears and cozy base.
            let cat = NSBezierPath()
            cat.move(to: point(7.2, 19.6))
            cat.curve(to: point(7.0, 11.4), controlPoint1: point(5.3, 17.6), controlPoint2: point(5.6, 13.8))
            cat.curve(to: point(8.1, 4.9), controlPoint1: point(6.7, 8.8), controlPoint2: point(7.0, 6.2))
            cat.curve(to: point(10.8, 6.6), controlPoint1: point(8.9, 3.8), controlPoint2: point(9.8, 5.0))
            cat.curve(to: point(14.8, 6.6), controlPoint1: point(12.0, 6.3), controlPoint2: point(13.6, 6.3))
            cat.curve(to: point(17.5, 4.9), controlPoint1: point(15.8, 5.0), controlPoint2: point(16.7, 3.8))
            cat.curve(to: point(18.6, 11.4), controlPoint1: point(18.6, 6.2), controlPoint2: point(18.9, 8.8))
            cat.curve(to: point(17.4, 19.6), controlPoint1: point(20.1, 14.0), controlPoint2: point(20.0, 17.8))
            cat.curve(to: point(7.2, 19.6), controlPoint1: point(15.0, 20.5), controlPoint2: point(9.6, 20.5))
            cat.close()
            cat.fill()

            // 2. Curled tail sweeping gently up on the lower left.
            let tail = NSBezierPath()
            tail.move(to: point(7.5, 18.5))
            tail.curve(to: point(3.2, 14.2), controlPoint1: point(4.4, 18.7), controlPoint2: point(2.9, 16.6))
            tail.lineWidth = 2.0 * scale
            tail.lineCapStyle = .round
            tail.stroke()

            if badged {
                let dot = box(18.8, 1.5, 3.8, 3.8)
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                NSBezierPath(ovalIn: dot.insetBy(dx: -1.1 * scale, dy: -1.1 * scale)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSBezierPath(ovalIn: dot).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = badged
            ? String(localized: "Neiro, update available")
            : "Neiro"
        return image
    }
}
