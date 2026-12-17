import Foundation
import SQLite3

/// Short, read-only reads of T3 Code's local SQLite state. In WAL mode these don't block T3's
/// writer; keep each connection short-lived so checkpointing never waits on Ready Room.
enum T3CodeSQLiteReader {
    private static let busyTimeoutMs: Int32 = 1_000

    private static let pendingRequestsSQL = """
    SELECT CASE WHEN EXISTS (
      SELECT 1
      FROM orchestration_v2_projection_runtime_requests request
      JOIN orchestration_v2_projection_threads thread ON thread.thread_id = request.thread_id
      WHERE request.status = 'pending'
        AND thread.archived_at IS NULL
        AND thread.deleted_at IS NULL
    ) THEN 1 ELSE 0 END;
    """

    private static let latestRunsSQL = """
    SELECT thread.thread_id, run.run_id, run.status, thread.payload_json
    FROM orchestration_v2_projection_threads thread
    JOIN orchestration_v2_projection_runs run ON run.thread_id = thread.thread_id
    WHERE thread.archived_at IS NULL
      AND thread.deleted_at IS NULL
      AND run.ordinal = (
        SELECT MAX(other.ordinal)
        FROM orchestration_v2_projection_runs other
        WHERE other.thread_id = thread.thread_id
      );
    """

    static func readSnapshot(atPath path: String) -> T3CodeSnapshot? {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db = handle else {
            if let handle { sqlite3_close(handle) }
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, busyTimeoutMs)
        guard let pending = readPendingRequests(db), let runs = readLatestRuns(db) else { return nil }
        return T3CodeSnapshot(hasPendingRequest: pending, latestRuns: runs)
    }

    private static func readPendingRequests(_ db: OpaquePointer) -> Bool? {
        guard let stmt = prepare(db, pendingRequestsSQL) else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return sqlite3_column_int(stmt, 0) != 0
    }

    private static func readLatestRuns(_ db: OpaquePointer) -> [T3CodeRun]? {
        guard let stmt = prepare(db, latestRunsSQL) else { return nil }
        defer { sqlite3_finalize(stmt) }
        var runs: [T3CodeRun] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { return nil }
            guard let threadID = text(stmt, 0), let runID = text(stmt, 1), let status = text(stmt, 2) else {
                return nil
            }
            if isSubagent(payload: text(stmt, 3)) { continue }
            runs.append(T3CodeRun(threadID: threadID, runID: runID, status: status))
        }
        return runs
    }

    private static func prepare(_ db: OpaquePointer, _ sql: String) -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        return stmt
    }

    private static func text(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard let raw = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: raw)
    }

    /// T3's sidebar hides subagent threads; their work is reported by the parent thread.
    private static func isSubagent(payload: String?) -> Bool {
        guard let payload, let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        if (object["relationshipToParent"] as? String) == "subagent" { return true }
        if let lineage = object["lineage"] as? [String: Any],
           (lineage["relationshipToParent"] as? String) == "subagent" { return true }
        return false
    }
}
