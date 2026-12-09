import Foundation

let columnChromeTests: [(String, () throws -> Void)] = [
    ("testWeekNumberFollowsISO", testWeekNumberFollowsISO),
    ("testCascadeRowsKeepEveryTokenInThreeRows", testCascadeRowsKeepEveryTokenInThreeRows),
    ("testBridgeLeavesTheBacklogPill", testBridgeLeavesTheBacklogPill),
    ("testCascadeRowsAreAllTheSameWidth", testCascadeRowsAreAllTheSameWidth),
]

private var isoUTC: Calendar {
    var c = Calendar(identifier: .iso8601)
    c.timeZone = TimeZone(secondsFromGMT: 0)!
    return c
}

func testWeekNumberFollowsISO() {
    let cal = isoUTC
    let dec4 = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12))!
    let jan1 = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12))!
    check(ColumnChrome.weekNumber(dec4, calendar: cal) == 49, "Dec 4 2026 is week \(ColumnChrome.weekNumber(dec4, calendar: cal))")
    check(ColumnChrome.weekNumber(jan1, calendar: cal) == 1, "Jan 1 2026 is week \(ColumnChrome.weekNumber(jan1, calendar: cal))")
}

func testCascadeRowsKeepEveryTokenInThreeRows() {
    let tokens = ["80924", "76884", "0045", "1701", "2601", "1206", "0007", "0405"]
    let rows = ColumnChrome.cascadeRows(tokens)
    check(rows.count == 3, "\(rows.count) rows")
    check(rows[0].hasPrefix("80924 76884 0045 1701 2601 1206"), "tokens should lead in order: \(rows[0])")
    check(rows[1].hasPrefix("0007 0405"), "the next row picks up where the last whole token left off: \(rows[1])")
    check(ColumnChrome.cascadeRows([]) == ["", "", ""], "no tokens should still give three rows")
}

func testBridgeLeavesTheBacklogPill() {
    check(ColumnChrome.bridgeStart(plusWidth: 30, gap: 4) == 44,
          "bridge starts at \(ColumnChrome.bridgeStart(plusWidth: 30, gap: 4))")
    check(ColumnChrome.bridgeStart(plusWidth: 30, gap: 4) > 30 + 4,
          "the bridge should start inside the backlog pill, not before it")
}

func testCascadeRowsAreAllTheSameWidth() {
    let tokens = ["809249", "76884", "0045", "1701", "2601", "1206", "0007", "0405", "1422", "49", "37", "12"]
    let rows = ColumnChrome.cascadeRows(tokens)
    check(rows.count == 3, "\(rows.count) rows")
    check(rows.allSatisfy { $0.count == ColumnChrome.cascadeWidth }, "ragged rows: \(rows.map(\.count)) \(rows)")
    check(rows.allSatisfy { !$0.hasPrefix(" ") && !$0.hasSuffix(" ") && !$0.contains("  ") }, "stray spaces: \(rows)")
    let digits = Set(tokens.joined())
    check(rows.joined().filter { $0 != " " }.allSatisfy { digits.contains($0) }, "padding must come from live values: \(rows)")
    check(ColumnChrome.cascadeRows(tokens) == rows, "the same values must give the same rows")
    let few = ColumnChrome.cascadeRows(["80924", "7"])
    check(few.allSatisfy { $0.count == ColumnChrome.cascadeWidth }, "few tokens still fill every row: \(few)")
}
