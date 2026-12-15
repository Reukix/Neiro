import AppIntents
import Foundation
import YTMKit

/// Bridges `AppIntents` invoked by Siri, Shortcuts, and Control Center back to the live app state.
@MainActor
final class NeiroRuntimeBridge {
    static let shared = NeiroRuntimeBridge()

    weak var player: PlayerEngine?
    weak var coordinator: AppCoordinator?
    var ytm: YTMClient?

    private init() {}

    func bind(ytm: YTMClient, player: PlayerEngine, coordinator: AppCoordinator) {
        self.ytm = ytm
        self.player = player
        self.coordinator = coordinator
    }
}

struct NeiroOpenDownloadsIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Offline Downloads"
    static let description = IntentDescription("Opens your offline downloaded songs in Neiro.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NeiroRuntimeBridge.shared.coordinator?.selectedTab = .library
        NeiroRuntimeBridge.shared.coordinator?.navigate(to: .downloads)
        return .result()
    }
}

struct NeiroOpenLikedSongsIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Liked Songs"
    static let description = IntentDescription("Opens your Liked Songs in Neiro.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NeiroRuntimeBridge.shared.coordinator?.selectedTab = .library
        NeiroRuntimeBridge.shared.coordinator?.navigate(to: .likedSongs)
        return .result()
    }
}

struct NeiroAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NeiroTogglePlaybackIntent(),
            phrases: [
                "Play or pause in \(.applicationName)",
                "Toggle music in \(.applicationName)",
            ],
            shortTitle: "Play / Pause",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: NeiroNextTrackIntent(),
            phrases: [
                "Next song in \(.applicationName)",
                "Skip track in \(.applicationName)",
            ],
            shortTitle: "Next Song",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: NeiroOpenDownloadsIntent(),
            phrases: [
                "Open downloads in \(.applicationName)",
                "Show offline music in \(.applicationName)",
            ],
            shortTitle: "Offline Downloads",
            systemImageName: "arrow.down.circle.fill"
        )
        AppShortcut(
            intent: NeiroOpenLikedSongsIntent(),
            phrases: [
                "Open liked songs in \(.applicationName)",
            ],
            shortTitle: "Liked Songs",
            systemImageName: "hand.thumbsup.fill"
        )
    }
}
