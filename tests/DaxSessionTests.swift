import Foundation

let daxSessionTests: [(String, () throws -> Void)] = [
    ("testNoSessionFile", testNoSessionFile),
    ("testSessionRoundTrip", testSessionRoundTrip),
    ("testDailySessionRollsOver", testDailySessionRollsOver),
    ("testSessionTiedToWorkdir", testSessionTiedToWorkdir),
    ("testClearAndCorruptSession", testClearAndCorruptSession),
]

/// A fresh, empty directory per test, so tests never touch the real ~/.config.
func tempSessionStore() -> DaxSessionStore {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dax-session-tests-\(UUID().uuidString)", isDirectory: true)
    return DaxSessionStore(url: dir.appendingPathComponent("dax-session.json"))
}

func testNoSessionFile() {
    let s = tempSessionStore()
    check(s.load() == nil, "loaded a session from nothing")
    check(s.current(now: at(2026, 12, 4), daily: true, workdir: "/w", calendar: chicago) == nil, "current without a file")
}

func testSessionRoundTrip() throws {
    let s = tempSessionStore()
    let session = DaxSession(id: "c4703acd-aba4-4878-9e7c-cc75d06e8349", started: at(2026, 12, 4, 9, 30), workdir: "/Users/you/repos/dax")
    try s.save(session)
    check(s.load() == session, "round trip: \(String(describing: s.load()))")
    check(s.current(now: at(2026, 12, 4, 17), daily: true, workdir: "/Users/you/repos/dax", calendar: chicago) == session.id, "same day not resumed")
    let text = try String(contentsOf: s.url, encoding: .utf8)
    check(text.contains("\"sessionId\"") && text.contains("\"workdir\""), "file keys: \(text)")
}

func testDailySessionRollsOver() throws {
    let s = tempSessionStore()
    try s.save(DaxSession(id: "yesterday", started: at(2026, 12, 3, 23, 50), workdir: "/w"))
    check(s.current(now: at(2026, 12, 4, 0, 10), daily: true, workdir: "/w", calendar: chicago) == nil, "yesterday's session resumed with newSessionDaily")
    check(s.current(now: at(2026, 12, 4, 0, 10), daily: false, workdir: "/w", calendar: chicago) == "yesterday", "long conversation not resumed")
}

func testSessionTiedToWorkdir() throws {
    let s = tempSessionStore()
    try s.save(DaxSession(id: "abc", started: at(2026, 12, 4, 9), workdir: "/Users/you/repos/dax"))
    // Claude Code keeps sessions per project folder; a session can't be resumed from another one.
    check(s.current(now: at(2026, 12, 4, 10), daily: false, workdir: "/Users/you/repos/other", calendar: chicago) == nil, "resumed in another folder")
}

func testClearAndCorruptSession() throws {
    let s = tempSessionStore()
    try s.save(DaxSession(id: "abc", started: at(2026, 12, 4, 9), workdir: "/w"))
    s.clear()
    check(s.load() == nil, "clear left the session")
    check(!FileManager.default.fileExists(atPath: s.url.path), "clear left the file")
    s.clear() // nothing to clear is fine

    try FileManager.default.createDirectory(at: s.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{ not json".utf8).write(to: s.url)
    check(s.load() == nil, "corrupt file read as a session")
    try Data(#"{"sessionId":"","started":"2026-12-04T15:00:00Z","workdir":"/w"}"#.utf8).write(to: s.url)
    check(s.load() == nil, "blank session id read as a session")
}
