import CoreGraphics
import Foundation

let commsSidePanelTests: [(String, () throws -> Void)] = [
    ("testSidePanelFrame", testSidePanelFrame),
    ("testSidePanelMatchesLeftPanelFrame", testSidePanelMatchesLeftPanelFrame),
    ("testRevealDelays", testRevealDelays),
    ("testSidePanelShowStep", testSidePanelShowStep),
    ("testRepeatedShowKeepsOpeningAlive", testRepeatedShowKeepsOpeningAlive),
    ("testSidePanelSectionMetrics", testSidePanelSectionMetrics),
    ("testSixSectionLayoutNaturalMissions", testSixSectionLayoutNaturalMissions),
    ("testSixSectionLayoutConstrainedMissions", testSixSectionLayoutConstrainedMissions),
    ("testSevenSectionLayoutNaturalMissions", testSevenSectionLayoutNaturalMissions),
    ("testSevenSectionLayoutConstrainedMissions", testSevenSectionLayoutConstrainedMissions),
    ("testSevenSectionLayoutLaptopScreenFitsMissionCards", testSevenSectionLayoutLaptopScreenFitsMissionCards),
    ("testDebriefSitsLeftOfPanel", testDebriefSitsLeftOfPanel),
    ("testDebriefNeverCoversPanel", testDebriefNeverCoversPanel),
    ("testDebriefScales", testDebriefScales),
    ("testDebriefVerticalPlacement", testDebriefVerticalPlacement),
    ("testDebriefStaysAboveDock", testDebriefStaysAboveDock),
    ("testDebriefConnectorPlacement", testDebriefConnectorPlacement),
    ("testSidePanelFloatsWhileLive", testSidePanelFloatsWhileLive),
    ("testSidePanelFloatsForTheLinger", testSidePanelFloatsForTheLinger),
    ("testSidePanelLingerStarts", testSidePanelLingerStarts),
    ("testDebriefStartsLingerOnOpenAndAfterTurn", testDebriefStartsLingerOnOpenAndAfterTurn),
    ("testDebriefAndSidePanelFloatTogether", testDebriefAndSidePanelFloatTogether),
    ("testPairFloatsWithPinnedTerminal", testPairFloatsWithPinnedTerminal),
    ("testDaxPanelSitsLeftOfSidePanel", testDaxPanelSitsLeftOfSidePanel),
    ("testDaxPanelNeverCoversSidePanel", testDaxPanelNeverCoversSidePanel),
    ("testDaxPanelScales", testDaxPanelScales),
    ("testDaxPanelDynamicWidth", testDaxPanelDynamicWidth),
]

private let idleStates: [CommsState] = [.standby, .needsApproval([]), .error(CommsProblem(title: "FAULT", fix: nil))]
private let liveStates: [CommsState] = [.listening, .transcribing, .working, .speaking, .awaitingApproval(ask("r1"))]

func testSidePanelSectionMetrics() {
    check(CommsSidePanelMetrics.sections == 7, "sections == 7")
    check(CommsSidePanelMetrics.diagIndex == 4, "diagIndex == 4")
    check(CommsSidePanelMetrics.quickIndex == 5, "quickIndex == 5")
    check(CommsSidePanelMetrics.sysIndex == 6, "sysIndex == 6")
    check(abs(CommsSidePanelMetrics.openDelay(6) - 0.54) < 1e-9, "openDelay(6) == 0.54")
    check(abs(CommsSidePanelMetrics.closeDelay(0) - 0.30) < 1e-9, "closeDelay(0) == 0.30")
    check(abs(CommsSidePanelMetrics.closeDelay(0, total: 6) - 0.25) < 1e-9, "closeDelay(0, total: 6) == 0.25")
    check(CommsSidePanelMetrics.closeDelay(6) == 0, "closeDelay(6) == 0")
    check(abs(CommsSidePanelMetrics.closeTotal - 0.50) < 1e-9, "closeTotal == 0.50")
}

func testSevenSectionLayoutNaturalMissions() {
    let heights = CommsSidePanelLayout.heights(
        boundsHeight: 1080,
        natural: [80, 120, 200, 60, 160, 44, 80],
        spacing: LCARSSpec.panelGap,
        logMinimum: 120,
        divider: LCARSSpec.frameDivider
    )
    let expected: [CGFloat] = [80, 120, 200, 361, 160, 44, 80]
    check(heights == expected, "natural missions with diag: \(heights) != \(expected)")
}

func testSevenSectionLayoutConstrainedMissions() {
    let spacing = LCARSSpec.panelGap, divider = LCARSSpec.frameDivider
    let heights = CommsSidePanelLayout.heights(
        boundsHeight: 680,
        natural: [80, 120, 200, 60, 160, 44, 80],
        spacing: spacing,
        logMinimum: 120,
        divider: divider
    )
    let fixed: CGFloat = 80 + 120 + 160 + 44 + 80
    let gaps = spacing * 5 + divider
    let rest = max(0, 680 - fixed - gaps)
    check(rest == 161, "rest \(rest)")
    check(heights[2] < 200 && heights[3] == 120, "missions shrank and log kept minimum: \(heights)")
    check(heights[2] + heights[3] == rest, "missions + log == rest")
    check(heights[4] == 160, "diag kept natural height")
}

func testSevenSectionLayoutLaptopScreenFitsMissionCards() {
    let spacing = LCARSSpec.panelGap
    let divider = LCARSSpec.frameDivider
    let heights = CommsSidePanelLayout.heights(
        boundsHeight: 1060,
        natural: [199, 304, 400, 60, 155, 38, 110],
        spacing: spacing,
        logMinimum: 72,
        divider: divider,
        diagMinimum: 112,
        missionsFloor: 192
    )
    let used = heights.reduce(0, +) + spacing * 5 + divider
    check(used == 1060, "sum \(used)")
    check(heights[4] < 155 && heights[4] >= 112, "diag shrank to compact range: \(heights[4])")
    check(heights[2] >= 186, "missions kept room for 2 cards: \(heights[2])")
    check(heights[3] == 72, "log kept 72 minimum: \(heights[3])")

    // With 0 missions, DIAG stays at full natural height.
    let idleHeights = CommsSidePanelLayout.heights(
        boundsHeight: 1060,
        natural: [199, 304, 42, 60, 155, 38, 110],
        spacing: spacing,
        logMinimum: 72,
        divider: divider,
        diagMinimum: 112,
        missionsFloor: 192
    )
    check(idleHeights[4] == 155, "idle keeps full diag: \(idleHeights[4])")

    // On a taller display (1409 pt), DIAG stays full even with many missions.
    let tallHeights = CommsSidePanelLayout.heights(
        boundsHeight: 1409,
        natural: [199, 304, 400, 60, 155, 38, 110],
        spacing: spacing,
        logMinimum: 72,
        divider: divider,
        diagMinimum: 112,
        missionsFloor: 192
    )
    check(tallHeights[4] == 155 && tallHeights[2] == 400, "tall keeps full diag and all missions: \(tallHeights)")
}

func testSixSectionLayoutNaturalMissions() {
    let heights = CommsSidePanelLayout.heights(
        boundsHeight: 900,
        natural: [80, 120, 200, 60, 44, 80],
        spacing: LCARSSpec.panelGap,
        logMinimum: 120
    )
    let expected: [CGFloat] = [80, 120, 200, 351, 44, 80]
    check(heights == expected, "natural missions: \(heights) != \(expected)")
}

func testSixSectionLayoutConstrainedMissions() {
    let spacing = LCARSSpec.panelGap
    let heights = CommsSidePanelLayout.heights(
        boundsHeight: 500,
        natural: [80, 120, 200, 60, 44, 80],
        spacing: spacing,
        logMinimum: 120
    )
    let header: CGFloat = 80, voice: CGFloat = 120, quick: CGFloat = 44, sys: CGFloat = 80
    let rest = max(0, 500 - header - voice - quick - sys - spacing * 5)
    check(rest == 151, "rest \(rest)")
    check(heights[2] < 200 && heights[3] == 120, "missions shrank and log kept minimum: \(heights)")
    check(heights[2] + heights[3] == rest, "missions + log == rest")
}

func testSidePanelFloatsWhileLive() {
    typealias F = CommsSidePanelFloat
    let now = Date(timeIntervalSince1970: 1_000)
    for state in liveStates {
        check(F.floats(state: state, isOpen: true, lingerUntil: nil, now: now), "\(state.label): not in front while live")
        check(!F.floats(state: state, isOpen: false, lingerUntil: now + 8, now: now), "\(state.label): hidden panel floats")
    }
    for state in idleStates {
        check(!F.floats(state: state, isOpen: true, lingerUntil: nil, now: now), "\(state.label): floats with no linger")
    }
}

func testSidePanelFloatsForTheLinger() {
    typealias F = CommsSidePanelFloat
    let now = Date(timeIntervalSince1970: 1_000)
    for state in idleStates {
        check(F.floats(state: state, isOpen: true, lingerUntil: now + 8, now: now), "\(state.label): dropped during the linger")
        check(F.floats(state: state, isOpen: true, lingerUntil: now + 8, now: now + 7.9), "\(state.label): dropped before the deadline")
        check(!F.floats(state: state, isOpen: true, lingerUntil: now + 8, now: now + 8), "\(state.label): floats at the deadline")
        check(!F.floats(state: state, isOpen: true, lingerUntil: now + 8, now: now + 60), "\(state.label): floats after the linger")
        check(!F.floats(state: state, isOpen: false, lingerUntil: now + 8, now: now), "\(state.label): hidden panel lingers")
    }
}

func testSidePanelLingerStarts() {
    typealias F = CommsSidePanelFloat
    let working = CommsState.working, standby = CommsState.standby
    let fault = CommsState.error(CommsProblem(title: "FAULT", fix: nil))
    // Opened while idle: DOCK, the menu, the status line.
    for state in idleStates {
        check(F.startsLinger(wasOpen: false, isOpen: true, previous: state, state: state), "\(state.label): opened idle, no linger")
    }
    // Her turn ended while it's out, however it ended.
    for state in idleStates {
        check(F.startsLinger(wasOpen: true, isOpen: true, previous: .speaking, state: state), "speaking → \(state.label): no linger")
    }
    check(F.startsLinger(wasOpen: true, isOpen: true, previous: standby, state: fault), "a fault from standby: no linger")
    // Nothing to linger for: live, hidden, or nothing changed (a repeat sync, a move).
    for state in liveStates {
        check(!F.startsLinger(wasOpen: false, isOpen: true, previous: standby, state: state), "\(state.label): live opening lingers")
        check(!F.startsLinger(wasOpen: true, isOpen: true, previous: standby, state: state), "\(state.label): turn start lingers")
    }
    check(!F.startsLinger(wasOpen: true, isOpen: false, previous: working, state: standby), "hidden: lingers")
    check(!F.startsLinger(wasOpen: false, isOpen: false, previous: working, state: standby), "turn ended while hidden: lingers")
    check(!F.startsLinger(wasOpen: true, isOpen: true, previous: standby, state: standby), "repeat: lingers again")
}

func testDebriefStartsLingerOnOpenAndAfterTurn() {
    typealias F = CommsSidePanelFloat
    check(F.debriefStartsLinger(wasOpen: false, isOpen: true, previous: .standby, state: .standby), "opened idle")
    check(F.debriefStartsLinger(wasOpen: true, isOpen: true, previous: .speaking, state: .standby), "speaking -> standby")
    check(F.debriefStartsLinger(wasOpen: true, isOpen: true, previous: .working, state: .error("x")), "working -> error")
    check(!F.debriefStartsLinger(wasOpen: true, isOpen: true, previous: .standby, state: .standby), "repeat standby")
    check(!F.debriefStartsLinger(wasOpen: false, isOpen: true, previous: .standby, state: .listening), "opened live")
    check(!F.debriefStartsLinger(wasOpen: true, isOpen: false, previous: .speaking, state: .standby), "closed")
}

func testDebriefAndSidePanelFloatTogether() {
    typealias F = CommsSidePanelFloat
    let now = Date(timeIntervalSince1970: 1_000)
    check(F.debriefFloats(isOpen: true, state: .speaking, lingerUntil: nil, now: now), "live debrief floats")
    check(F.debriefFloats(isOpen: true, state: .standby, lingerUntil: now + 8, now: now + 7), "lingering debrief floats")
    check(!F.debriefFloats(isOpen: true, state: .standby, lingerUntil: now + 8, now: now + 8), "expired debrief drops")
    check(!F.debriefFloats(isOpen: false, state: .speaking, lingerUntil: now + 8, now: now), "closed debrief never floats")
}

func testPairFloatsWithPinnedTerminal() {
    typealias F = CommsSidePanelFloat
    check(!F.pairFloats(sideFloats: false, debriefFloats: false, opsFloats: false, focusFloats: false, terminalPinned: false),
          "nothing floating")
    check(F.pairFloats(sideFloats: false, debriefFloats: false, opsFloats: false, focusFloats: false, terminalPinned: true),
          "a pinned TUI keeps the pair floating")
    check(F.pairFloats(sideFloats: true, debriefFloats: false, opsFloats: false, focusFloats: false, terminalPinned: false),
          "any floating surface keeps the pair floating")
    check(F.pairFloats(sideFloats: false, debriefFloats: false, opsFloats: false, focusFloats: true, terminalPinned: false),
          "focus alone keeps the pair floating")
}

func testSidePanelShowStep() {
    let vis = CGRect(x: 0, y: 80, width: 1728, height: 1000)
    let here = CommsSidePanelPlacement(frame: CommsSidePanelMetrics.frame(in: vis, scale: 1), scale: 1)
    let bigger = CommsSidePanelPlacement(frame: CommsSidePanelMetrics.frame(in: vis, scale: 1.25), scale: 1.25)
    let otherScreen = CommsSidePanelPlacement(frame: CommsSidePanelMetrics.frame(in: vis.offsetBy(dx: 1728, dy: 0), scale: 1), scale: 1)
    typealias P = CommsSidePanelPlacement
    check(P.step(visible: false, last: nil, next: here) == .orderIn, "first show orders it in")
    check(P.step(visible: false, last: here, next: here) == .orderIn, "ordered out since: orders it in again")
    check(P.step(visible: true, last: here, next: here) == .keep, "same place while out (or closing): nothing to do")
    check(P.step(visible: true, last: here, next: bigger) == .reframe, "new scale: re-frames")
    check(P.step(visible: true, last: here, next: otherScreen) == .reframe, "new screen: re-frames")
    let sameFrameNewScale = CommsSidePanelPlacement(frame: here.frame, scale: 2)
    check(P.step(visible: true, last: here, next: sameFrameNewScale) == .reframe, "scale alone counts")
}

func testRepeatedShowKeepsOpeningAlive() {
    check(CommsSidePanelOpening.shouldCancel(wasRevealed: false),
          "a fresh show supersedes stale grow work")
    check(!CommsSidePanelOpening.shouldCancel(wasRevealed: true),
          "a repeated layout/show must not cancel the pending grow")
}

func testSidePanelFrame() {
    let vis = CGRect(x: 0, y: 80, width: 1728, height: 1000)
    check(CommsSidePanelMetrics.frame(in: vis, scale: 1) == CGRect(x: 1728 - 14 - 360, y: 80 + 14, width: 360, height: 1000 - 6 - 14), "scale 1")
    let big = CommsSidePanelMetrics.frame(in: CGRect(x: 0, y: 0, width: 600, height: 500), scale: 2)
    check(big.minX >= 0 && big.maxX <= 600 && big.minY >= 0 && big.maxY <= 500, "left the screen: \(big)")
}

func testSidePanelMatchesLeftPanelFrame() {
    let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    let visible = CGRect(x: 0, y: 80, width: 1728, height: 1000) // Dock at bottom (80), menu bar at top (37)
    let f = CommsSidePanelMetrics.frame(screen: screen, visible: visible, width: 360, margin: 14, top: 6, bottom: 14, scale: 1.1)
    let expectedY = screen.minY + 14
    let expectedH = visible.maxY - 6 - expectedY
    check(f.minY == expectedY && f.height == expectedH && f.width == 360 * 1.1 && f.maxX == visible.maxX - 14, "frame \(f)")
}

func testRevealDelays() {
    check(CommsSidePanelMetrics.openDelay(0) == 0 && abs(CommsSidePanelMetrics.openDelay(6) - 0.54) < 1e-9, "open stagger")
    check(abs(CommsSidePanelMetrics.closeDelay(0) - 0.30) < 1e-9 && CommsSidePanelMetrics.closeDelay(6) == 0, "close order")
    check(abs(CommsSidePanelMetrics.closeTotal - 0.50) < 1e-9, "close total")
}

func testDebriefSitsLeftOfPanel() {
    let visible = CGRect(x: 0, y: 0, width: 1728, height: 1080)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1)
    let f = DebriefMetrics.frame(panel: panel, visible: visible, scale: 1)
    check(f.maxX == panel.minX && f.width == DebriefMetrics.windowWidth && f.minY == panel.minY && f.height == panel.height, "frame \(f)")
}

func testDebriefNeverCoversPanel() {
    let visible = CGRect(x: 0, y: 0, width: 800, height: 900)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1)
    let f = DebriefMetrics.frame(panel: panel, visible: visible, scale: 1)
    check(f.maxX <= panel.minX && f.minX >= visible.minX + CommsSidePanelMetrics.right, "frame \(f)")
}

func testDebriefScales() {
    let visible = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1.25)
    check(DebriefMetrics.frame(panel: panel, visible: visible, scale: 1.25).width == DebriefMetrics.windowWidth * 1.25, "scaled")
}

func testDebriefVerticalPlacement() {
    check(DebriefMetrics.panelTop(anchorY: 500, height: 300, in: 1000) == 350, "centered on anchor")
    check(DebriefMetrics.panelTop(anchorY: 50, height: 300, in: 1000) == 0, "clamped to top")
    check(DebriefMetrics.panelTop(anchorY: 950, height: 300, in: 1000) == 700, "clamped to bottom")
    check(DebriefMetrics.panelTop(anchorY: 500, height: 1000, in: 1000) == 0, "full height")
}

func testDebriefStaysAboveDock() {
    let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    let visible = CGRect(x: 0, y: 78, width: 1728, height: 1002)
    let panel = CommsSidePanelMetrics.frame(screen: screen, visible: visible, width: 360,
                                            margin: 14, top: 6, bottom: 14, scale: 1)
    check(panel.minY == 14 && panel.minY < visible.minY, "panel \(panel)")
    let f = DebriefMetrics.frame(panel: panel, visible: visible, scale: 1)
    check(f.minY == visible.minY && f.maxY == panel.maxY && f.maxX == panel.minX, "frame \(f)")
}

func testDebriefConnectorPlacement() {
    let elbow = LCARSSpec.outerElbow(rail: LCARSSpec.railColumn)
    let spacing = LCARSSpec.panelGap
    let half = DebriefMetrics.barHeight / 2
    let topHit = DebriefMetrics.connectorPlacement(anchorY: 120, topHeight: 240, panelHeight: 600,
                                                  boundsHeight: 900, spacing: spacing)
    check(topHit.useTopRail && topHit.barY >= topHit.top + elbow && topHit.barY <= topHit.top + 240 - half,
          "top hit \(topHit)")

    let logHit = DebriefMetrics.connectorPlacement(anchorY: 500, topHeight: 240, panelHeight: 900,
                                                  boundsHeight: 900, spacing: spacing)
    check(!logHit.useTopRail && logHit.barY == 500, "log hit \(logHit)")

    let seamHit = DebriefMetrics.connectorPlacement(anchorY: 242, topHeight: 240, panelHeight: 900,
                                                   boundsHeight: 900, spacing: spacing)
    check((seamHit.barY <= seamHit.top + 240 - half || seamHit.barY >= seamHit.top + 240 + spacing + half)
        && seamHit.useTopRail == (seamHit.barY < seamHit.top + 240), "seam hit \(seamHit)")

    let nearTop = DebriefMetrics.connectorPlacement(anchorY: 10, topHeight: 240, panelHeight: 900,
                                                   boundsHeight: 900, spacing: spacing)
    check(nearTop.barY >= nearTop.top + elbow, "near top \(nearTop)")
}

func testDaxPanelSitsLeftOfSidePanel() {
    let visible = CGRect(x: 0, y: 0, width: 1728, height: 1080)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1)
    let f = DaxPanelMetrics.frame(panel: panel, visible: visible, scale: 1)
    check(f.maxX == panel.minX && f.width == DaxPanelMetrics.windowWidth && f.minY == panel.minY && f.height == panel.height,
          "frame \(f)")
    check(DaxPanelMetrics.windowWidth == 546, "window width \(DaxPanelMetrics.windowWidth)")
}

func testDaxPanelNeverCoversSidePanel() {
    let visible = CGRect(x: 0, y: 0, width: 800, height: 900)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1)
    let f = DaxPanelMetrics.frame(panel: panel, visible: visible, scale: 1)
    check(f.maxX <= panel.minX && f.minX >= visible.minX + CommsSidePanelMetrics.right, "frame \(f)")
}

func testDaxPanelScales() {
    let visible = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1.25)
    check(DaxPanelMetrics.frame(panel: panel, visible: visible, scale: 1.25).width == DaxPanelMetrics.windowWidth * 1.25,
          "scaled")
}

func testDaxPanelDynamicWidth() {
    check(DaxPanelMetrics.maxWidth == 1040, "max width is double 520: \(DaxPanelMetrics.maxWidth)")
    let visible = CGRect(x: 0, y: 0, width: 1728, height: 1080)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1)

    let wider = DaxPanelMetrics.frame(panel: panel, visible: visible, scale: 1, panelWidth: 700)
    check(wider.maxX == panel.minX && wider.width == 700 + DaxPanelMetrics.connector, "custom width: \(wider)")
    check(wider.minY == panel.minY && wider.height == panel.height, "vertical frame unchanged")

    let minimum = DaxPanelMetrics.frame(panel: panel, visible: visible, scale: 1, panelWidth: 100)
    check(minimum.width == DaxPanelMetrics.windowWidth, "clamped to 520 minimum: \(minimum)")

    let maximum = DaxPanelMetrics.frame(panel: panel, visible: visible, scale: 1, panelWidth: 2000)
    check(maximum.width == DaxPanelMetrics.maxWidth + DaxPanelMetrics.connector, "clamped to 1040 maximum: \(maximum)")

    // Narrow screens clamp the window as before, even at max width.
    let narrow = CGRect(x: 0, y: 0, width: 800, height: 900)
    let narrowPanel = CommsSidePanelMetrics.frame(in: narrow, scale: 1)
    let clamped = DaxPanelMetrics.frame(panel: narrowPanel, visible: narrow, scale: 1, panelWidth: 1040)
    check(clamped.maxX == narrowPanel.minX && clamped.minX >= narrow.minX + CommsSidePanelMetrics.right,
          "narrow screen clamp: \(clamped)")

    let big = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let bigPanel = CommsSidePanelMetrics.frame(in: big, scale: 1.25)
    let scaled = DaxPanelMetrics.frame(panel: bigPanel, visible: big, scale: 1.25, panelWidth: 700)
    check(scaled.width == (700 + DaxPanelMetrics.connector) * 1.25, "custom width scales: \(scaled)")
}
