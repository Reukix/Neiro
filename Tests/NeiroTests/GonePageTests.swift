import Foundation
import SwiftUI
import Testing
import YTMKit
@testable import Neiro

/// A page YouTube Music no longer has: it leaves Recently played and the sidebar, a banner says so, Home shows.
@MainActor
struct GonePageTests {
    private let card = PlaylistCard(browseID: "VLPLgone", title: "Night Drive", subtitle: "Playlist", thumbnails: [])

    @Test func leavesRecentlyPlayedWithABanner() {
        let player = Player(resolve: { _ in throw CancellationError() }), account = Account()
        let other = PlaylistCard(browseID: "VLPLkept", title: "Deep Focus", subtitle: "Playlist", thumbnails: [])
        player.recent.add(.playlist(other))
        player.recent.add(.playlist(card))
        var shown = SidebarItem.collection(card.browseID)
        let page = Binding { shown } set: { shown = $0 }
        GonePage(player: player, account: account, page: page).leave(card.browseID)
        #expect(player.recent.items.map(\.id) == ["pVLPLkept"])
        #expect(account.saver.change?.kind == .gone)
        #expect(account.saver.change?.announcement == "“Night Drive” is no longer on YouTube Music")
        #expect(shown == .home)
    }

    @Test func somewhereElseStillSaysSo() {
        let player = Player(resolve: { _ in throw CancellationError() }), account = Account()
        GonePage(player: player, account: account, page: nil).leave("MPREgone")
        #expect(account.saver.change?.announcement == "This page is no longer on YouTube Music")
        #expect(account.saver.change?.canUndo == false)
    }

    @Test func removingWhatIsntThere() {
        let recent = RecentlyPlayed()
        recent.add(.playlist(card))
        #expect(recent.remove("pVLPLother") == nil && recent.items.count == 1)
        #expect(recent.remove("pVLPLgone")?.title == "Night Drive" && recent.items.isEmpty)
    }
}
