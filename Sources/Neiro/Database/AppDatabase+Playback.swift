import Foundation
import YTMKit

/// What was playing at quit, and Recently played.
extension AppDatabase {
    /// Nothing playing: the queue goes, so the next launch opens on nothing.
    func saveQueue(_ saved: SavedQueue?) throws {
        try transaction {
            try exec("DELETE FROM queue; DELETE FROM playback")
            guard let saved else { return }
            for (n, item) in saved.items.enumerated() {
                try run("INSERT INTO queue (position, item) VALUES (?, ?)", [.int(Int64(n)), try json(item)])
            }
            try run("INSERT INTO playback (id, current, seconds, source) VALUES (1, ?, ?, ?)",
                    [.int(Int64(saved.index)), .double(saved.position), saved.source.map(Value.text) ?? .null])
        }
    }

    func savedQueue() throws -> SavedQueue? {
        guard let row = try rows("SELECT current, seconds, source FROM playback").first, let index = row[0].int else {
            return nil
        }
        let items = try rows("SELECT item FROM queue ORDER BY position").map { try decode(QueueItem.self, $0[0]) }
        return SavedQueue(items: items, index: Int(index), position: row[1].double ?? 0, source: row[2].text)
    }

    /// Newest first: by insertion (`INSERT OR REPLACE` gives a played-again item a new, highest rowid),
    /// not by the clock, which can go back.
    func recentlyPlayed(for account: String, limit: Int) throws -> [ShelfItem] {
        try rows("SELECT item FROM recently_played WHERE account = ? ORDER BY rowid DESC LIMIT ?",
                 [.text(account), .int(Int64(limit))])
            .compactMap { try? decode(ShelfItem.self, $0[0]) }
    }

    /// Puts `item` first (once), and lets the oldest past `limit` go.
    func addRecentlyPlayed(_ item: ShelfItem, for account: String, keeping limit: Int) throws {
        try transaction {
            try run("INSERT OR REPLACE INTO recently_played (account, id, item) VALUES (?, ?, ?)",
                    [.text(account), .text(item.id), try json(item)])
            try run("""
                DELETE FROM recently_played WHERE account = ?1 AND rowid NOT IN
                (SELECT rowid FROM recently_played WHERE account = ?1 ORDER BY rowid DESC LIMIT ?2)
                """, [.text(account), .int(Int64(limit))])
        }
    }

    func removeRecentlyPlayed(_ id: String, for account: String) throws {
        try run("DELETE FROM recently_played WHERE account = ? AND id = ?", [.text(account), .text(id)])
    }

    private func json(_ value: some Encodable) throws -> Value {
        .text(String(bytes: try JSONEncoder().encode(value), encoding: .utf8) ?? "")
    }

    private func decode<T: Decodable>(_ type: T.Type, _ value: Value) throws -> T {
        try JSONDecoder().decode(type, from: Data((value.text ?? "").utf8))
    }
}
