import Foundation

let missionLogTests: [(String, () throws -> Void)] = [
    ("testDebriefFrontmatter", testDebriefFrontmatter),
    ("testDebriefLegacyFallback", testDebriefLegacyFallback),
    ("testMissionLogSort", testMissionLogSort),
    ("testMissionLogFilter", testMissionLogFilter),
    ("testMissionLogScan", testMissionLogScan),
    ("testMissionLogRead", testMissionLogRead),
    ("testMissionLogIncluding", testMissionLogIncluding),
    ("testMarkdownLinkTargets", testMarkdownLinkTargets),
    ("testMarkdownBlocks", testMarkdownBlocks),
    ("testMarkdownTable", testMarkdownTable),
    ("testMarkdownHTML", testMarkdownHTML),
    ("testLooksLikeMarkdown", testLooksLikeMarkdown),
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

func testMissionLogRead() throws {
    let path = logRoot() + "/80931.5-priya-acme.md"
    try writeLog(path, "---\nstardate: 80931.5\nmission_number: M14\n---\n# Acme SSO\n")
    let log = MissionLog.read(path: path)
    check(log?.title == "Acme SSO" && log?.missionNumber == "M14", "read \(String(describing: log))")
    check(MissionLog.read(path: path + ".missing") == nil, "missing file")
}

func testMissionLogIncluding() throws {
    let path = logRoot() + "/80940.0-draft.md"
    try writeLog(path, "---\nstardate: 80940.0\n---\n# Draft")
    let scanned = [MissionLog.make(path: "/m/a.md", text: "---\nstardate: 80931.5\n---\nA")]
    let logs = MissionLog.including(path: path, in: scanned)
    check(logs.map(\.path) == [path, "/m/a.md"], "newest first \(logs.map(\.path))")
    check(MissionLog.including(path: path, in: logs).count == 2, "already there")
    check(MissionLog.including(path: path + ".missing", in: scanned).count == 1, "missing file")
}

func testMarkdownLinkTargets() throws {
    let path = logRoot() + "/draft.md"
    try writeLog(path, "# Draft")
    check(MissionLink(label: "Draft", target: path).markdownPath == path, "mission md link")
    check(DaxPanelLink(label: "Draft", target: path).markdownPath == path, "panel md link")
    check(MissionLink(label: "Draft", target: path + ".missing").markdownPath == nil, "missing md")
    check(MissionLink(label: "Notes", target: "/tmp/agenda.txt").markdownPath == nil, "not markdown")
    check(DaxPanelLink(label: "Call", target: "https://example.com/notes.md").markdownPath == nil, "url")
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

    // Numbered items keep their kind, for the HTML paste.
    check(MissionMarkdown.blocks("1. first\n2) second") ==
          [.number(text: "first", depth: 0), .number(text: "second", depth: 0)], "numbered")
}

func testMarkdownHTML() {
    let html = MissionMarkdown.html("""
    # Head

    - one
      1. nested

    **bold**, `code` and [link](https://example.com)

    > quote

    ```
    a < b
    ```

    | Name | State |
    | --- | --- |
    | Ring | good |

    a & b
    """)
    check(html.contains("<h1>Head</h1>"), "heading \(html)")
    check(html.contains("<ul>\n<li>one</li>\n<ol>\n<li>nested</li>\n</ol>\n</ul>"), "lists \(html)")
    check(html.contains("<strong>bold</strong>"), "bold \(html)")
    check(html.contains("<code>code</code>"), "code \(html)")
    check(html.contains("<a href=\"https://example.com\">link</a>"), "link \(html)")
    check(html.contains("<blockquote>quote</blockquote>"), "quote \(html)")
    check(html.contains("<pre><code>a &lt; b</code></pre>"), "code block \(html)")
    check(html.contains("<table><thead><tr><th>Name</th><th>State</th></tr></thead>" +
                        "<tbody><tr><td>Ring</td><td>good</td></tr></tbody></table>"), "table \(html)")
    check(html.contains("<p>a &amp; b</p>"), "escaped \(html)")
}

func testLooksLikeMarkdown() {
    for text in ["# Head", "- item", "1. item", "```\ncode\n```", "**bold**", "> quote",
                 "see [the doc](http://example.com)"] {
        check(MissionMarkdown.looksLikeMarkdown(text), "\(text) should convert")
    }
    for text in ["plain words", "https://example.com/a?b=c", "git log --oneline"] {
        check(!MissionMarkdown.looksLikeMarkdown(text), "\(text) should stay as it is")
    }
}
