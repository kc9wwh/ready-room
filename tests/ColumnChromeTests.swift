import Foundation

let columnChromeTests: [(String, () throws -> Void)] = [
    ("testWeekNumberFollowsISO", testWeekNumberFollowsISO),
    ("testCascadeRowsKeepEveryTokenInThreeRows", testCascadeRowsKeepEveryTokenInThreeRows),
    ("testBridgeLeavesTheBacklogPill", testBridgeLeavesTheBacklogPill),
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
    let kept = rows.joined(separator: " ").split(separator: " ").map(String.init)
    check(kept == tokens, "tokens changed: \(kept)")
    check(rows.map { $0.split(separator: " ").count } == [3, 3, 2], "unbalanced rows: \(rows)")
    check(ColumnChrome.cascadeRows([]) == ["", "", ""], "no tokens should still give three rows")
}

func testBridgeLeavesTheBacklogPill() {
    check(ColumnChrome.bridgeStart(plusWidth: 30, gap: 4) == 44,
          "bridge starts at \(ColumnChrome.bridgeStart(plusWidth: 30, gap: 4))")
    check(ColumnChrome.bridgeStart(plusWidth: 30, gap: 4) > 30 + 4,
          "the bridge should start inside the backlog pill, not before it")
}
