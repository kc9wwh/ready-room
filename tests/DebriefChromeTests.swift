import Foundation

let debriefChromeTests: [(String, () throws -> Void)] = [
    ("testDebriefTopBarNamesTheTeamAndLeader", testDebriefTopBarNamesTheTeamAndLeader),
    ("testDebriefBottomBarIsNeverBlank", testDebriefBottomBarIsNeverBlank),
    ("testDebriefToCheckCountsClearedFlags", testDebriefToCheckCountsClearedFlags),
    ("testDebriefClockReadsFirstNameAndMinutes", testDebriefClockReadsFirstNameAndMinutes),
    ("testDebriefSummaryIsTheFirstSentenceAndLinks", testDebriefSummaryIsTheFirstSentenceAndLinks),
    ("testDebriefLogCodeCountsLines", testDebriefLogCodeCountsLines),
    ("testDebriefFrameUsesTheFlyoutRail", testDebriefFrameUsesTheFlyoutRail),
    ("testDebriefBridgeClearsBothInnerCorners", testDebriefBridgeClearsBothInnerCorners),
    ("testDebriefPlacementCentersOnTheCard", testDebriefPlacementCentersOnTheCard),
    ("testDebriefPlacementKeepsTheBridgeInTheTeamPanel", testDebriefPlacementKeepsTheBridgeInTheTeamPanel),
    ("testDebriefPlacementClampsToTheWindow", testDebriefPlacementClampsToTheWindow),
    ("testDebriefPlacementGivesTheLogItsMinimum", testDebriefPlacementGivesTheLogItsMinimum),
    ("testDebriefBridgeYMatchesThePlacement", testDebriefBridgeYMatchesThePlacement),
]

func testDebriefTopBarNamesTheTeamAndLeader() {
    check(DebriefChrome.topBar(id: "M1", leader: "Priya Okafor") == "AWAY TEAM M1 · PRIYA OKAFOR", "id and leader")
    check(DebriefChrome.topBar(id: "M1", leader: nil) == "AWAY TEAM M1", "no leader")
    check(DebriefChrome.topBar(id: "M1", leader: "  ") == "AWAY TEAM M1", "blank leader")
}

func testDebriefBottomBarIsNeverBlank() {
    check(DebriefChrome.bottomBar(id: "M1", leader: "Priya Okafor") == "PRIYA OKAFOR · TEAM LEADER", "the leader's title")
    check(DebriefChrome.bottomBar(id: "M3", leader: nil) == "AWAY TEAM M3 · DEBRIEF", "no leader still reads module · status")
}

func testDebriefToCheckCountsClearedFlags() {
    check(DebriefChrome.toCheck(cleared: 1, total: 3) == "TO CHECK · 1 OF 3 CLEARED", "one of three")
    check(DebriefChrome.toCheck(cleared: 3, total: 3) == "TO CHECK · 3 OF 3 CLEARED", "all cleared")
    check(DebriefChrome.toCheck(cleared: 0, total: 0) == "TO CHECK", "no flags keeps the plain label")
    check(DebriefChrome.toCheck(cleared: 5, total: 2) == "TO CHECK · 2 OF 2 CLEARED", "never more cleared than flags")
}

func testDebriefClockReadsFirstNameAndMinutes() {
    check(DebriefChrome.clock(first: "Priya", seconds: 42) == "PRIYA · 00:42", "seconds")
    check(DebriefChrome.clock(first: "Priya", seconds: 14 * 60 + 5.9) == "PRIYA · 14:05", "minutes, rounded down")
    check(DebriefChrome.clock(first: "owen", seconds: 75 * 60) == "OWEN · 75:00", "minutes past the hour keep counting")
    check(DebriefChrome.clock(first: "Priya", seconds: -3) == "PRIYA · 00:00", "never negative")
}

func testDebriefSummaryIsTheFirstSentenceAndLinks() {
    // Two parts, so the view truncates the sentence and keeps the link count whole.
    let summary = "Drafted an FR for SCIM group sync. The draft is saved and the issue link is ready."
    check(DebriefChrome.summaryText(summary: summary, fallback: "x") == "DRAFTED AN FR FOR SCIM GROUP SYNC",
          "first sentence, uppercased")
    check(DebriefChrome.summaryText(summary: "Checked the docs.", fallback: "x") == "CHECKED THE DOCS", "no trailing period")
    check(DebriefChrome.summaryText(summary: "Checked v4.62 docs", fallback: "x") == "CHECKED V4.62 DOCS",
          "a dot inside a word is not a sentence end")
    check(DebriefChrome.summaryText(summary: nil, fallback: "Research from Monday's call") == "RESEARCH FROM MONDAY'S CALL",
          "no result falls back to the description")
    check(DebriefChrome.summaryText(summary: "  ", fallback: "") == "", "nothing to say")
    check(DebriefChrome.linkCount(3) == "· 3 LINKS", "the link count")
    check(DebriefChrome.linkCount(1) == "· 1 LINK", "one link")
    check(DebriefChrome.linkCount(0) == nil, "no links, no count")
}

func testDebriefLogCodeCountsLines() {
    check(DebriefChrome.logCode(lines: 3) == "03", "two digits")
    check(DebriefChrome.logCode(lines: 12) == "12", "the mock's code")
    check(DebriefChrome.logCode(lines: 0) == "00", "empty log")
}

func testDebriefFrameUsesTheFlyoutRail() {
    check(DebriefFrame.rail == LCARSSpec.railFlyout, "40 rail")
    check(DebriefFrame.elbowWidth == 84, "rail + 44 inner corner")
    check(LCARSSpec.outerElbow(rail: DebriefFrame.rail) == 28, "outer elbow 28 on a 40 rail")
    check(DebriefFrame.whoWidth == 48, "the log's who-labels match COMMS")
    check(DebriefFrame.leftColumn == 140, "left column")
}

func testDebriefBridgeClearsBothInnerCorners() {
    let r = DebriefFrame.bridgeRange(teamHeight: 230, frameHeight: 400)
    check(r.lowerBound == 22 + 44 + 7, "below the top bar's inner corner: \(r)")
    check(r.upperBound == 230 - 7, "above the TEAM/LOG seam: \(r)")
    let short = DebriefFrame.bridgeRange(teamHeight: 300, frameHeight: 340)
    check(short.upperBound == 340 - 66 - 7, "above the bottom inner corner when TEAM runs low: \(short)")
    let tiny = DebriefFrame.bridgeRange(teamHeight: 60, frameHeight: 200)
    check(tiny.lowerBound == tiny.upperBound, "a degenerate range still yields one point: \(tiny)")
}

func testDebriefPlacementCentersOnTheCard() {
    // TEAM 230 + gap 5 + LOG 165 = 400: the card's center (y 600) lands at the panel's middle, inside TEAM.
    let p = DebriefFrame.place(teamHeight: 230, logWanted: 165, anchorY: 600, bounds: 1060, inset: 0)
    check(p.logHeight == 165, "the log gets what it wants: \(p)")
    check(p.height == 400, "height: \(p)")
    check(p.top == 400, "centered on the card: \(p)")
    check(p.barY == 600, "the bridge meets the card: \(p)")
}

func testDebriefPlacementKeepsTheBridgeInTheTeamPanel() {
    // A long log would put the middle in LOG: the panel moves down so the card meets TEAM.
    let p = DebriefFrame.place(teamHeight: 230, logWanted: 300, anchorY: 600, bounds: 1060, inset: 0)
    check(p.barY == 600, "still meets the card: \(p)")
    check(p.barY - p.top <= 230 - 7, "inside TEAM: \(p)")
    check(p.top == 600 - 223, "moved just enough: \(p)")
    // The backdrop inset pads the frame on every side.
    let padded = DebriefFrame.place(teamHeight: 230, logWanted: 165, anchorY: 300, bounds: 1060, inset: 10)
    check(padded.height == 420 && padded.top == 90, "inset on both ends: \(padded)")
    check(padded.barY == 300, "meets the card: \(padded)")
}

func testDebriefPlacementClampsToTheWindow() {
    let low = DebriefFrame.place(teamHeight: 230, logWanted: 165, anchorY: 1050, bounds: 1060, inset: 0)
    check(low.top == 660, "the panel stays on screen: \(low)")
    check(low.barY == 660 + 223, "the bridge stays in TEAM: \(low)")
    let none = DebriefFrame.place(teamHeight: 230, logWanted: 165, anchorY: nil, bounds: 1060, inset: 0)
    check(none.top == 0, "no card: top: \(none)")
    check(none.barY == 200, "no card: the bridge sits at the middle: \(none)")
}

func testDebriefPlacementGivesTheLogItsMinimum() {
    let p = DebriefFrame.place(teamHeight: 230, logWanted: 30, anchorY: 600, bounds: 1060, inset: 0)
    check(p.logHeight == DebriefFrame.minLog, "room for the LOG panel and its elbow: \(p)")
    check(DebriefFrame.minLog == 66 + 44, "elbow + a 44 rail panel")
    let tight = DebriefFrame.place(teamHeight: 230, logWanted: 900, anchorY: 300, bounds: 600, inset: 10)
    check(tight.height == 600, "never taller than the window: \(tight)")
    check(tight.logHeight == 600 - 20 - 230 - 5, "the log takes what's left: \(tight)")
}

func testDebriefBridgeYMatchesThePlacement() {
    let p = DebriefFrame.place(teamHeight: 230, logWanted: 165, anchorY: 1050, bounds: 1060, inset: 10)
    let y = DebriefFrame.bridgeY(anchorY: 1050, frameTop: p.top + 10, teamHeight: 230, frameHeight: p.height - 20)
    check(y == p.barY, "the shell draws the bridge where the layout put it: \(y) vs \(p)")
    check(DebriefFrame.bridgeY(anchorY: nil, frameTop: 50, teamHeight: 230, frameHeight: 400) == 250, "no card: the middle")
    check(DebriefFrame.bridgeY(anchorY: 0, frameTop: 50, teamHeight: 230, frameHeight: 400) == 50 + 73, "clamped below the top corner")
}
