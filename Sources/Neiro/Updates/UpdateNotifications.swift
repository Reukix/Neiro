import Foundation
import UserNotifications

/// One notification per new version (`UpdateChecker`), each on its own identifier ("update-0.2.0") so
/// it never replaces the song notification ("now-playing"). Permission is asked here, the first time
/// there's an update, so macOS's prompt comes with its reason.
@MainActor
enum UpdateNotifications {
    private nonisolated static let prefix = "update-"

    /// For the notification center's delegate: an update's banner, rather than a song's.
    nonisolated static func isUpdate(_ identifier: String) -> Bool { identifier.hasPrefix(prefix) }

    static func post(_ release: AppRelease, current: String) async {
        // Unbundled (`swift run`) there's no notification center, as in SongNotifications.
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert])) == true else {
            return devLog("update: notifications not allowed; the menu bar panel still offers it")
        }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Neiro v\(release.version) is available")
        content.body = String(localized: "You have v\(current). Click to see what's new.")
        let request = UNNotificationRequest(identifier: prefix + release.version, content: content, trigger: nil)
        try? await center.add(request)
    }
}
