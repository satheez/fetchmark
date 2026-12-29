import Foundation
import SQLite3

public struct HistoryEntry: Identifiable, Equatable, Sendable {
    public var id: Int64
    public var title: String
    public var url: String
    public var format: String
    public var path: String
    public var date: Date
    public var status: String   // "done", "failed" or "cancelled"
    public var version: String  // see Version; empty for downloads made before it was recorded

    public init(id: Int64 = 0, title: String, url: String, format: String, path: String, date: Date, status: String, version: String = "") {
        self.id = id
        self.title = title
        self.url = url
        self.format = format
        self.path = path
        self.date = date
        self.status = status
        self.version = version
    }
}

/// Past downloads, in a small SQLite file in the app's folder.
public final class HistoryStore {
    private var db: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(path: String) throws {
        if sqlite3_open(path, &db) != SQLITE_OK {
            throw NSError(domain: "Fetchmark", code: 2, userInfo: [NSLocalizedDescriptionKey: "Couldn't open the history file."])
        }
        try exec("""
            CREATE TABLE IF NOT EXISTS downloads (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL, url TEXT NOT NULL, format TEXT NOT NULL,
                path TEXT NOT NULL, date REAL NOT NULL, status TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS downloads_date ON downloads(date);
            """)
        // Added after 0.1.0. Fails harmlessly when the column is already there.
        try? exec("ALTER TABLE downloads ADD COLUMN version TEXT NOT NULL DEFAULT ''")
    }

    deinit { sqlite3_close(db) }

    @discardableResult
    public func add(_ e: HistoryEntry) throws -> Int64 {
        let stmt = try prepare("INSERT INTO downloads (title, url, format, path, date, status, version) VALUES (?, ?, ?, ?, ?, ?, ?)")
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, e.title); bind(stmt, 2, e.url); bind(stmt, 3, e.format); bind(stmt, 4, e.path)
        sqlite3_bind_double(stmt, 5, e.date.timeIntervalSince1970)
        bind(stmt, 6, e.status); bind(stmt, 7, e.version)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
        return sqlite3_last_insert_rowid(db)
    }

    /// Newest first. An empty search returns everything (up to the limit).
    public func search(_ text: String, limit: Int = 1000) -> [HistoryEntry] {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let sql = q.isEmpty
            ? "SELECT id, title, url, format, path, date, status, version FROM downloads ORDER BY date DESC, id DESC LIMIT ?"
            : "SELECT id, title, url, format, path, date, status, version FROM downloads WHERE title LIKE ? ESCAPE '\\' OR url LIKE ? ESCAPE '\\' ORDER BY date DESC, id DESC LIMIT ?"
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        if q.isEmpty {
            sqlite3_bind_int(stmt, 1, Int32(limit))
        } else {
            let escaped = q.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
            bind(stmt, 1, "%\(escaped)%"); bind(stmt, 2, "%\(escaped)%")
            sqlite3_bind_int(stmt, 3, Int32(limit))
        }
        var rows: [HistoryEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW { rows.append(entry(stmt)) }
        return rows
    }

    /// Finished downloads, newest first, grouped by video (see `Links.videoKey`).
    public func finishedByVideo(limit: Int = 10_000) -> [String: [HistoryEntry]] {
        guard let stmt = try? prepare("SELECT id, title, url, format, path, date, status, version FROM downloads WHERE status = 'done' AND path <> '' ORDER BY date DESC, id DESC LIMIT ?") else { return [:] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(limit))
        var out: [String: [HistoryEntry]] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let e = entry(stmt)
            out[Links.videoKey(e.url), default: []].append(e)
        }
        return out
    }

    /// The last finished download that was saved at this path.
    public func finished(at path: String) -> HistoryEntry? {
        guard let stmt = try? prepare("SELECT id, title, url, format, path, date, status, version FROM downloads WHERE status = 'done' AND path = ? ORDER BY date DESC, id DESC LIMIT 1") else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, path)
        return sqlite3_step(stmt) == SQLITE_ROW ? entry(stmt) : nil
    }

    private func entry(_ stmt: OpaquePointer?) -> HistoryEntry {
        HistoryEntry(
            id: sqlite3_column_int64(stmt, 0),
            title: column(stmt, 1), url: column(stmt, 2), format: column(stmt, 3), path: column(stmt, 4),
            date: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5)),
            status: column(stmt, 6), version: column(stmt, 7))
    }

    public func delete(id: Int64) throws {
        let stmt = try prepare("DELETE FROM downloads WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
    }

    public func clear() throws { try exec("DELETE FROM downloads") }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw lastError() }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw lastError() }
        return stmt
    }

    private func bind(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, Self.transient)
    }

    private func column(_ stmt: OpaquePointer?, _ col: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, col) else { return "" }
        return String(cString: c)
    }

    private func lastError() -> NSError {
        NSError(domain: "Fetchmark", code: 3, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
    }
}
