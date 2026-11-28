import Foundation
import SQLite3

/// SQLite's SQLITE_TRANSIENT macro is not imported into Swift.
private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Thin SQLite wrapper. All calls are made from the main thread.
final class Database {
    static let shared = Database()

    /// ~/Library/Application Support/ClipStack
    static let baseDir: URL = {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return support.appendingPathComponent("ClipStack", isDirectory: true)
    }()

    /// ~/Library/Application Support/ClipStack/images
    static let imagesDir: URL = baseDir.appendingPathComponent("images", isDirectory: true)

    private var db: OpaquePointer?

    private enum Bind {
        case int(Int64)
        case real(Double)
        case text(String)
    }

    private init() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Database.imagesDir, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        _ = chmod(Database.baseDir.path, 0o700)
        _ = chmod(Database.imagesDir.path, 0o700)

        let path = Database.baseDir.appendingPathComponent("clipstack.sqlite").path
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &db, flags, nil) != SQLITE_OK {
            NSLog("CLIPSTACK: could not open database at \(path): \(errorMessage)")
        }
        _ = chmod(path, 0o600)

        exec("PRAGMA journal_mode=WAL;")
        exec("PRAGMA synchronous=NORMAL;")
        exec("PRAGMA foreign_keys=OFF;")
        exec("""
            CREATE TABLE IF NOT EXISTS items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind INTEGER NOT NULL,
                text TEXT,
                hash TEXT NOT NULL,
                app TEXT,
                bundle TEXT,
                created REAL NOT NULL,
                pinned INTEGER NOT NULL DEFAULT 0,
                file TEXT,
                paths TEXT,
                rtf BLOB,
                imgType TEXT
            );
            """)
        exec("CREATE INDEX IF NOT EXISTS idx_items_created ON items(created);")
        exec("CREATE INDEX IF NOT EXISTS idx_items_hash ON items(hash);")

        // WAL side files inherit the main file's permissions, but tighten them anyway.
        _ = chmod(path + "-wal", 0o600)
        _ = chmod(path + "-shm", 0o600)
    }

    deinit {
        sqlite3_close(db)
    }

    // MARK: - Low level helpers

    private var errorMessage: String {
        if let c = sqlite3_errmsg(db) { return String(cString: c) }
        return "unknown error"
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        let rc = sqlite3_exec(db, sql, nil, nil, nil)
        if rc != SQLITE_OK {
            NSLog("CLIPSTACK SQL error: \(errorMessage) in \(sql)")
            return false
        }
        return true
    }

    private func prepare(_ sql: String) -> OpaquePointer? {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
            NSLog("CLIPSTACK SQL prepare error: \(errorMessage) in \(sql)")
            sqlite3_finalize(stmt)
            return nil
        }
        return stmt
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value = value {
            sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindBlob(_ stmt: OpaquePointer?, _ index: Int32, _ data: Data?) {
        guard let data = data, !data.isEmpty else {
            sqlite3_bind_null(stmt, index)
            return
        }
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            _ = sqlite3_bind_blob(stmt, index, buffer.baseAddress, Int32(buffer.count), SQLITE_TRANSIENT)
        }
    }

    private func bind(_ stmt: OpaquePointer?, _ values: [Bind], startingAt start: Int32 = 1) {
        var index = start
        for value in values {
            switch value {
            case .int(let v): sqlite3_bind_int64(stmt, index, v)
            case .real(let v): sqlite3_bind_double(stmt, index, v)
            case .text(let v): sqlite3_bind_text(stmt, index, v, -1, SQLITE_TRANSIENT)
            }
            index += 1
        }
    }

    private func columnText(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: c)
    }

    private func columnData(_ stmt: OpaquePointer?, _ index: Int32) -> Data? {
        guard let p = sqlite3_column_blob(stmt, index) else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, index))
        return Data(bytes: p, count: count)
    }

    private static func encodePaths(_ paths: [String]) -> String? {
        guard !paths.isEmpty, let data = try? JSONEncoder().encode(paths) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodePaths(_ json: String?) -> [String] {
        guard let json = json, let data = json.data(using: .utf8),
              let paths = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return paths
    }

    // MARK: - Writes

    @discardableResult
    func insert(kind: ClipKind, text: String?, hash: String, app: String?, bundle: String?,
                created: Date, file: String?, paths: [String], rtf: Data?, imgType: String?) -> Int64? {
        let sql = """
            INSERT INTO items (kind, text, hash, app, bundle, created, pinned, file, paths, rtf, imgType)
            VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?);
            """
        guard let stmt = prepare(sql) else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(kind.rawValue))
        bindText(stmt, 2, text)
        bindText(stmt, 3, hash)
        bindText(stmt, 4, app)
        bindText(stmt, 5, bundle)
        sqlite3_bind_double(stmt, 6, created.timeIntervalSince1970)
        bindText(stmt, 7, file)
        bindText(stmt, 8, Database.encodePaths(paths))
        bindBlob(stmt, 9, rtf)
        bindText(stmt, 10, imgType)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            NSLog("CLIPSTACK insert failed: \(errorMessage)")
            return nil
        }
        return sqlite3_last_insert_rowid(db)
    }

    func idForHash(_ hash: String) -> Int64? {
        guard let stmt = prepare("SELECT id FROM items WHERE hash = ? ORDER BY created DESC LIMIT 1;") else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, hash)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return sqlite3_column_int64(stmt, 0)
        }
        return nil
    }

    /// Moves an existing item to the top (new timestamp) and refreshes its source app if known.
    func touch(id: Int64, created: Date, app: String?, bundle: String?) {
        guard let stmt = prepare("UPDATE items SET created = ?, app = COALESCE(?, app), bundle = COALESCE(?, bundle) WHERE id = ?;") else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, created.timeIntervalSince1970)
        bindText(stmt, 2, app)
        bindText(stmt, 3, bundle)
        sqlite3_bind_int64(stmt, 4, id)
        _ = sqlite3_step(stmt)
    }

    func setPinned(id: Int64, pinned: Bool) {
        guard let stmt = prepare("UPDATE items SET pinned = ? WHERE id = ?;") else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, pinned ? 1 : 0)
        sqlite3_bind_int64(stmt, 2, id)
        _ = sqlite3_step(stmt)
    }

    @discardableResult
    func delete(ids: [Int64]) -> Int {
        guard !ids.isEmpty else { return 0 }
        var removed = 0
        exec("BEGIN TRANSACTION;")
        var start = 0
        while start < ids.count {
            let end = min(start + 400, ids.count)
            let chunk = Array(ids[start..<end])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ",")
            if let stmt = prepare("DELETE FROM items WHERE id IN (\(placeholders));") {
                bind(stmt, chunk.map { Bind.int($0) })
                if sqlite3_step(stmt) == SQLITE_DONE {
                    removed += Int(sqlite3_changes(db))
                }
                sqlite3_finalize(stmt)
            }
            start = end
        }
        exec("COMMIT;")
        return removed
    }

    @discardableResult
    func clear(keepPinned: Bool) -> Int {
        let ok = exec(keepPinned ? "DELETE FROM items WHERE pinned = 0;" : "DELETE FROM items;")
        return ok ? Int(sqlite3_changes(db)) : 0
    }

    /// Deletes unpinned items created before `date`.
    @discardableResult
    func deleteUnpinned(olderThan date: Date) -> Int {
        guard let stmt = prepare("DELETE FROM items WHERE pinned = 0 AND created < ?;") else { return 0 }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, date.timeIntervalSince1970)
        return sqlite3_step(stmt) == SQLITE_DONE ? Int(sqlite3_changes(db)) : 0
    }

    /// Keeps the newest `keep` unpinned items and deletes the rest. Pinned items are never deleted.
    @discardableResult
    func trimUnpinned(keep: Int) -> Int {
        guard keep > 0 else { return 0 }
        let sql = """
            DELETE FROM items WHERE id IN (
                SELECT id FROM items WHERE pinned = 0
                ORDER BY created DESC, id DESC
                LIMIT -1 OFFSET ?
            );
            """
        guard let stmt = prepare(sql) else { return 0 }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(keep))
        return sqlite3_step(stmt) == SQLITE_DONE ? Int(sqlite3_changes(db)) : 0
    }

    // MARK: - Reads

    private func whereClause(filter: SidebarFilter, query: String) -> (String, [Bind]) {
        var conditions: [String] = []
        var binds: [Bind] = []
        switch filter {
        case .all: break
        case .pinned: conditions.append("pinned = 1")
        case .text: conditions.append("kind = \(ClipKind.text.rawValue)")
        case .links: conditions.append("kind = \(ClipKind.link.rawValue)")
        case .images: conditions.append("kind = \(ClipKind.image.rawValue)")
        case .files: conditions.append("kind = \(ClipKind.file.rawValue)")
        case .iphone:
            conditions.append("bundle = '\(UniversalClipboard.bundleID)'")
        case .recent:
            conditions.append("created >= ?")
            binds.append(.real(Date().addingTimeInterval(-86_400).timeIntervalSince1970))
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let escaped = trimmed
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_")
            let pattern = "%" + escaped + "%"
            conditions.append("(text LIKE ? ESCAPE '\\' OR app LIKE ? ESCAPE '\\')")
            binds.append(.text(pattern))
            binds.append(.text(pattern))
        }
        let sql = conditions.isEmpty ? "" : " WHERE " + conditions.joined(separator: " AND ")
        return (sql, binds)
    }

    func fetch(filter: SidebarFilter, query: String, limit: Int = 400) -> [ClipItem] {
        let (whereSQL, binds) = whereClause(filter: filter, query: query)
        let sql = """
            SELECT id, kind, substr(text, 1, 1500), app, bundle, created, pinned, file, paths, imgType, (rtf IS NOT NULL)
            FROM items\(whereSQL)
            ORDER BY created DESC, id DESC
            LIMIT ?;
            """
        guard let stmt = prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, binds + [.int(Int64(limit))])

        var result: [ClipItem] = []
        result.reserveCapacity(min(limit, 512))
        while sqlite3_step(stmt) == SQLITE_ROW {
            let kind = ClipKind(rawValue: Int(sqlite3_column_int(stmt, 1))) ?? .text
            let item = ClipItem(
                id: sqlite3_column_int64(stmt, 0),
                kind: kind,
                preview: columnText(stmt, 2) ?? "",
                app: columnText(stmt, 3),
                bundle: columnText(stmt, 4),
                created: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5)),
                pinned: sqlite3_column_int(stmt, 6) != 0,
                imageFile: columnText(stmt, 7),
                paths: Database.decodePaths(columnText(stmt, 8)),
                imageType: columnText(stmt, 9),
                hasRTF: sqlite3_column_int(stmt, 10) != 0
            )
            result.append(item)
        }
        return result
    }

    func count(filter: SidebarFilter, query: String) -> Int {
        let (whereSQL, binds) = whereClause(filter: filter, query: query)
        guard let stmt = prepare("SELECT COUNT(*) FROM items\(whereSQL);") else { return 0 }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, binds)
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    func countAll() -> Int {
        count(filter: .all, query: "")
    }

    func fullText(id: Int64) -> String? {
        guard let stmt = prepare("SELECT text FROM items WHERE id = ?;") else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        return sqlite3_step(stmt) == SQLITE_ROW ? columnText(stmt, 0) : nil
    }

    func rtf(id: Int64) -> Data? {
        guard let stmt = prepare("SELECT rtf FROM items WHERE id = ?;") else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        return sqlite3_step(stmt) == SQLITE_ROW ? columnData(stmt, 0) : nil
    }

    /// File names in images/ that are still referenced by at least one row.
    func referencedImageFiles() -> Set<String> {
        guard let stmt = prepare("SELECT DISTINCT file FROM items WHERE file IS NOT NULL;") else { return [] }
        defer { sqlite3_finalize(stmt) }
        var set = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let name = columnText(stmt, 0) { set.insert(name) }
        }
        return set
    }
}
