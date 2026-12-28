import CoreGraphics
import Foundation

let daxPanelSizingTests: [(String, () throws -> Void)] = [
    ("testDaxPanelSizingTagWidth", testDaxPanelSizingTagWidth),
    ("testDaxPanelSizingItemsAndCap", testDaxPanelSizingItemsAndCap),
    ("testDaxPanelSizingNarrowScreenStillOverflows", testDaxPanelSizingNarrowScreenStillOverflows),
    ("testDaxPanelSizingMissionTitles", testDaxPanelSizingMissionTitles),
    ("testDaxPanelSizingLinks", testDaxPanelSizingLinks),
    ("testDaxPanelSizingWrappingBlocksDoNotInflate", testDaxPanelSizingWrappingBlocksDoNotInflate),
    ("testDaxPanelSizingNilPayload", testDaxPanelSizingNilPayload),
    ("testDaxPanelSizingBodyContentWidth", testDaxPanelSizingBodyContentWidth),
]

/// Per-character widths for deterministic sizing tests, keyed by text style.
private let testCharWidths: [DaxPanelTextStyle: CGFloat] = [
    .taggedItem: 7,
    .tagPill: 8,
    .missionTitle: 7,
    .linkLabel: 8,
    .hoverBody: 7,
]

private func testMeasure(_ text: String, _ style: DaxPanelTextStyle) -> CGFloat {
    CGFloat(text.count) * (testCharWidths[style] ?? 7)
}

private func item(_ id: String, tag: String?, _ text: String) -> DaxPanelListItem {
    DaxPanelListItem(id: id, tag: tag, text: text, tone: .normal)
}

func testDaxPanelSizingTagWidth() {
    check(DaxPanelMetrics.maxWidth == 1040, "max width is 2x 520: \(DaxPanelMetrics.maxWidth)")
    check(DaxPanelMetrics.minTagWidth == 64 && DaxPanelMetrics.maxTagWidth == 140, "tag bounds")

    let noTags = [item("a", tag: nil, "One"), item("b", tag: "  ", "Two")]
    check(DaxPanelSizing.tagWidth(for: noTags, measure: testMeasure) == 0, "no tags → 0")

    let short = [item("a", tag: "FYI", "One")]
    check(DaxPanelSizing.tagWidth(for: short, measure: testMeasure) == 64, "short tags stay at 64")

    // "CONFLICT" = 8 chars × 8 = 64; + 16 padding + 4 slack = 84.
    let conflict = [item("a", tag: "CONFLICT", "One"), item("b", tag: "FYI", "Two")]
    let width = DaxPanelSizing.tagWidth(for: conflict, measure: testMeasure)
    check(width == 84, "CONFLICT width: \(width)")
    check(!DaxPanelSizing.tagOverflows("CONFLICT", tagWidth: width, measure: testMeasure), "CONFLICT fits")
    check(!DaxPanelSizing.tagOverflows("FYI", tagWidth: width, measure: testMeasure), "short tag fits a wider pill")
    check(DaxPanelSizing.tagOverflows("FOLLOW-UP", tagWidth: width, measure: testMeasure), "longer tag overflows")

    let huge = [item("a", tag: String(repeating: "X", count: 40), "One")]
    check(DaxPanelSizing.tagWidth(for: huge, measure: testMeasure) == 140, "tag width caps at 140")
    check(DaxPanelSizing.tagOverflows(String(repeating: "X", count: 40), tagWidth: 140,
                                     measure: testMeasure), "capped tag reports overflow")
}

func testDaxPanelSizingItemsAndCap() {
    let short = DaxPanelPayload.sanitized(
        id: "short", kind: .brief, title: "Short",
        items: [item("1", tag: "FYI", "Ok")])
    let shortPanel = DaxPanelSizing.panelWidth(payload: short, missionTitles: [:], railWidth: 72,
                                               backdropInset: 0, measure: testMeasure)
    check(shortPanel == DaxPanelMetrics.width, "short content stays at 520: \(shortPanel)")

    // 80 chars × 7 = 560; tag 64 + spacing 8 + 6 slack = 638 body, + 72 rail + 32 padding = 742.
    let mediumText = String(repeating: "a", count: 80)
    let medium = DaxPanelPayload.sanitized(
        id: "medium", kind: .brief, title: "Medium",
        items: [item("1", tag: "FYI", mediumText)])
    let mediumPanel = DaxPanelSizing.panelWidth(payload: medium, missionTitles: [:], railWidth: 72,
                                                backdropInset: 0, measure: testMeasure)
    check(mediumPanel == 742, "medium tagged item widens to 742: \(mediumPanel)")
    check(mediumPanel > DaxPanelMetrics.width && mediumPanel < DaxPanelMetrics.maxWidth, "between bounds")
    let mediumBody = DaxPanelSizing.bodyContentWidth(panelWidth: mediumPanel, railWidth: 72, backdropInset: 0)
    check(mediumBody == 638, "body width after chrome: \(mediumBody)")
    check(!DaxPanelSizing.itemOverflows(medium.items[0], contentWidth: mediumBody, tagWidth: 64, measure: testMeasure),
          "auto-widened item fits")

    let hugeText = String(repeating: "b", count: 300)
    let huge = DaxPanelPayload.sanitized(
        id: "huge", kind: .brief, title: "Huge",
        items: [item("1", tag: "FYI", hugeText)])
    let hugePanel = DaxPanelSizing.panelWidth(payload: huge, missionTitles: [:], railWidth: 72,
                                              backdropInset: 0, measure: testMeasure)
    check(hugePanel == 1040, "very long item caps at 1040: \(hugePanel)")
    let hugeBody = DaxPanelSizing.bodyContentWidth(panelWidth: hugePanel, railWidth: 72, backdropInset: 0)
    check(DaxPanelSizing.itemOverflows(huge.items[0], contentWidth: hugeBody, tagWidth: 64, measure: testMeasure),
          "capped item reports overflow")

    let untagged = DaxPanelPayload.sanitized(
        id: "untagged", kind: .brief, title: "Untagged",
        items: [item("1", tag: nil, String(repeating: "c", count: 100))])
    // 100 × 7 + 6 = 706; + 72 + 32 = 810.
    let untaggedPanel = DaxPanelSizing.panelWidth(payload: untagged, missionTitles: [:], railWidth: 72,
                                                  backdropInset: 0, measure: testMeasure)
    check(untaggedPanel == 810, "untagged item takes no tag column: \(untaggedPanel)")
    let untaggedBody = DaxPanelSizing.bodyContentWidth(panelWidth: untaggedPanel, railWidth: 72, backdropInset: 0)
    check(!DaxPanelSizing.itemOverflows(untagged.items[0], contentWidth: untaggedBody, tagWidth: 0, measure: testMeasure),
          "untagged item fits")
}

func testDaxPanelSizingNarrowScreenStillOverflows() {
    let mediumText = String(repeating: "a", count: 80)
    let medium = DaxPanelPayload.sanitized(
        id: "medium", kind: .brief, title: "Medium",
        items: [item("1", tag: "FYI", mediumText)])
    let desired = DaxPanelSizing.panelWidth(payload: medium, missionTitles: [:], railWidth: 72,
                                            backdropInset: 0, measure: testMeasure)
    check(desired == 742, "desired width fits medium item")
    // A narrow display clamps the rendered panel back to the 520 minimum.
    let clampedBody = DaxPanelSizing.bodyContentWidth(panelWidth: DaxPanelMetrics.width, railWidth: 72, backdropInset: 0)
    check(clampedBody == 416, "clamped body: \(clampedBody)")
    check(DaxPanelSizing.itemOverflows(medium.items[0], contentWidth: clampedBody, tagWidth: 64, measure: testMeasure),
          "clamped panel overflows and must scroll/hover")
}

func testDaxPanelSizingMissionTitles() {
    // 40 × 7 = 280; code 56 + 2×8 gap + 74 pill budget + 4 slack = 430 body; + 104 chrome = 534.
    let title = String(repeating: "T", count: 40)
    let payload = DaxPanelPayload.sanitized(id: "team", kind: .brief, title: "Team", missionIDs: ["M1"])
    let panel = DaxPanelSizing.panelWidth(payload: payload, missionTitles: ["M1": title], railWidth: 72,
                                          backdropInset: 0, measure: testMeasure)
    check(panel == 534, "mission title widens panel: \(panel)")
    let body = DaxPanelSizing.bodyContentWidth(panelWidth: panel, railWidth: 72, backdropInset: 0)
    check(body == 430, "mission body width: \(body)")
    check(!DaxPanelSizing.missionTitleOverflows(title, contentWidth: body, measure: testMeasure), "title fits")

    let longTitle = String(repeating: "T", count: 200)
    let longPanel = DaxPanelSizing.panelWidth(payload: payload, missionTitles: ["M1": longTitle],
                                              railWidth: 72, backdropInset: 0, measure: testMeasure)
    check(longPanel == 1040, "long title caps at 1040: \(longPanel)")
    let longBody = DaxPanelSizing.bodyContentWidth(panelWidth: longPanel, railWidth: 72, backdropInset: 0)
    check(DaxPanelSizing.missionTitleOverflows(longTitle, contentWidth: longBody, measure: testMeasure),
          "capped title overflows")
    // Missing mission titles fall back to "<ID> · CLOSED", which stays short.
    let closedPanel = DaxPanelSizing.panelWidth(payload: payload, missionTitles: [:], railWidth: 72,
                                                backdropInset: 0, measure: testMeasure)
    check(closedPanel == DaxPanelMetrics.width, "closed mission stays at 520: \(closedPanel)")
}

func testDaxPanelSizingLinks() {
    // Three labels of 30 chars: each 30×8 + 16 = 256; row = 256×3 + 4×2 + 4 = 780; + 104 = 884.
    let links = (0..<3).map { DaxPanelLink(label: String(repeating: "L", count: 30), target: "https://x/\($0)") }
    let payload = DaxPanelPayload.sanitized(id: "links", kind: .brief, title: "Links", links: links)
    let panel = DaxPanelSizing.panelWidth(payload: payload, missionTitles: [:], railWidth: 72,
                                          backdropInset: 0, measure: testMeasure)
    check(panel == 884, "link row widens panel: \(panel)")

    // Four links wrap into a 3-link row and a 1-link row: the 3-link row still drives width.
    let four = payload.links + [DaxPanelLink(label: "EXTRA", target: "https://x")]
    let wrapped = DaxPanelPayload.sanitized(id: "links4", kind: .brief, title: "Links", links: four)
    let wrappedPanel = DaxPanelSizing.panelWidth(payload: wrapped, missionTitles: [:], railWidth: 72,
                                                 backdropInset: 0, measure: testMeasure)
    check(wrappedPanel == 884, "4 links wrap above 3: \(wrappedPanel)")
}

func testDaxPanelSizingWrappingBlocksDoNotInflate() {
    let long = String(repeating: "W", count: 500)
    let payload = DaxPanelPayload.sanitized(
        id: "blocks", kind: .brief, title: long, subtitle: long,
        fields: [DaxPanelField(label: "F", value: long, tone: .normal)],
        checklist: [DaxPanelCheckItem(id: "c", text: long, checked: false, detail: long)],
        code: DaxPanelCodeBlock(label: "DRAFT", text: long))
    let panel = DaxPanelSizing.panelWidth(payload: payload, missionTitles: [:], railWidth: 72,
                                          backdropInset: 0, measure: testMeasure)
    check(panel == DaxPanelMetrics.width, "wrapping blocks do not widen past 520: \(panel)")
}

func testDaxPanelSizingNilPayload() {
    let title = String(repeating: "T", count: 200)
    let panel = DaxPanelSizing.panelWidth(payload: nil, missionTitles: ["M1": title], railWidth: 72,
                                          backdropInset: 0, measure: testMeasure)
    check(panel == DaxPanelMetrics.width, "approval-only panel stays 520: \(panel)")
}

func testDaxPanelSizingBodyContentWidth() {
    check(DaxPanelSizing.bodyContentWidth(panelWidth: 520, railWidth: 72, backdropInset: 0) == 416,
          "default body 416")
    check(DaxPanelSizing.bodyContentWidth(panelWidth: 1040, railWidth: 72, backdropInset: 0) == 936,
          "wide body 936")
    check(DaxPanelSizing.bodyContentWidth(panelWidth: 520, railWidth: 72, backdropInset: 10) == 396,
          "backdrop inset comes off both sides")
    check(DaxPanelSizing.bodyContentWidth(panelWidth: 520, railWidth: 40, backdropInset: 0) == 448,
          "rail width comes off once")
    check(DaxPanelSizing.bodyContentWidth(panelWidth: 100, railWidth: 72, backdropInset: 0) == 0,
          "clamps at zero")
}
