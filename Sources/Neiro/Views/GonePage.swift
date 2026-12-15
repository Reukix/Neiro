import SwiftUI
import YTMKit

/// A page YouTube Music no longer has (a playlist deleted there, an album or artist taken down), opened from Recently
/// played or anywhere else: it leaves Recently played and the sidebar, a banner says so, and Home shows instead.
@MainActor
struct GonePage {
    let player: Player
    let account: Account
    let page: Binding<SidebarItem>?

    func leave(_ browseID: String) {
        let left = ["p", "a", "r"].compactMap { player.recent.remove($0 + browseID) }.first
        let listed = account.playlists.first { $0.browseID == browseID }
        account.forgetPlaylist(browseID)
        let name = left?.title ?? listed?.title
        account.saver.tellGone(name.map { "“\($0)”" } ?? String(localized: "This page"),
                               art: (left?.thumbnails ?? listed?.thumbnails)?.url(atLeast: 56))
        devLog("gone: \(browseID)")
        page?.wrappedValue = .home
    }
}
