import SwiftUI
import YTMKit

/// The account's own playlist's name, its description when it has one, and who sees it before the songs' count.
/// They change in Edit Details (`PlaylistDetailsForm`).
struct PlaylistDetails: View {
    let songs: PlaylistSongs
    let summary: String

    var body: some View {
        Text(songs.title).font(.system(size: 32, weight: .heavy))
        if !songs.about.isEmpty {
            Text(songs.about).foregroundStyle(.secondary).help(songs.about)
        }
        HStack(spacing: 4) {
            if let privacy = songs.privacy {
                Image(systemName: privacy.symbol).imageScale(.small).accessibilityHidden(true)
                Text(verbatim: "\(privacy.title) · \(summary)")
            } else {
                Text(summary)
            }
        }
        .foregroundStyle(.secondary)
    }
}

extension PlaylistPrivacy {
    var title: String {
        switch self {
        case .private: String(localized: "Private")
        case .unlisted: String(localized: "Unlisted")
        case .public: String(localized: "Public")
        }
    }

    /// Who sees it.
    var audience: String {
        switch self {
        case .private: String(localized: "Only you")
        case .unlisted: String(localized: "Anyone with the link")
        case .public: String(localized: "Anyone")
        }
    }

    var symbol: String {
        switch self {
        case .private: "lock"
        case .unlisted: "link"
        case .public: "globe"
        }
    }
}
