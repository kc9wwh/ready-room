import Foundation

let awayMissionTests: [(String, () throws -> Void)] = [
    ("testStoreRoundTrips", testStoreRoundTrips),
    ("testCardRanks", testCardRanks),
    ("testDoneCardShowsSummary", testDoneCardShowsSummary),
    ("testLinkShortLabel", testLinkShortLabel),
    ("testOldMissionFileLoads", testOldMissionFileLoads),
    ("testNewFieldsRoundTrip", testNewFieldsRoundTrip),
    ("testFlagsLeftIgnoresStaleTicks", testFlagsLeftIgnoresStaleTicks),
    ("testDebriefKeepsLastTwenty", testDebriefKeepsLastTwenty),
    ("testBlockInReply", testBlockInReply),
    ("testCardFitKeepsCardsThatWantJosh", testCardFitKeepsCardsThatWantJosh),
    ("testCardFitNewestWhenRanksTie", testCardFitNewestWhenRanksTie),
    ("testStoreMissingIsEmpty", testStoreMissingIsEmpty),
    ("testStoreCorruptMovesAside", testStoreCorruptMovesAside),
    ("testRestartInterruptsLive", testRestartInterruptsLive),
    ("testFolderSlug", testFolderSlug),
    ("testFolderCollision", testFolderCollision),
    ("testFolderEmptySlug", testFolderEmptySlug),
    ("testStardate", testStardate),
    ("testBriefFile", testBriefFile),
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
    let path = MissionFolder.path(root: "/r", title: "Acme SSO: feature request!", on: at(2026, 12, 5), calendar: chicago,
                                  exists: { _ in false })
    check(path == "/r/2026/12/05/acme-sso-feature-request", "slug \(path)")
}

func testFolderCollision() {
    let first = "/r/2026/12/05/acme-sso-feature-request"
    let one = MissionFolder.path(root: "/r", title: "Acme SSO feature request", on: at(2026, 12, 5), calendar: chicago,
                                 exists: { $0 == first })
    check(one == first + "-2", "second \(one)")
    let two = MissionFolder.path(root: "/r", title: "Acme SSO feature request", on: at(2026, 12, 5), calendar: chicago,
                                 exists: { $0 == first || $0 == first + "-2" })
    check(two == first + "-3", "third \(two)")
}

func testFolderEmptySlug() {
    let path = MissionFolder.path(root: "/r", title: "!!!", on: at(2026, 12, 5), calendar: chicago, exists: { _ in false })
    check(path == "/r/2026/12/05/mission", "empty slug \(path)")
}

/// TNG-era stardates carried on past the show: 41000 opened 1987, 1000 to a year, the day a fraction of that.
/// April 2026 read 80290 on the fan calculators, so December 7, 2026 is 80931.5.
func testStardate() {
    check(Stardate.string(on: at(1987, 1, 1), calendar: chicago) == "41000.0",
          "1987 opened \(Stardate.string(on: at(1987, 1, 1), calendar: chicago))")
    check(Stardate.string(on: at(2026, 12, 7), calendar: chicago) == "80931.5",
          "Dec 7 2026 \(Stardate.string(on: at(2026, 12, 7), calendar: chicago))")
    check(Stardate.string(on: at(2024, 2, 29), calendar: chicago) == "78161.2",
          "leap day \(Stardate.string(on: at(2024, 2, 29), calendar: chicago))")
}

/// What a team writes for Josh lands in its day folder, named by stardate, commander and a short description.
func testBriefFile() {
    let file = MissionFolder.briefFile(root: "/missions", title: "Shopify prep (meeting skill), Dec 8", commander: "Priya Okafor",
                                        on: at(2026, 12, 7), calendar: chicago)
    check(file == "/missions/2026/12/07/80931.5-priya-okafor-shopify-prep-meeting.md", "brief \(file)")
    let blank = MissionFolder.briefFile(root: "/m", title: "!!!", commander: nil, on: at(2026, 12, 7), calendar: chicago)
    check(blank == "/m/2026/12/07/80931.5-dax-mission.md", "empty slug \(blank)")
    // Same commander and title again: the day's files never collide.
    let base = "/missions/2026/12/07/80931.5-priya-okafor-shopify-prep-meeting.md"
    let second = MissionFolder.briefFile(root: "/missions", title: "Shopify prep (meeting skill), Dec 8", commander: "Priya Okafor",
                                          on: at(2026, 12, 7), calendar: chicago, taken: { $0 == base })
    check(second == "/missions/2026/12/07/80931.5-priya-okafor-shopify-prep-meeting-2.md", "second brief \(second)")
}

func testStatusCodes() {
    check(AwayStatus.allCases.map(\.code) == ["QUEUED", "ACT", "WAIT", "DONE", "FAULT", "ENDED", "INT"],
          "codes \(AwayStatus.allCases.map(\.code))")
}

/// Once done, the card's second row says what came back instead of what was asked.
func testDoneCardShowsSummary() {
    check(sampleMission("M1", .done).secondLine == "FR drafted", "done \(sampleMission("M1", .done).secondLine)")
    check(sampleMission("M1", .running).secondLine == "FR from Tuesday's Acme call", "running")
    var blank = sampleMission("M1", .done)
    blank.result = MissionResult(summary: "  ", links: [], assumptions: [])
    check(blank.secondLine == "FR from Tuesday's Acme call", "blank summary \(blank.secondLine)")
}

/// "Draft markdown", "Pre-filled GitHub issue" and "Source Gong call (11-30)" were cut to "DRAFT…", "PRE-FILL…"
/// and "SOURCE…": a pill shows the label's first word, whole.
func testLinkShortLabel() {
    let cases = ["Draft markdown": "DRAFT", "Pre-filled GitHub issue": "PRE-FILLED", "Source Gong call (11-30)": "SOURCE",
                 "ISSUE": "ISSUE", "(Gong) call": "GONG", "  ": "LINK"]
    for (label, want) in cases {
        let got = MissionLink(label: label, target: "x").shortLabel
        check(got == want, "\(label) → \(got), want \(want)")
    }
}

func testOldMissionFileLoads() throws {
    // A card as away missions saved it: no leader, checked or debrief keys.
    let json = #"{"id":"M1","title":"T","description":"D","brief":"B","folder":"/r/x","status":"done","started":"2026-12-05T09:00:00Z","seen":true,"reported":true,"held":[]}"#
    let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
    let m = try d.decode(AwayMission.self, from: Data(json.utf8))
    check(m.leader == nil && m.checked == [] && m.debrief == [] && m.status == .done && m.seen, "old card \(m)")
}

func testNewFieldsRoundTrip() throws {
    var m = sampleMission("M1", .done)
    m.leader = TeamLeader(name: "Priya Okafor", voice: "ana")
    m.checked = [0]
    m.debrief = [DebriefLine(speaker: .josh, text: "Is the label right?"), DebriefLine(speaker: .leader, text: "Yes.")]
    let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
    let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
    check(try d.decode(AwayMission.self, from: e.encode(m)) == m, "round trip")
    check(m.leader?.firstName == "Priya", "first name")
}

func testFlagsLeftIgnoresStaleTicks() {
    var m = sampleMission("M1", .done)
    m.result = MissionResult(summary: "s", links: [], assumptions: ["a", "b", "c"])
    m.checked = [0, 2]
    check(m.flagsLeft == 1, "two of three ticked: \(m.flagsLeft)")
    m.checked = [0, 7]
    check(m.flagsLeft == 2, "index 7 is stale: \(m.flagsLeft)")
    m.result = nil
    check(m.flagsLeft == 0, "no result")
}

func testDebriefKeepsLastTwenty() {
    let lines = (1...25).map { DebriefLine(speaker: .josh, text: "\($0)") }
    let kept = AwayMission.trimmed(lines)
    check(kept.count == 20 && kept.first?.text == "6" && kept.last?.text == "25", "kept \(kept.map(\.text))")
}

func testBlockInReply() {
    let reply = "Drafted.\n\n```mission-result\n{\"summary\":\"FR drafted\",\"links\":[],\"assumptions\":[]}\n```"
    check(MissionResult.block(in: reply)?.summary == "FR drafted", "block read")
    check(MissionResult.block(in: "Yes, it's customer-sanchez.") == nil, "no block")
    check(MissionResult.block(in: "Fixed.\n```mission-result\n{\"summary\": \n```") == nil, "bad JSON")
}

func testCardRanks() {
    var seenDone = sampleMission("M1", .done)
    seenDone.seen = true
    check(sampleMission("M1", .waiting).keepRank == 2 && sampleMission("M1", .done).keepRank == 2
          && sampleMission("M1", .fault).keepRank == 2, "cards that want Josh")
    check(sampleMission("M1", .running).keepRank == 1 && sampleMission("M1", .queued).keepRank == 1, "live cards")
    check(seenDone.keepRank == 0 && sampleMission("M1", .ended).keepRank == 0, "seen and cancelled cards")
}

/// Finished cards stay until ×, so six or more is a normal day. An old mission that then asks for approval
/// must not be the card that falls off: the light would blink with nothing to approve.
func testCardFitKeepsCardsThatWantJosh() {
    let shown = CardFit.shown(heights: Array(repeating: 60, count: 7), ranks: [2, 0, 0, 0, 1, 0, 0], in: 5 * 60 + 4 * 8, spacing: 8)
    check(shown == [true, false, false, true, true, true, true], "shown \(shown)")
}

func testCardFitNewestWhenRanksTie() {
    let shown = CardFit.shown(heights: Array(repeating: 60, count: 7), ranks: Array(repeating: 0, count: 7), in: 5 * 60 + 4 * 8, spacing: 8)
    check(shown == [false, false, true, true, true, true, true], "shown \(shown)")
    check(CardFit.shown(heights: [60, 60], ranks: [0, 2], in: 50, spacing: 8) == [false, false], "nothing fits")
}
