import Foundation
import Observation
import YTMKit

/// What you played lately, newest first, each once: the album, playlist or artist you played from,
/// or the song when it played on its own. Home's first shelf; kept in the database between launches,
/// one list per account (and one signed out), so each comes back when its account signs in again.
@MainActor @Observable
final class RecentlyPlayed {
    static let limit = 18
    /// The last account's, so its list shows at launch while the account loads.
    static let scopeKey = "recentlyPlayedAccount"

    private(set) var items: [ShelfItem] = []
    /// Whose list: `Account.recentlyPlayedScope`.
    @ObservationIgnored private var scope = UserDefaults.standard.string(forKey: scopeKey) ?? ""
    /// Where they're kept once `load` has read them; until then (tests) they stay in memory.
    @ObservationIgnored private var database: AppDatabase?

    func load(from database: AppDatabase) {
        self.database = database
        reload()
    }

    /// Shows `account`'s own list.
    func scope(to account: String) {
        guard account != scope else { return }
        scope = account
        UserDefaults.standard.set(account, forKey: Self.scopeKey)
        reload()
    }

    func add(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        do {
            try database?.addRecentlyPlayed(item, for: scope, keeping: Self.limit)
        } catch {
            devLog("database: \(error)")
        }
    }

    /// Takes out the item with that id (`ShelfItem.id`), if it's here; it comes back, for its name and cover.
    @discardableResult
    func remove(_ id: String) -> ShelfItem? {
        guard let at = items.firstIndex(where: { $0.id == id }) else { return nil }
        let item = items.remove(at: at)
        do { try database?.removeRecentlyPlayed(id, for: scope) } catch { devLog("database: \(error)") }
        return item
    }

    private func reload() {
        guard let database else { return items = [] }
        do { items = try database.recentlyPlayed(for: scope, limit: Self.limit) } catch { devLog("database: \(error)") }
    }
}
