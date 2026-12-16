import Foundation

let daxPanelModelsTests: [(String, () throws -> Void)] = [
    ("testPayloadSanitizesCapsAndTrims", testPayloadSanitizesCapsAndTrims),
    ("testPayloadCodeBlock", testPayloadCodeBlock),
    ("testPayloadRoundTrip", testPayloadRoundTrip),
]

func testPayloadSanitizesCapsAndTrims() {
    let longTitle = String(repeating: "A", count: 90)
    let longSubtitle = String(repeating: "B", count: 140)
    let payload = DaxPanelPayload.sanitized(
        id: "p1",
        kind: .brief,
        title: "  \(longTitle)  ",
        subtitle: "  \(longSubtitle)  ",
        missionIDs: [" m1 ", "m1", "m2", " ", "m3", "m4", "m5", "m6", "m7", "m8", "m9"],
        fields: (0..<12).map { DaxPanelField(label: " L\($0) ", value: " V\($0) ", tone: .normal) },
        checklist: (0..<20).map { DaxPanelCheckItem(id: "c\($0)", text: " item \($0) ", checked: $0 % 2 == 0, detail: nil) },
        items: (0..<20).map { DaxPanelListItem(id: "i\($0)", tag: " T\($0) ", text: " text \($0) ", tone: .normal) },
        links: (0..<10).map { DaxPanelLink(label: " l\($0) ", target: " https://example.com/\($0) ") },
        createdAt: Date(timeIntervalSince1970: 100)
    )
    check(payload.id == "p1", "id kept")
    check(payload.kind == .brief, "kind kept")
    check(payload.title.count == DaxPanelPayload.titleLimit, "title capped: \(payload.title.count)")
    check(!payload.title.hasPrefix(" "), "title trimmed")
    check(payload.subtitle?.count == DaxPanelPayload.subtitleLimit, "subtitle capped: \(payload.subtitle?.count ?? -1)")
    check(payload.missionIDs == ["m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8"], "missions trimmed, deduped, capped: \(payload.missionIDs)")
    check(payload.fields.count == DaxPanelPayload.maxFields, "fields capped")
    check(payload.fields[0].label == "L0" && payload.fields[0].value == "V0", "field trimmed")
    check(payload.checklist.count == DaxPanelPayload.maxChecklist, "checklist capped")
    check(payload.checklist[0].text == "item 0" && payload.checklist[0].checked, "check item trimmed, checked kept")
    check(payload.items.count == DaxPanelPayload.maxItems, "items capped")
    check(payload.items[0].tag == "T0" && payload.items[0].text == "text 0", "item trimmed")
    check(payload.links.count == DaxPanelPayload.maxLinks, "links capped")
    check(payload.links[0].target == "https://example.com/0", "link trimmed")

    let blank = DaxPanelPayload.sanitized(kind: .status, title: "   ", subtitle: "   ",
                                        missionIDs: ["  "], fields: [DaxPanelField(label: " ", value: " ", tone: .normal)],
                                        checklist: [DaxPanelCheckItem(id: "a", text: "  ", checked: false, detail: nil)],
                                        items: [DaxPanelListItem(id: "b", tag: nil, text: " ", tone: .normal)],
                                        links: [DaxPanelLink(label: " ", target: " ")])
    check(blank.title.isEmpty, "blank title stays empty")
    check(blank.subtitle == nil, "blank subtitle drops")
    check(blank.missionIDs.isEmpty && blank.fields.isEmpty && blank.checklist.isEmpty && blank.items.isEmpty && blank.links.isEmpty,
          "blank entries dropped")

    check(DaxPanelTone.parse(nil) == .normal, "nil tone → normal")
    check(DaxPanelTone.parse("bogus") == .normal, "unknown tone → normal")
    check(DaxPanelTone.parse(" WARN ") == .warn, "known tone parses, trimmed")

    check(DaxPanelKind.dispatch.barTitle == "AWAY TEAM DISPATCH", "dispatch bar")
    check(DaxPanelKind.approval.barTitle == "APPROVAL REQUIRED", "approval bar")
    check(DaxPanelKind.brief.barTitle == "STATUS BRIEF", "brief bar")
    check(DaxPanelKind.status.barTitle == "OPS RELAY", "status bar")
}

func testPayloadCodeBlock() throws {
    let payload = DaxPanelPayload.sanitized(
        kind: .brief, title: "Draft",
        code: DaxPanelCodeBlock(label: " draft ", text: "\n\nHey @Rafael\n\n_*~Josh*_ :spock-hand::skin-tone-2:\n\n"))
    check(payload.code?.label == "draft", "code label trimmed: \(String(describing: payload.code))")
    check(payload.code?.text == "Hey @Rafael\n\n_*~Josh*_ :spock-hand::skin-tone-2:",
          "code text ends trimmed, breaks and markdown kept: \(String(describing: payload.code?.text))")
    check(payload.code?.displayLabel == "DRAFT", "code label uppercased for display")

    let unlabeled = DaxPanelPayload.sanitized(kind: .status, title: "SQL",
                                              code: DaxPanelCodeBlock(label: nil, text: "select 1"))
    check(unlabeled.code?.label == nil && unlabeled.code?.displayLabel == "TEXT", "unlabeled code reads TEXT")

    let blank = DaxPanelPayload.sanitized(kind: .status, title: "Blank",
                                          code: DaxPanelCodeBlock(label: "DRAFT", text: "  \n "))
    check(blank.code == nil, "blank code text drops the block")

    let long = DaxPanelPayload.sanitized(
        kind: .status, title: "Long",
        code: DaxPanelCodeBlock(label: String(repeating: "L", count: 90),
                                text: String(repeating: "x", count: DaxPanelPayload.codeLimit + 100)))
    check(long.code?.text.count == DaxPanelPayload.codeLimit, "code text capped: \(long.code?.text.count ?? -1)")
    check(long.code?.label?.count == DaxPanelPayload.codeLabelLimit, "code label capped")

    let data = try JSONEncoder().encode(payload)
    let decoded = try JSONDecoder().decode(DaxPanelPayload.self, from: data)
    check(decoded == payload, "code block round trip equal")
}

func testPayloadRoundTrip() throws {
    let original = DaxPanelPayload.sanitized(
        id: "round-trip",
        kind: .dispatch,
        title: "NETFLIX · M13",
        subtitle: "Away team dispatched",
        missionIDs: ["m13"],
        fields: [DaxPanelField(label: "HOSTS", value: "1,204", tone: .accent),
                 DaxPanelField(label: "RISK", value: "HIGH", tone: .alert)],
        checklist: [DaxPanelCheckItem(id: "sources", text: "Check sources", checked: true, detail: "3 files"),
                    DaxPanelCheckItem(id: "dates", text: "Verify dates", checked: false, detail: nil)],
        items: [DaxPanelListItem(id: "i1", tag: "BLOCKER", text: "Waiting on legal", tone: .warn),
                DaxPanelListItem(id: "i2", tag: nil, text: "No blockers", tone: .dim)],
        links: [DaxPanelLink(label: "Account", target: "https://salesforce.com/001"),
                DaxPanelLink(label: "Debrief", target: "mission:m13")],
        createdAt: Date(timeIntervalSince1970: 1234)
    )
    let data = try JSONEncoder().encode(original)
    let decoded = try JSONDecoder().decode(DaxPanelPayload.self, from: data)
    check(decoded == original, "round trip equal")
}
