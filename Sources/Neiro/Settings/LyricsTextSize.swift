import CoreGraphics

/// Settings › Lyrics › Text size, for synced and plain lyrics alike. Medium is the design's 24 pt,
/// and the room between lines was drawn for it.
enum LyricsTextSize: String, CaseIterable {
    case small, medium, large

    var points: CGFloat {
        switch self {
        case .small: 20
        case .medium: 24
        case .large: 30
        }
    }

    /// A spacing drawn for Medium, at this size.
    func scaled(_ value: CGFloat) -> CGFloat {
        value * points / 24
    }
}
