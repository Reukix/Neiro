import Foundation
import SwiftUI
import Testing
@testable import Neiro

@MainActor
struct SettingsTests {
    /// Open on › Where I left off: every page, associated values and all, comes back as it was left.
    @Test func lastPageRoundTrips() throws {
        let defaults = try #require(UserDefaults(suiteName: "neiro-tests-\(UUID())"))
        let pages: [SidebarItem] = [.liked, .collection("VLPL123"), .artist("UC123"),
                                    .browse("FEmusic_moods_and_genres_category", params: "ggMPOg1"), .browse("FEx", params: nil)]
        defaults.set(LaunchPage.lastPage.rawValue, forKey: LaunchPage.key)
        for page in pages {
            page.remember(in: defaults)
            #expect(SidebarItem.atLaunch(defaults) == page)
        }

        SidebarItem.search.remember(in: defaults)
        #expect(SidebarItem.atLaunch(defaults) == pages.last, "Search isn't kept: its query isn't")

        defaults.set(LaunchPage.home.rawValue, forKey: LaunchPage.key)
        #expect(SidebarItem.atLaunch(defaults) == .home)
    }

    /// System follows the Mac's accent, except Multicolor, where Neiro uses its own Moon Gold.
    @Test func multicolorMeansMoonGold() {
        #expect(AccentChoice.gold.color != nil)
        #expect(AccentChoice.system.tint(macIsMulticolor: true) == AccentChoice.gold.color)
        #expect(AccentChoice.system.tint(macIsMulticolor: false) == nil)
        #expect(AccentChoice.blue.tint(macIsMulticolor: true) == .blue)
    }

    @Test func notificationSubtitle() {
        var song = QueueItem(videoID: "x", title: "Song", artist: "Artist", album: "Album")
        #expect(SongNotifications.subtitle(song) == "Artist · Album")
        song.album = nil
        #expect(SongNotifications.subtitle(song) == "Artist")
    }
}
