import Foundation

let missionLogTests: [(String, () throws -> Void)] = [
    ("testDebriefFrontmatter", testDebriefFrontmatter),
    ("testDebriefLegacyFallback", testDebriefLegacyFallback),
    ("testMissionLogSort", testMissionLogSort),
    ("testMissionLogFilter", testMissionLogFilter),
    ("testMissionLogScan", testMissionLogScan),
    ("testMarkdownBlocks", testMarkdownBlocks),
    ("testMarkdownTable", testMarkdownTable),
    ("testMarkdownForPaste", testMarkdownForPaste),
]

private func logRoot() -> String {
    FileManager.default.temporaryDirectory.appendingPathComponent("mission-log-tests-\(UUID().uuidString)").path
}

private func writeLog(_ path: String, _ text: String) throws {
    try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                            withIntermediateDirectories: true)
    try text.write(toFile: path, atomically: true, encoding: .utf8)
}

func testDebriefFrontmatter() {
    let text = """
    ---
    stardate: 80931.5
    mission_number: m14
    commander: "Priya Okafor"
    summary: Drafted the Acme FR.
    ---

    # Acme SSO

    The body.
    """
    let parsed = MissionDebrief.parse(text)
    check(parsed.meta == MissionDebriefMeta(stardate: "80931.5", missionNumber: "m14",
                                            commander: "Priya Okafor", summary: "Drafted the Acme FR."),
          "meta \(parsed.meta)")
    check(parsed.body.contains("# Acme SSO") && parsed.body.contains("The body."), "body \(parsed.body)")
    check(MissionDebrief.metadata(in: "# No block here") == nil, "metadata without frontmatter")
    // An unclosed block is not frontmatter: the whole text is the body.
    let open = MissionDebrief.parse("---\nstardate: 1\n# Heading")
    check(open.meta == MissionDebriefMeta() && open.body.hasPrefix("---"), "unclosed \(open)")
}

func testDebriefLegacyFallback() {
    let log = MissionLog.make(path: "/missions/80926.0-m9-shopify-prep.md",
                              text: "# Shopify findings\n\nHosts are up.\n")
    check(log.stardate == "80926.0", "stardate \(log.stardate)")
    check(log.missionNumber == "M9", "number \(log.missionNumber)")
    check(log.title == "Shopify findings", "title \(log.title)")
    check(log.commander.isEmpty, "commander \(log.commander)")
    check(log.summary == "Hosts are up.", "summary \(log.summary)")
}

func testMissionLogSort() {
    let logs = [
        MissionLog.make(path: "/m/b.md", text: "---\nstardate: 80930.0\nmission_number: M2\n---\nB"),
        MissionLog.make(path: "/m/a.md", text: "---\nstardate: 80931.5\nmission_number: M1\n---\nA"),
        MissionLog.make(path: "/m/c.md", text: "---\nstardate: 80930.0\nmission_number: M14\n---\nC"),
        MissionLog.make(path: "/m/d.md", text: "no metadata"),
    ]
    check(MissionLog.sorted(logs).map(\.path) == ["/m/a.md", "/m/c.md", "/m/b.md", "/m/d.md"],
          "sorted \(MissionLog.sorted(logs).map(\.path))")
}

func testMissionLogFilter() {
    let log = MissionLog.make(path: "/m/80931.5-priya-acme.md", text: """
    ---
    stardate: 80931.5
    mission_number: M14
    commander: Priya Okafor
    summary: Drafted the Acme FR.
    ---
    # Acme SSO
    """)
    for query in ["acme", "m14", "priya", "80931", "drafted"] {
        check(MissionLog.matches(log, query: query), "\(query) didn't match")
    }
    check(!MissionLog.matches(log, query: "globex"), "globex matched")
    check(MissionLog.filter([log], query: "  ").count == 1, "blank query filters")
}

func testMissionLogScan() throws {
    let root = logRoot()
    try writeLog(root + "/README.md", "# Root notes")
    try writeLog(root + "/2026/12/07/80931.5-priya-acme.md", "# Acme")
    try writeLog(root + "/2026/12/06/80930.4-hannah-globex.md", "# Globex")
    // Working files inside a day, and in the old per-mission folders, are not debriefs.
    try writeLog(root + "/2026/12/07/acme-scratch/notes.md", "# Scratch")
    try writeLog(root + "/2026-12-05-old-mission/findings.md", "# Old scratch")
    let logs = MissionLogScanner.scan(root: root)
    check(logs.map(\.title) == ["Acme", "Globex", "Root notes"], "logs \(logs.map(\.title))")
    check(logs.first?.stardate == "80931.5", "newest first \(logs.map(\.stardate))")
    check(MissionLogScanner.scan(root: root + "/missing").isEmpty, "missing root")
}

func testMarkdownBlocks() {
    let blocks = MissionMarkdown.blocks("""
    # Head

    - one
    - two

    ```
    code
    ```
    > quote

    plain
    """)
    check(blocks == [.heading(level: 1, text: "Head"),
                     .bullet(text: "one", depth: 0), .bullet(text: "two", depth: 0),
                     .code(text: "code"), .quote(text: "quote"), .paragraph(text: "plain")],
          "blocks \(blocks)")
}

func testMarkdownTable() {
    let blocks = MissionMarkdown.blocks("""
    intro

    | Name | State | Note |
    | --- | :---: | ---: |
    | Ring | good | one |
    | Mesh | bad | two |

    after
    """)
    check(blocks == [.paragraph(text: "intro"),
                     .table(headers: ["Name", "State", "Note"],
                            rows: [["Ring", "good", "one"], ["Mesh", "bad", "two"]]),
                     .paragraph(text: "after")], "table \(blocks)")

    // A pipe alone isn't a table: the dash row is what makes it one.
    check(MissionMarkdown.blocks("a | b") == [.paragraph(text: "a | b")], "no separator, no table")

    // Rows are padded or trimmed to the header's columns.
    check(MissionMarkdown.blocks("| a | b |\n| --- | --- |\n| 1 |\n| 2 | 3 | 4 |") ==
          [.table(headers: ["a", "b"], rows: [["1", ""], ["2", "3"]])], "row widths")
}

func testMarkdownForPaste() {
    let log = MissionLog.make(path: "/m/80931.5-m14-acme.md", text: """
    ---
    stardate: 80931.5
    mission_number: M14
    ---

    # Acme SSO

    - **One** thing
    - Two

    """)
    // The body as written: frontmatter gone, markdown markers kept for a paste-as-markdown editor.
    check(log.markdownForPaste == "# Acme SSO\n\n- **One** thing\n- Two", "paste \(log.markdownForPaste)")
    check(MissionLog.make(path: "/m/empty.md", text: "---\nstardate: 1\n---\n\n").markdownForPaste.isEmpty,
          "empty body")
}
