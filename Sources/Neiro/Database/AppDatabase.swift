import Foundation
import SQLite3

/// Neiro's own data on this Mac, in one SQLite database (the system's SQLite: no packages):
/// `~/Library/Application Support/Neiro/neiro.sqlite`. Main actor only; every query is small.
@MainActor
final class AppDatabase {
    enum Value: Equatable {
        case int(Int64), double(Double), text(String), null
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    nonisolated static let file = URL.applicationSupportDirectory.appending(path: "Neiro/neiro.sqlite")

    // ponytail: never closed; it lives as long as the app (tests' in-memory ones just go).
    private let db: OpaquePointer

    /// The app's database, or an empty one in memory (tests).
    init(at url: URL? = nil) throws {
        if let url {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
        }
        var handle: OpaquePointer?
        guard sqlite3_open(url?.path(percentEncoded: false) ?? ":memory:", &handle) == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "couldn't open the database"
            sqlite3_close(handle)
            throw Failure(description: message)
        }
        db = handle
        // A debug build and the installed app can share the file: wait for the other's write, don't fail.
        sqlite3_busy_timeout(db, 1000)
        try exec("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL")
        try migrate()
    }

    // MARK: - Schema

    /// Each step runs once, in order; `user_version` counts the ones done. Only ever add steps.
    private static let migrations = [
        """
        CREATE TABLE recently_played (id TEXT PRIMARY KEY, item TEXT NOT NULL, played_at REAL NOT NULL);
        CREATE TABLE queue (position INTEGER PRIMARY KEY, item TEXT NOT NULL);
        CREATE TABLE playback (id INTEGER PRIMARY KEY CHECK (id = 1), current INTEGER NOT NULL,
                               seconds REAL NOT NULL, source TEXT);
        """,
        // Recently played per account (a hash of it; "" signed out), in insertion order (rowid).
        """
        DROP TABLE recently_played;
        CREATE TABLE recently_played (account TEXT NOT NULL, id TEXT NOT NULL, item TEXT NOT NULL,
                                      PRIMARY KEY (account, id));
        """,
        // Recent searches per account; one row per search whatever its case, newest last (rowid).
        """
        CREATE TABLE recent_search (account TEXT NOT NULL, query TEXT NOT NULL COLLATE NOCASE,
                                    PRIMARY KEY (account, query));
        """
    ]

    private func migrate() throws {
        let done = Int(try rows("PRAGMA user_version").first.flatMap { $0.first?.int } ?? 0)
        for (step, sql) in Self.migrations.enumerated().dropFirst(done) {
            try transaction {
                try exec(sql)
                try exec("PRAGMA user_version = \(step + 1)")
            }
        }
    }

    // MARK: - Queries

    /// Not nestable: a second BEGIN inside fails, and the outer one rolls back.
    func transaction(_ body: () throws -> Void) throws {
        try exec("BEGIN")
        do {
            try body()
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    /// Runs `sql`, one statement or several, with no values.
    func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }

    /// Runs one statement with `values` for its `?`s.
    func run(_ sql: String, _ values: [Value] = []) throws {
        _ = try rows(sql, values)
    }

    /// One statement's rows, each its columns' values.
    func rows(_ sql: String, _ values: [Value] = []) throws -> [[Value]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure() }
        defer { sqlite3_finalize(statement) }
        for (n, value) in values.enumerated() {
            let i = Int32(n + 1)
            let code = switch value {
            case .int(let v): sqlite3_bind_int64(statement, i, v)
            case .double(let v): sqlite3_bind_double(statement, i, v)
            case .text(let v): sqlite3_bind_text(statement, i, v, -1, Self.transient)
            case .null: sqlite3_bind_null(statement, i)
            }
            guard code == SQLITE_OK else { throw failure() }
        }
        var result: [[Value]] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                result.append((0..<sqlite3_column_count(statement)).map { column(statement, $0) })
            case SQLITE_DONE:
                return result
            default:
                throw failure()
            }
        }
    }

    private func column(_ statement: OpaquePointer, _ i: Int32) -> Value {
        switch sqlite3_column_type(statement, i) {
        case SQLITE_INTEGER: .int(sqlite3_column_int64(statement, i))
        case SQLITE_FLOAT: .double(sqlite3_column_double(statement, i))
        case SQLITE_TEXT: .text(String(cString: sqlite3_column_text(statement, i)))
        default: .null
        }
    }

    private func failure() -> Failure { Failure(description: String(cString: sqlite3_errmsg(db))) }

    /// SQLite copies the text before the call returns.
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
}

extension AppDatabase.Value {
    var int: Int64? { if case .int(let v) = self { v } else { nil } }
    var double: Double? {
        switch self {
        case .double(let v): v
        case .int(let v): Double(v)
        default: nil
        }
    }
    var text: String? { if case .text(let v) = self { v } else { nil } }
}
