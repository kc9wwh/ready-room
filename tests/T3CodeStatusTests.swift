import Foundation
import SQLite3

let t3CodeStatusTests: [(String, () throws -> Void)] = [
    ("testT3CodeStateRolesAndPulses", testT3CodeStateRolesAndPulses),
    ("testT3CodeTrackerBaselineAndAcknowledgement", testT3CodeTrackerBaselineAndAcknowledgement),
    ("testT3CodeTrackerPrioritizesApprovalThenFaultThenDone", testT3CodeTrackerPrioritizesApprovalThenFaultThenDone),
    ("testT3CodeTrackerPersistsAcknowledgement", testT3CodeTrackerPersistsAcknowledgement),
    ("testT3CodeSQLiteReaderReadsPendingAndLatestRuns", testT3CodeSQLiteReaderReadsPendingAndLatestRuns),
    ("testT3CodeSQLiteReaderHandlesMissingOrBrokenDatabase", testT3CodeSQLiteReaderHandlesMissingOrBrokenDatabase),
]

private typealias C = CommsSidePanelChrome

func testT3CodeStateRolesAndPulses() {
    check(C.t3CodeRole(.notRunning) == "pillAllDay", C.t3CodeRole(.notRunning))
    check(C.t3CodeRole(.running) == "pillNext", C.t3CodeRole(.running))
    check(C.t3CodeRole(.approval) == "accent", C.t3CodeRole(.approval))
    check(C.t3CodeRole(.fault) == "alert", C.t3CodeRole(.fault))
    check(C.t3CodeRole(.done) == "ok", C.t3CodeRole(.done))
    check(C.t3CodePulses(.approval) && C.t3CodePulses(.fault), "approval and fault blink")
    check(!C.t3CodePulses(.notRunning) && !C.t3CodePulses(.running) && !C.t3CodePulses(.done),
          "idle, running and done stay steady")
}

private func t3Defaults() -> (defaults: UserDefaults, suite: String) {
    let suite = "ready-room.t3.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (defaults, suite)
}

private func clearT3Defaults(_ pair: (defaults: UserDefaults, suite: String)) {
    pair.defaults.removePersistentDomain(forName: pair.suite)
}

private func t3Snapshot(_ runs: [(String, String, String)], pending: Bool = false) -> T3CodeSnapshot {
    T3CodeSnapshot(hasPendingRequest: pending,
                   latestRuns: runs.map { T3CodeRun(threadID: $0.0, runID: $0.1, status: $0.2) })
}

func testT3CodeTrackerBaselineAndAcknowledgement() {
    let defaults = t3Defaults()
    defer { clearT3Defaults(defaults) }
    let tracker = T3CodeStatusTracker(store: T3CodeAcknowledgementStore(defaults: defaults.defaults, keyPrefix: "baseline"))

    let old = t3Snapshot([("a", "r1", "completed"), ("b", "r2", "failed")])
    check(tracker.update(appRunning: false, snapshot: old) == .notRunning, "not running")
    check(tracker.update(appRunning: true, snapshot: old) == .running, "existing history is seeded, not announced")

    let done = t3Snapshot([("a", "r1", "completed"), ("b", "r2", "failed"), ("c", "r3", "completed")])
    check(tracker.update(appRunning: true, snapshot: done) == .done, "a new completion turns the pill green")
    check(tracker.acknowledge() == .running, "clicking clears green")
    check(tracker.update(appRunning: true, snapshot: done) == .running, "the same completion stays cleared")

    let doneAgain = t3Snapshot([("a", "r1", "completed"), ("b", "r2", "failed"), ("c", "r4", "completed")])
    check(tracker.update(appRunning: true, snapshot: doneAgain) == .done, "a newer completion turns it green again")
}

func testT3CodeTrackerPrioritizesApprovalThenFaultThenDone() {
    let defaults = t3Defaults()
    defer { clearT3Defaults(defaults) }
    let tracker = T3CodeStatusTracker(store: T3CodeAcknowledgementStore(defaults: defaults.defaults, keyPrefix: "priority"))

    let base = t3Snapshot([("a", "r1", "completed")])
    _ = tracker.update(appRunning: true, snapshot: base)

    let done = t3Snapshot([("a", "r1", "completed"), ("b", "r2", "completed")])
    check(tracker.update(appRunning: true, snapshot: done) == .done, "done first")
    let faultAndDone = t3Snapshot([("a", "r1", "completed"), ("b", "r2", "completed"), ("c", "r3", "failed")])
    check(tracker.update(appRunning: true, snapshot: faultAndDone) == .fault, "fault beats done")
    let pending = t3Snapshot([("a", "r1", "completed"), ("b", "r2", "completed"), ("c", "r3", "failed")], pending: true)
    check(tracker.update(appRunning: true, snapshot: pending) == .approval, "approval beats fault")
    let resolved = t3Snapshot([("a", "r1", "completed"), ("b", "r2", "completed"), ("c", "r3", "failed")])
    check(tracker.update(appRunning: true, snapshot: resolved) == .fault, "fault returns once approval resolves")
    check(tracker.update(appRunning: true, snapshot: pending) == .approval, "approval returns")
    check(tracker.acknowledge() == .approval, "clicking never clears an approval")
    check(tracker.update(appRunning: true, snapshot: resolved) == .running, "the click cleared the underlying fault too")
}

func testT3CodeTrackerPersistsAcknowledgement() {
    let defaults = t3Defaults()
    defer { clearT3Defaults(defaults) }
    let first = T3CodeStatusTracker(store: T3CodeAcknowledgementStore(defaults: defaults.defaults, keyPrefix: "persist"))
    let baseline = t3Snapshot([("a", "r1", "completed")])
    _ = first.update(appRunning: true, snapshot: baseline)
    let done = t3Snapshot([("a", "r1", "completed"), ("b", "r2", "completed")])
    check(first.update(appRunning: true, snapshot: done) == .done, "fresh completion")
    _ = first.acknowledge()

    let second = T3CodeStatusTracker(store: T3CodeAcknowledgementStore(defaults: defaults.defaults, keyPrefix: "persist"))
    check(second.update(appRunning: true, snapshot: done) == .running, "acknowledgement survives a restart")
    let newer = t3Snapshot([("a", "r1", "completed"), ("b", "r3", "completed")])
    check(second.update(appRunning: true, snapshot: newer) == .done, "a new run after restart is still announced")
}

func testT3CodeSQLiteReaderReadsPendingAndLatestRuns() throws {
    let fixture = try T3SQLiteFixture()
    defer { fixture.close() }
    try fixture.addThread("t1")
    try fixture.addThread("t2")
    try fixture.addThread("archived", archived: true)
    try fixture.addThread("deleted", deleted: true)
    try fixture.addThread("subagent", payload: #"{"lineage":{"relationshipToParent":"subagent"}}"#)
    try fixture.addThread("t3")

    try fixture.addRun("t1", "r1", ordinal: 1, status: "completed")
    try fixture.addRun("t1", "r1b", ordinal: 2, status: "failed")
    try fixture.addRun("t2", "r2", ordinal: 1, status: "completed")
    try fixture.addRun("archived", "ra", ordinal: 1, status: "completed")
    try fixture.addRun("deleted", "rd", ordinal: 1, status: "completed")
    try fixture.addRun("subagent", "rs", ordinal: 1, status: "completed")

    try fixture.addRequest("archived", "q1", status: "pending")
    var snap = T3CodeSQLiteReader.readSnapshot(atPath: fixture.path)
    check(snap != nil, "a valid database reads")
    check(snap?.hasPendingRequest == false, "an archived thread's pending request is ignored")
    check(snap?.latestRuns == [
        T3CodeRun(threadID: "t1", runID: "r1b", status: "failed"),
        T3CodeRun(threadID: "t2", runID: "r2", status: "completed"),
    ], "latest runs: \(String(describing: snap?.latestRuns))")

    try fixture.addRequest("t2", "q2", status: "pending")
    snap = T3CodeSQLiteReader.readSnapshot(atPath: fixture.path)
    check(snap?.hasPendingRequest == true, "a pending request in an active thread is seen")

    try fixture.exec("UPDATE orchestration_v2_projection_runtime_requests SET status = 'resolved' WHERE runtime_request_id = 'q2';")
    snap = T3CodeSQLiteReader.readSnapshot(atPath: fixture.path)
    check(snap?.hasPendingRequest == false, "a resolved request clears")
}

func testT3CodeSQLiteReaderHandlesMissingOrBrokenDatabase() throws {
    check(T3CodeSQLiteReader.readSnapshot(atPath: "/tmp/ready-room-no-such-t3-db-\(UUID().uuidString).sqlite") == nil,
          "missing database is safe")
    let broken = NSTemporaryDirectory() + "/ready-room-broken-t3-\(UUID().uuidString).sqlite"
    try Data("not a sqlite database".utf8).write(to: URL(fileURLWithPath: broken))
    defer { try? FileManager.default.removeItem(atPath: broken) }
    check(T3CodeSQLiteReader.readSnapshot(atPath: broken) == nil, "broken database is safe")
}

// MARK: - T3 SQLite fixture

private struct T3FixtureError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

private final class T3SQLiteFixture {
    let path: String
    private var db: OpaquePointer?

    init() throws {
        path = NSTemporaryDirectory() + "/ready-room-t3-fixture-\(UUID().uuidString).sqlite"
        var handle: OpaquePointer?
        let rc = sqlite3_open(path, &handle)
        guard rc == SQLITE_OK, let handle else {
            if let handle { sqlite3_close(handle) }
            throw T3FixtureError(message: "could not open fixture: \(rc)")
        }
        db = handle
        try exec("""
        PRAGMA journal_mode = WAL;
        CREATE TABLE orchestration_v2_projection_threads (
          thread_id TEXT PRIMARY KEY, project_id TEXT NOT NULL, title TEXT NOT NULL,
          default_provider TEXT NOT NULL, runtime_mode TEXT NOT NULL, interaction_mode TEXT NOT NULL,
          active_provider_thread_id TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
          archived_at TEXT, deleted_at TEXT, payload_json TEXT NOT NULL
        );
        CREATE TABLE orchestration_v2_projection_runs (
          run_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL, ordinal INTEGER NOT NULL,
          provider TEXT NOT NULL, provider_thread_id TEXT, status TEXT NOT NULL,
          requested_at TEXT NOT NULL, completed_at TEXT, payload_json TEXT NOT NULL
        );
        CREATE TABLE orchestration_v2_projection_runtime_requests (
          runtime_request_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL, node_id TEXT NOT NULL,
          provider_turn_id TEXT, kind TEXT NOT NULL, status TEXT NOT NULL,
          created_at TEXT NOT NULL, resolved_at TEXT, payload_json TEXT NOT NULL
        );
        """)
    }

    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &err)
        guard rc == SQLITE_OK else {
            let message = err.map { String(cString: $0) } ?? "sqlite error \(rc)"
            sqlite3_free(err)
            throw T3FixtureError(message: message)
        }
    }

    func addThread(_ id: String, archived: Bool = false, deleted: Bool = false, payload: String = "{}") throws {
        let archivedAt = archived ? "'2026-01-02T00:00:00.000Z'" : "NULL"
        let deletedAt = deleted ? "'2026-01-02T00:00:00.000Z'" : "NULL"
        try exec("""
        INSERT INTO orchestration_v2_projection_threads
          (thread_id, project_id, title, default_provider, runtime_mode, interaction_mode,
           active_provider_thread_id, created_at, updated_at, archived_at, deleted_at, payload_json)
        VALUES ('\(id)', 'p', 'title', 'opencode', 'full-access', 'default', NULL,
                '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z', \(archivedAt), \(deletedAt), '\(payload)');
        """)
    }

    func addRun(_ threadID: String, _ runID: String, ordinal: Int, status: String) throws {
        try exec("""
        INSERT INTO orchestration_v2_projection_runs
          (run_id, thread_id, ordinal, provider, provider_thread_id, status, requested_at, completed_at, payload_json)
        VALUES ('\(runID)', '\(threadID)', \(ordinal), 'opencode', NULL, '\(status)',
                '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:01.000Z', '{}');
        """)
    }

    func addRequest(_ threadID: String, _ requestID: String, status: String) throws {
        try exec("""
        INSERT INTO orchestration_v2_projection_runtime_requests
          (runtime_request_id, thread_id, node_id, provider_turn_id, kind, status, created_at, resolved_at, payload_json)
        VALUES ('\(requestID)', '\(threadID)', 'n', NULL, 'command', '\(status)',
                '2026-01-01T00:00:00.000Z', NULL, '{}');
        """)
    }

    func close() {
        sqlite3_close(db)
        db = nil
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: path + suffix)
        }
    }

    deinit { close() }
}
