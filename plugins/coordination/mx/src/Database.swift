import Foundation
import SQLite3

/// The folder and file the shared state lives in, readable by this user only.
enum PrivateState {
    private static let fileName = "coordination.sqlite"

    static func prepareFile() throws -> String {
        let folder = try prepareFolder()
        let path = folder + "/" + fileName
        let file = open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw CoordinationError("Can't open \(path): \(String(cString: strerror(errno)))") }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(), info.st_nlink == 1,
              fchmod(file, 0o600) == 0
        else { throw CoordinationError("\(path) isn't a private file of yours. Move it away and try again.") }
        return path
    }

    /// `MX_COORD_HOME` names another folder. One that others can open is refused rather than made
    /// private, because it may be there for them, unless this state is all it holds.
    private static func prepareFolder() throws -> String {
        let chosen = ProcessInfo.processInfo.environment["MX_COORD_HOME"] ?? ""
        var path = chosen.isEmpty ? NSHomeDirectory() + "/.local/state/mx" : chosen
        guard path.hasPrefix("/") else { throw CoordinationError("MX_COORD_HOME has to be an absolute path.") }
        // With a "/" at the end, a link would be followed.
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Private from its first moment, or a session starting alongside this one would refuse it.
        guard mkdir(path, 0o700) == 0 || errno == EEXIST else { throw CoordinationError("Can't make \(path): \(String(cString: strerror(errno)))") }
        let folder = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard folder >= 0 else { throw CoordinationError("\(path) isn't a folder.") }
        defer { close(folder) }
        var info = stat()
        guard fstat(folder, &info) == 0, info.st_uid == geteuid(), let found = Workspace.truePath(path) else {
            throw CoordinationError("\(path) isn't a private folder of yours.")
        }
        if info.st_mode & 0o077 != 0 {
            guard chosen.isEmpty || holdsOnlyState(found) else {
                throw CoordinationError("Other users can open \(path). Point MX_COORD_HOME at a folder that doesn't exist yet, or make this one private with chmod 700.")
            }
            guard fchmod(folder, 0o700) == 0 else { throw CoordinationError("Can't make \(path) private: \(String(cString: strerror(errno)))") }
        }
        return found
    }

    private static func holdsOnlyState(_ folder: String) -> Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder), names.contains(fileName) else { return false }
        return names.allSatisfy { name in
            var info = stat()
            return ["", "-journal", "-wal", "-shm"].contains { name == fileName + $0 }
                && lstat(folder + "/" + name, &info) == 0 && info.st_mode & S_IFMT == S_IFREG && info.st_uid == geteuid()
        }
    }
}

enum SQLValue {
    case text(String), number(Double), integer(Int), null
}

/// The little of SQLite the board needs. Values are always bound, never written into the SQL.
final class Database {
    private var handle: OpaquePointer?
    private static let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(path: String, busyMillis: Int32) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOFOLLOW | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK else {
            let error = failure()
            sqlite3_close_v2(handle)
            handle = nil
            throw error
        }
        sqlite3_busy_timeout(handle, busyMillis)
        try run("PRAGMA trusted_schema = OFF")
        try run("PRAGMA secure_delete = ON")
    }

    deinit { sqlite3_close_v2(handle) }

    @discardableResult
    func run(_ sql: String, _ values: [SQLValue] = []) throws -> Int {
        try query(sql, values) { _ in }
        return Int(sqlite3_changes(handle))
    }

    @discardableResult
    func query<Value>(_ sql: String, _ values: [SQLValue] = [], _ read: (Row) -> Value) throws -> [Value] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        for (offset, value) in values.enumerated() {
            guard bind(value, at: Int32(offset + 1), in: statement) == SQLITE_OK else { throw failure() }
        }
        var rows: [Value] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(read(Row(statement: statement)))
            case SQLITE_DONE: return rows
            default: throw failure()
            }
        }
    }

    /// Takes the write lock up front, so two sessions writing at once wait instead of failing halfway.
    func transaction<Value>(_ body: () throws -> Value) throws -> Value {
        try run("BEGIN IMMEDIATE")
        do {
            let value = try body()
            try run("COMMIT")
            return value
        } catch {
            _ = try? run("ROLLBACK")
            throw error
        }
    }

    private func bind(_ value: SQLValue, at index: Int32, in statement: OpaquePointer?) -> Int32 {
        switch value {
        case .text(let text): return sqlite3_bind_text(statement, index, text, Int32(text.utf8.count), Self.copied)
        case .number(let number): return sqlite3_bind_double(statement, index, number)
        case .integer(let integer): return sqlite3_bind_int64(statement, index, Int64(integer))
        case .null: return sqlite3_bind_null(statement, index)
        }
    }

    private func failure() -> CoordinationError {
        switch sqlite3_errcode(handle) {
        case SQLITE_BUSY: return CoordinationError("Other sessions are writing right now. Try again.")
        case SQLITE_CORRUPT, SQLITE_NOTADB:
            return CoordinationError("The shared state file is damaged. Delete coordination.sqlite in its folder to start again.")
        default: return CoordinationError("Shared state: \(String(cString: sqlite3_errmsg(handle)))")
        }
    }

    struct Row {
        fileprivate let statement: OpaquePointer?
        func text(_ column: Int32) -> String { sqlite3_column_text(statement, column).map { String(cString: $0) } ?? "" }
        func number(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
        func integer(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }
    }
}
