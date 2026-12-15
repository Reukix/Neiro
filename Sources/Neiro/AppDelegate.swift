import AppKit
import SwiftUI
import UserNotifications

/// The Dock menu, as in the design: Play or Pause, Next, Previous; Like, Start Radio, Crossfade.
/// macOS adds the windows, Options, Hide and Quit after it. Also where notification clicks land.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var player: Player?
    var database: AppDatabase?
    var account: Account?
    var updates: UpdateChecker?
    var openWindow: OpenWindowAction?

    /// Before launch finishes, so a click on an update notification that launched Neiro still arrives.
    /// Unbundled (`swift run`) there's no notification center to be the delegate of.
    func applicationWillFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleIdentifier != nil { UNUserNotificationCenter.current().delegate = self }
    }

    /// Whether the mini player was open at quit, so it opens again at launch.
    static let miniPlayerOpenKey = "miniPlayerOpen"

    func applicationWillHide(_ notification: Notification) { saveMiniPlayer() }

    /// While Neiro is hidden (⌘H) every window reads as closed: what `applicationWillHide` saw stands.
    func applicationWillTerminate(_ notification: Notification) {
        if !NSApp.isHidden { saveMiniPlayer() }
        do { try database?.saveQueue(player?.saved) } catch { devLog("database: couldn't save the queue: \(error)") }
    }

    private func saveMiniPlayer() {
        UserDefaults.standard.set(MiniPlayer.isOpen, forKey: Self.miniPlayerOpenKey)
    }

    /// A click on the Dock icon brings the main window back, even with the mini player showing in its place.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard let openWindow else { return true }
        MainWindow.show(openWindow)
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard let player else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let song = player.current
        menu.addItem(ActionMenuItem(player.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                                    enabled: song != nil, handler: player.togglePlay))
        menu.addItem(ActionMenuItem(String(localized: "Next"), enabled: player.upNext != nil, handler: player.next))
        menu.addItem(ActionMenuItem(String(localized: "Previous"), enabled: song != nil, handler: player.previous))
        menu.addItem(.separator())
        if let account, account.isSignedIn, let song {
            let liked = account.likedIDs.contains(song.videoID)
            menu.addItem(ActionMenuItem(String(localized: "Like"), checked: liked) {
                Task { await account.setLiked(!liked, videoID: song.videoID) }
            })
        }
        menu.addItem(ActionMenuItem(String(localized: "Start Radio"), enabled: song != nil) {
            guard let song else { return }
            Task { await player.playRadio(from: song) }
        })
        let crossfade = player.settings
        menu.addItem(ActionMenuItem(String(localized: "Crossfade · \(Int(crossfade.length)) s"),
                                    checked: crossfade.enabled) {
            player.settings.enabled.toggle()
        })
        return menu
    }
}

/// Update notifications show even while Neiro is in front (it's news either way), and a click opens the
/// update window. A song's notification stays hidden then, as it was before Neiro had a delegate, and
/// a click on one just brings Neiro forward.
extension AppDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        UpdateNotifications.isUpdate(notification.request.identifier) ? [.banner, .list] : []
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard UpdateNotifications.isUpdate(response.notification.request.identifier) else { return }
        await showUpdate()
    }

    /// A notification from an earlier run may arrive before this run has checked: check first.
    private func showUpdate() async {
        guard let updates, let openWindow else { return }
        if updates.available == nil { await updates.check(userAsked: true) }
        if updates.available != nil { UpdateWindow.show(openWindow) }
    }
}
