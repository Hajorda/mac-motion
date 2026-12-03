import Foundation
import SQLite3

public struct Segment: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let state: MotionState
    public let start: Double
    public let end: Double
    public var duration: Double { end - start }
}

public struct Recording: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let label: String
    public let start: Double
    public let end: Double?
    public let samples: Int
}

/// SQLite storage. Not thread safe: use it from one queue.
public final class Store {
    private var db: OpaquePointer?
    private let path: String
    private var statements: [String: OpaquePointer] = [:]
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init?(path: String) {
        self.path = path
        if path != ":memory:" {
            try? FileManager.default.createDirectory(
                atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        }
        guard sqlite3_open(path, &db) == SQLITE_OK else { sqlite3_close(db); return nil }
        sqlite3_exec(db, """
            PRAGMA journal_mode = WAL;
            CREATE TABLE IF NOT EXISTS segments(id INTEGER PRIMARY KEY, state TEXT, start REAL, end REAL);
            CREATE TABLE IF NOT EXISTS sessions(id INTEGER PRIMARY KEY, label TEXT, start REAL, end REAL);
            CREATE TABLE IF NOT EXISTS samples(session INTEGER, t REAL, ax REAL, ay REAL, az REAL,
                                               gx REAL, gy REAL, gz REAL);
            CREATE INDEX IF NOT EXISTS samples_session ON samples(session);
            CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value REAL);
            UPDATE sessions SET end = COALESCE(
                (SELECT MAX(t) FROM samples WHERE session = sessions.id), start) WHERE end IS NULL;
            """, nil, nil, nil)
    }

    deinit {
        statements.values.forEach { sqlite3_finalize($0) }
        sqlite3_close(db)
    }

    public func begin() { sqlite3_exec(db, "BEGIN", nil, nil, nil) }
    public func commit() { sqlite3_exec(db, "COMMIT", nil, nil, nil) }

    public func addSegment(_ state: MotionState, at t: Double) -> Int64 {
        run("INSERT INTO segments(state, start, end) VALUES(?,?,?)", state.rawValue, t, t)
        return sqlite3_last_insert_rowid(db)
    }

    public func extendSegment(_ id: Int64, to t: Double) {
        run("UPDATE segments SET end = ? WHERE id = ?", t, id)
    }

    /// Segments that overlap the time after `from`, clipped to start there.
    public func segments(since from: Double) -> [Segment] {
        query("SELECT id, state, MAX(start, ?), end FROM segments WHERE end > ? ORDER BY start", from, from) {
            Segment(id: sqlite3_column_int64($0, 0), state: MotionState(rawValue: text($0, 1)) ?? .still,
                    start: sqlite3_column_double($0, 2), end: sqlite3_column_double($0, 3))
        }
    }

    public func startRecording(label: String, at t: Double) -> Int64 {
        run("INSERT INTO sessions(label, start) VALUES(?,?)", label, t)
        return sqlite3_last_insert_rowid(db)
    }

    public func stopRecording(_ id: Int64, at t: Double) {
        run("UPDATE sessions SET end = ? WHERE id = ?", t, id)
    }

    public func add(_ s: Sample, to recording: Int64) {
        run("INSERT INTO samples VALUES(?,?,?,?,?,?,?,?)", recording, s.t, s.ax, s.ay, s.az, s.gx, s.gy, s.gz)
    }

    public func recordings() -> [Recording] {
        query("""
            SELECT id, label, start, end, (SELECT COUNT(*) FROM samples WHERE session = sessions.id)
            FROM sessions ORDER BY id DESC LIMIT 100
            """) {
            Recording(id: sqlite3_column_int64($0, 0), label: text($0, 1), start: sqlite3_column_double($0, 2),
                      end: sqlite3_column_type($0, 3) == SQLITE_NULL ? nil : sqlite3_column_double($0, 3),
                      samples: Int(sqlite3_column_int64($0, 4)))
        }
    }

    /// Samples of one recording.
    public func samples(of id: Int64, limit: Int) -> [Sample] {
        query("SELECT t, ax, ay, az, gx, gy, gz FROM samples WHERE session = ? ORDER BY t LIMIT ?",
                     id, Int64(limit)) { row in
            let v = (0..<7).map { sqlite3_column_double(row, Int32($0)) }
            return Sample(t: v[0], ax: v[1], ay: v[2], az: v[3], gx: v[4], gy: v[5], gz: v[6])
        }
    }

    public func deleteRecording(_ id: Int64) {
        run("DELETE FROM samples WHERE session = ?", id)
        run("DELETE FROM sessions WHERE id = ?", id)
    }

    public func csv(recording id: Int64) -> String {
        let rows = query("SELECT t, ax, ay, az, gx, gy, gz FROM samples WHERE session = ? ORDER BY t", id) { row in
            (0..<7).map { String(sqlite3_column_double(row, Int32($0))) }.joined(separator: ",")
        }
        return (["time,ax_g,ay_g,az_g,gx_dps,gy_dps,gz_dps"] + rows).joined(separator: "\n") + "\n"
    }

    public func segmentsCSV() -> String {
        let rows = segments(since: 0).map { "\($0.state.rawValue),\($0.start),\($0.end)" }
        return (["state,start,end"] + rows).joined(separator: "\n") + "\n"
    }

    /// Bytes used on disk, including the write-ahead log.
    public func diskUsage() -> Int64 {
        ["", "-wal"].reduce(0) { total, suffix in
            let attributes = try? FileManager.default.attributesOfItem(atPath: path + suffix)
            return total + ((attributes?[.size] as? Int64) ?? 0)
        }
    }

    public func countSegments(endingBefore t: Double) -> Int {
        query("SELECT COUNT(*) FROM segments WHERE end < ?", t) { Int(sqlite3_column_int64($0, 0)) }.first ?? 0
    }

    public func deleteSegments(endingBefore t: Double) {
        run("DELETE FROM segments WHERE end < ?", t)
    }

    /// Deletes every recording except the one still being written.
    public func deleteRecordings(keeping active: Int64?) {
        run("DELETE FROM samples WHERE session != ?", active ?? -1)
        run("DELETE FROM sessions WHERE id != ?", active ?? -1)
    }

    /// Returns freed space to the disk. Must not be called inside a transaction.
    public func compact() {
        sqlite3_exec(db, "VACUUM; PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
    }

    public func setting(_ key: String) -> Double? {
        query("SELECT value FROM settings WHERE key = ?", key) { sqlite3_column_double($0, 0) }.first
    }

    public func set(_ key: String, _ value: Double) {
        run("INSERT OR REPLACE INTO settings VALUES(?,?)", key, value)
    }

    private func prepare(_ sql: String, _ values: [Any]) -> OpaquePointer? {
        if statements[sql] == nil {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
            statements[sql] = statement
        }
        let statement = statements[sql]
        sqlite3_reset(statement)
        for (index, value) in values.enumerated() {
            let i = Int32(index + 1)
            switch value {
            case let v as Double: sqlite3_bind_double(statement, i, v)
            case let v as Int64: sqlite3_bind_int64(statement, i, v)
            case let v as String: sqlite3_bind_text(statement, i, v, -1, Self.transient)
            default: sqlite3_bind_null(statement, i)
            }
        }
        return statement
    }

    private func run(_ sql: String, _ values: Any...) {
        guard let statement = prepare(sql, values) else { return }
        sqlite3_step(statement)
        sqlite3_reset(statement)
    }

    private func query<T>(_ sql: String, _ values: Any..., row: (OpaquePointer) -> T) -> [T] {
        guard let statement = prepare(sql, values) else { return [] }
        var result: [T] = []
        while sqlite3_step(statement) == SQLITE_ROW { result.append(row(statement)) }
        sqlite3_reset(statement)
        return result
    }

    private func text(_ statement: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
    }
}
