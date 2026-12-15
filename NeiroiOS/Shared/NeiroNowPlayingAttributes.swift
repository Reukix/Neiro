import ActivityKit
import Foundation

/// ActivityKit attributes shared between the main `NeiroiOS` app and the `NeiroWidgets` extension.
/// Carries everything needed (including a compact ~2 KB cover thumbnail) inside `ContentState`,
/// requiring zero App Groups entitlements so it works seamlessly with free Personal Teams.
struct NeiroNowPlayingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        let videoID: String
        let title: String
        let artist: String
        let liveLyric: String?
        let translation: String?
        let isPlaying: Bool
        let elapsed: Double
        let duration: Double
        let updatedAt: Date
        let accentR: Double
        let accentG: Double
        let accentB: Double
        let thumbnailJPEG: Data?

        /// Live GPU-ticking progress interval for Lock Screen & Expanded Dynamic Island progress bars.
        var playbackInterval: ClosedRange<Date>? {
            guard isPlaying, duration > 1 else { return nil }
            let clampedElapsed = max(0, min(elapsed, duration))
            let start = updatedAt.addingTimeInterval(-clampedElapsed)
            let end = start.addingTimeInterval(duration)
            guard end > start else { return nil }
            return start...end
        }

        var progressFraction: Double {
            guard duration > 0 else { return 0 }
            return max(0, min(elapsed / duration, 1))
        }
    }

    let sessionID: String
}
