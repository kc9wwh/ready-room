import Foundation

let awayMissionTests: [(String, () throws -> Void)] = [
    ("testStoreRoundTrips", testStoreRoundTrips),
    ("testStoreMissingIsEmpty", testStoreMissingIsEmpty),
    ("testStoreCorruptMovesAside", testStoreCorruptMovesAside),
    ("testRestartInterruptsLive", testRestartInterruptsLive),
    ("testFolderSlug", testFolderSlug),
    ("testFolderCollision", testFolderCollision),
    ("testFolderEmptySlug", testFolderEmptySlug),
    ("testStatusCodes", testStatusCodes),
]

/// A fresh, empty directory per test, so tests never touch the real ~/.config.
func tempMissionStore() -> MissionStore {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("missions-tests-\(UUID().uuidString)", isDirectory: true)
    return MissionStore(url: dir.appendingPathComponent("missions.json"))
}

func sampleMission(_ id: String, _ status: AwayStatus, held: [String] = []) -> AwayMission {
    AwayMission(id: id, title: "Acme SSO feature request", description: "FR from Tuesday's Acme call",
                brief: "Draft the FR", folder: "/r/2026-12-05-acme", sessionID: "s-\(id)", status: status,
                started: at(2026, 12, 5, 9), finished: status.isLive ? nil : at(2026, 12, 5, 9, 20),
                result: status == .done ? MissionResult(summary: "FR drafted",
                                                        links: [MissionLink(label: "Create issue", target: "https://github.com/x")],
                                                        assumptions: ["No Gong snippet"]) : nil,
                error: status == .fault ? "boom" : nil, seen: false, reported: false, held: held)
}

func testStoreRoundTrips() throws {
    let store = tempMissionStore()
    let file = MissionFile(nextNumber: 3, missions: [sampleMission("M1", .done), sampleMission("M2", .running, held: ["also X"])])
    try store.save(file)
    check(store.load() == file, "round trip \(store.load())")
}

func testStoreMissingIsEmpty() {
    check(tempMissionStore().load() == .empty, "missing file isn't empty")
}

func testStoreCorruptMovesAside() throws {
    for bytes in ["{not json", ""] {
        let store = tempMissionStore()
        try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(bytes.utf8).write(to: store.url)
        check(store.load() == .empty, "corrupt '\(bytes)' didn't load empty")
        let bad = URL(fileURLWithPath: store.url.path + ".bad")
        check((try? Data(contentsOf: bad)) == Data(bytes.utf8), "'\(bytes)' not kept aside")
    }
}

func testRestartInterruptsLive() {
    let file = MissionFile(nextNumber: 7, missions: [
        sampleMission("M1", .queued), sampleMission("M2", .running, held: ["more"]), sampleMission("M3", .waiting),
        sampleMission("M4", .done), sampleMission("M5", .fault), sampleMission("M6", .ended),
    ])
    let after = MissionStore.restarted(file)
    check(after.missions.map(\.status) == [.interrupted, .interrupted, .interrupted, .done, .fault, .ended],
          "statuses \(after.missions.map(\.status))")
    check(after.missions[1].held == ["more"] && after.nextNumber == 7, "held or counter lost")
}

func testFolderSlug() {
    let path = MissionFolder.path(root: "/r", title: "Acme SSO: feature request!", on: at(2026, 12, 5), exists: { _ in false })
    check(path == "/r/2026-12-05-acme-sso-feature-request", "slug \(path)")
}

func testFolderCollision() {
    let first = "/r/2026-12-05-acme-sso-feature-request"
    let one = MissionFolder.path(root: "/r", title: "Acme SSO feature request", on: at(2026, 12, 5), exists: { $0 == first })
    check(one == first + "-2", "second \(one)")
    let two = MissionFolder.path(root: "/r", title: "Acme SSO feature request", on: at(2026, 12, 5),
                                 exists: { $0 == first || $0 == first + "-2" })
    check(two == first + "-3", "third \(two)")
}

func testFolderEmptySlug() {
    let path = MissionFolder.path(root: "/r", title: "!!!", on: at(2026, 12, 5), exists: { _ in false })
    check(path == "/r/2026-12-05-mission", "empty slug \(path)")
}

func testStatusCodes() {
    check(AwayStatus.allCases.map(\.code) == ["QUEUED", "ACT", "WAIT", "DONE", "FAULT", "ENDED", "INT"],
          "codes \(AwayStatus.allCases.map(\.code))")
}
