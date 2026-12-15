import Foundation

/// Recent searches, per account, newest first (by rowid).
extension AppDatabase {
    func searches(for account: String, limit: Int) throws -> [String] {
        try rows("SELECT query FROM recent_search WHERE account = ? ORDER BY rowid DESC LIMIT ?",
                 [.text(account), .int(Int64(limit))]).compactMap { $0[0].text }
    }

    /// Puts `query` first (once, whatever its case), and lets the oldest past `limit` go.
    func addSearch(_ query: String, for account: String, keeping limit: Int) throws {
        try transaction {
            // NOCASE folds only ASCII: "BEYONCÉ" replaces "Beyoncé" here, as in RecentSearches.
            let same = try rows("SELECT query FROM recent_search WHERE account = ?", [.text(account)])
                .compactMap { $0[0].text }.filter { $0.caseInsensitiveCompare(query) == .orderedSame }
            for old in same {
                try run("DELETE FROM recent_search WHERE account = ? AND query = ?", [.text(account), .text(old)])
            }
            try run("INSERT INTO recent_search (account, query) VALUES (?, ?)", [.text(account), .text(query)])
            try run("""
                DELETE FROM recent_search WHERE account = ?1 AND rowid NOT IN
                (SELECT rowid FROM recent_search WHERE account = ?1 ORDER BY rowid DESC LIMIT ?2)
                """, [.text(account), .int(Int64(limit))])
        }
    }
}
