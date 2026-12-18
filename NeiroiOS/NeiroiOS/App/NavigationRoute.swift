import Foundation
import Observation
import YTMKit

enum NavigationRoute: Hashable, Identifiable {
    case collection(browseID: String, title: String?)
    case artist(browseID: String, name: String?)
    case browse(browseID: String, params: String?, title: String?)
    case likedSongs
    case history
    case downloads
    case librarySection(LibrarySection, title: String)

    var id: Self { self }
}

enum AppTab: Hashable {
    case home
    case explore
    case library
    case search
}

/// Global UI coordination state shared across tabs, sheets, Duo side drawer, and player overlays.
@MainActor @Observable
final class AppCoordinator {
    var selectedTab: AppTab = .home
    var showNowPlaying = false
    var showSignIn = false
    var showSettings = false
    var pendingSignInAfterSettings = false
    var isPresentingModalDetail = false
    var playlistPickerTrack: Track?
    var pendingRoute: NavigationRoute?
    var showDuoSidePanel: Bool {
        didSet { UserDefaults.standard.set(showDuoSidePanel, forKey: Self.duoSidePanelKey) }
    }
    var recentSearches: [String] = []

    private static let recentSearchesKey = "neiro.ios.recentSearches"
    private static let duoSidePanelKey = "neiro.ios.duoSidePanel"

    init() {
        recentSearches = UserDefaults.standard.stringArray(forKey: Self.recentSearchesKey) ?? []
        showDuoSidePanel = UserDefaults.standard.object(forKey: Self.duoSidePanelKey) as? Bool ?? false
    }

    /// Dismisses Now Playing (if open) and pushes `route` onto the active tab's navigation stack.
    func navigate(to route: NavigationRoute) {
        showNowPlaying = false
        pendingRoute = route
    }

    func recordSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentSearches.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        recentSearches.insert(trimmed, at: 0)
        if recentSearches.count > 12 {
            recentSearches = Array(recentSearches.prefix(12))
        }
        UserDefaults.standard.set(recentSearches, forKey: Self.recentSearchesKey)
    }

    func removeRecentSearch(_ query: String) {
        recentSearches.removeAll { $0 == query }
        UserDefaults.standard.set(recentSearches, forKey: Self.recentSearchesKey)
    }

    func clearRecentSearches() {
        recentSearches = []
        UserDefaults.standard.removeObject(forKey: Self.recentSearchesKey)
    }
}
