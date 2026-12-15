import Foundation

/// Settings › General › Open on: the page a new main window shows.
enum LaunchPage: String {
    case home, lastPage

    static let key = "openOn"
}

extension SidebarItem {
    private static let lastKey = "lastPage"

    /// Home, or the page last shown when Settings › General › Open on says so.
    static var atLaunch: SidebarItem { atLaunch(.standard) }

    static func atLaunch(_ defaults: UserDefaults) -> SidebarItem {
        guard defaults.string(forKey: LaunchPage.key) == LaunchPage.lastPage.rawValue,
              let data = defaults.data(forKey: lastKey),
              let page = try? JSONDecoder().decode(SidebarItem.self, from: data) else { return .home }
        return page
    }

    /// Kept whatever Open on says, so switching to Where I left off works from the next launch. Not
    /// Search: its query isn't kept, and an empty results page is no place to come back to.
    func remember(in defaults: UserDefaults = .standard) {
        guard self != .search, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.lastKey)
    }
}
