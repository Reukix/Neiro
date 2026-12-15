import Foundation
import Observation

/// The last few searches run here, newest first, per account like Recently played. In the database.
@MainActor @Observable
final class RecentSearches {
    static let limit = 5

    @ObservationIgnored private var all: [String] = []
    /// The last account's until `Account` knows whose these are (offline it may never), as Recently played.
    @ObservationIgnored private var scope = UserDefaults.standard.string(forKey: RecentlyPlayed.scopeKey) ?? ""
    /// Where they're kept once `load` has read them; until then (tests) they stay in memory.
    @ObservationIgnored private var database: AppDatabase?

    func load(from database: AppDatabase) {
        self.database = database
        reload()
    }

    /// Shows `account`'s own: `Account.recentlyPlayedScope`.
    func scope(to account: String) {
        guard account != scope else { return }
        scope = account
        reload()
    }

    func add(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        all = Array(([query] + all.filter { $0.caseInsensitiveCompare(query) != .orderedSame }).prefix(Self.limit))
        do { try database?.addSearch(query, for: scope, keeping: Self.limit) } catch { devLog("database: \(error)") }
    }

    /// Those with `typed` in them; all of them while nothing is typed.
    func matching(_ typed: String) -> [String] {
        typed.isEmpty ? all : all.filter { $0.localizedStandardContains(typed) }
    }

    private func reload() {
        guard let database else { return all = [] }
        do { all = try database.searches(for: scope, limit: Self.limit) } catch { devLog("database: \(error)") }
    }
}
