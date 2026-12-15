import CoreGraphics
import SwiftUI

/// The mini player's three shapes, from its ⋯ menu: the cover alone, the cover with Up Next or the
/// lyrics under it, or a strip for a corner of the screen.
enum MiniPlayerForm: String, CaseIterable, Identifiable {
    case cover, coverWithPanel, strip

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .cover: "Cover"
        case .coverWithPanel: "Cover with Up Next & Lyrics"
        case .strip: "Strip"
        }
    }

    /// The window's size.
    var size: CGSize {
        switch self {
        case .cover: CGSize(width: 280, height: 280)
        case .coverWithPanel: CGSize(width: 280, height: 540)
        case .strip: CGSize(width: 360, height: 60)
        }
    }
}
