import Foundation
import SQLite3

public enum SQLiteError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case execFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "SQLite open error: \(msg)"
        case .prepareFailed(let msg): return "SQLite prepare error: \(msg)"
        case .stepFailed(let msg): return "SQLite step error: \(msg)"
        case .execFailed(let msg): return "SQLite exec error: \(msg)"
        }
    }
}

public enum SQLiteValue: Sendable {
    case null
    case int(Int64)
    case double(Double)
    case text(String)
    case data(Data)
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class SQLiteHandle: @unchecked Sendable {
    let pointer: OpaquePointer

    init(pointer: OpaquePointer) {
        self.pointer = pointer
    }

    deinit {
        sqlite3_close(pointer)
    }
}

public actor SQLiteDatabase {
    private let handle: SQLiteHandle
    private var db: OpaquePointer { handle.pointer }

    public init(url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var rawHandle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(url.path, &rawHandle, flags, nil)
        guard rc == SQLITE_OK, let opened = rawHandle else {
            let msg = rawHandle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            if let rawHandle { sqlite3_close(rawHandle) }
            throw SQLiteError.openFailed(msg)
        }
        self.handle = SQLiteHandle(pointer: opened)
        try Self.execRaw(db: opened, sql: "PRAGMA journal_mode = WAL;")
        try Self.execRaw(db: opened, sql: "PRAGMA foreign_keys = ON;")
        try Self.execRaw(db: opened, sql: "PRAGMA busy_timeout = 5000;")
    }

    public func execute(_ sql: String) throws {
        try Self.execRaw(db: db, sql: sql)
    }

    private nonisolated static func execRaw(db: OpaquePointer, sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
            if let errMsg { sqlite3_free(errMsg) }
            throw SQLiteError.execFailed(msg)
        }
    }

    public func run(_ sql: String, parameters: [SQLiteValue] = []) throws {
        let stmt = try prepare(sql, parameters: parameters)
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw SQLiteError.stepFailed(lastErrorMessage())
        }
    }

    public func query<T: Sendable>(
        _ sql: String,
        parameters: [SQLiteValue] = [],
        mapper: @Sendable (OpaquePointer) throws -> T
    ) throws -> [T] {
        let stmt = try prepare(sql, parameters: parameters)
        defer { sqlite3_finalize(stmt) }
        var results: [T] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                results.append(try mapper(stmt))
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteError.stepFailed(lastErrorMessage())
            }
        }
        return results
    }

    private func prepare(_ sql: String, parameters: [SQLiteValue]) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let prepared = stmt else {
            throw SQLiteError.prepareFailed(lastErrorMessage())
        }
        for (index, value) in parameters.enumerated() {
            let col = Int32(index + 1)
            switch value {
            case .null:
                sqlite3_bind_null(prepared, col)
            case .int(let v):
                sqlite3_bind_int64(prepared, col, v)
            case .double(let v):
                sqlite3_bind_double(prepared, col, v)
            case .text(let s):
                sqlite3_bind_text(prepared, col, s, -1, sqliteTransient)
            case .data(let d):
                _ = d.withUnsafeBytes { bytes in
                    sqlite3_bind_blob(prepared, col, bytes.baseAddress, Int32(d.count), sqliteTransient)
                }
            }
        }
        return prepared
    }

    private func lastErrorMessage() -> String {
        String(cString: sqlite3_errmsg(db))
    }
}

public enum SQLiteColumn {
    public static func text(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: cStr)
    }

    public static func int(_ stmt: OpaquePointer, _ index: Int32) -> Int? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int64(stmt, index))
    }

    public static func double(_ stmt: OpaquePointer, _ index: Int32) -> Double? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, index)
    }

    public static func columnCount(_ stmt: OpaquePointer) -> Int32 {
        sqlite3_column_count(stmt)
    }
}
