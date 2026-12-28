import CoreGraphics
import Foundation

let daxPanelHoverTests: [(String, () throws -> Void)] = [
    ("testHoverShowDwellThenVisible", testHoverShowDwellThenVisible),
    ("testHoverSwitchImmediatelyBetweenRows", testHoverSwitchImmediatelyBetweenRows),
    ("testHoverLeaveDelayAndCancelOnReenter", testHoverLeaveDelayAndCancelOnReenter),
    ("testHoverExitWhilePendingShowClears", testHoverExitWhilePendingShowClears),
    ("testHoverDismissClearsEveryPhase", testHoverDismissClearsEveryPhase),
    ("testHoverStaleTimersIgnored", testHoverStaleTimersIgnored),
    ("testHoverCardGeometryAboveRow", testHoverCardGeometryAboveRow),
    ("testHoverCardGeometryFlipsBelowNearTop", testHoverCardGeometryFlipsBelowNearTop),
    ("testHoverCardGeometryClampsHorizontally", testHoverCardGeometryClampsHorizontally),
    ("testHoverCardGeometryClampsWithinVisible", testHoverCardGeometryClampsWithinVisible),
    ("testHoverCardGeometryScalesGapAndMargin", testHoverCardGeometryScalesGapAndMargin),
    ("testMiniElbowPathIsConcave", testMiniElbowPathIsConcave),
    ("testHoverPanelContentColumnAlignment", testHoverPanelContentColumnAlignment),
]

private let hoverA = DaxHoverItem(id: "a", readout: "INFO · 01 · FULL READOUT", elbowLabel: "FYI",
                                  text: "Alpha", tone: .info)
private let hoverB = DaxHoverItem(id: "b", readout: "INFO · 02 · FULL READOUT", elbowLabel: "WARN",
                                  text: "Beta", tone: .warn)
private let hoverC = DaxHoverItem(id: "c", readout: "INFO · 03 · FULL READOUT", elbowLabel: "ALERT",
                                  text: "Gamma", tone: .alert)

func testHoverShowDwellThenVisible() {
    check(abs(DaxHoverStateMachine.showDelay - 0.12) < 1e-9, "show dwell 120 ms")
    check(abs(DaxHoverStateMachine.hideDelay - 0.25) < 1e-9, "hide delay 250 ms")
    var m = DaxHoverStateMachine()
    check(m.phase == .hidden, "starts hidden")

    let t1 = m.enter(hoverA)
    check(t1.phase == .showing(hoverA), "enter waits before showing")
    check(t1.action == .scheduleShow(after: DaxHoverStateMachine.showDelay), "schedules show")

    let t2 = m.showTimerFired(for: hoverA)
    check(t2.phase == .visible(hoverA), "show timer reveals")
    check(t2.action == .none, "nothing else scheduled")
    check(m.visibleItem == hoverA, "visible item")

    let repeatEnter = m.enter(hoverA)
    check(repeatEnter.phase == .visible(hoverA), "re-enter same row keeps it visible")
    check(repeatEnter.action == .none, "no flicker on re-enter")
}

func testHoverSwitchImmediatelyBetweenRows() {
    var m = DaxHoverStateMachine()
    _ = m.enter(hoverA)
    _ = m.showTimerFired(for: hoverA)

    let switched = m.enter(hoverB)
    check(switched.phase == .visible(hoverB), "moving to another overflowing row switches at once")

    // Moving between pending rows restarts the dwell for the new row.
    var pending = DaxHoverStateMachine()
    _ = pending.enter(hoverA)
    let pendingSwitch = pending.enter(hoverB)
    check(pendingSwitch.phase == .showing(hoverB), "pending row switches")
    check(pendingSwitch.action == .scheduleShow(after: DaxHoverStateMachine.showDelay), "dwell restarts for new row")

    // A different row entered while hiding shows immediately and cancels the hide.
    var hiding = DaxHoverStateMachine()
    _ = hiding.enter(hoverA)
    _ = hiding.showTimerFired(for: hoverA)
    _ = hiding.exit(hoverA)
    let revived = hiding.enter(hoverB)
    check(revived.phase == .visible(hoverB), "different row while hiding shows immediately")
    check(revived.action == .cancelTimers, "hide timer cancelled")
}

func testHoverLeaveDelayAndCancelOnReenter() {
    var m = DaxHoverStateMachine()
    _ = m.enter(hoverA)
    _ = m.showTimerFired(for: hoverA)

    let leaving = m.exit(hoverA)
    check(leaving.phase == .hiding(hoverA), "leaving waits before hiding")
    check(leaving.action == .scheduleHide(after: DaxHoverStateMachine.hideDelay), "schedules hide")

    let reenter = m.enter(hoverA)
    check(reenter.phase == .visible(hoverA), "re-entering during grace cancels hide")
    check(reenter.action == .cancelTimers, "hide timer cancelled on re-enter")

    _ = m.exit(hoverA)
    let hidden = m.hideTimerFired(for: hoverA)
    check(hidden.phase == .hidden, "hide timer hides")
    check(hidden.action == .none, "nothing else scheduled")

    let strayExit = m.exit(hoverA)
    check(strayExit.phase == .hidden && strayExit.action == .none, "exit while hidden is ignored")
}

func testHoverExitWhilePendingShowClears() {
    var m = DaxHoverStateMachine()
    _ = m.enter(hoverA)
    let cleared = m.exit(hoverA)
    check(cleared.phase == .hidden, "leaving before dwell completes never shows")
    check(cleared.action == .cancelTimers, "pending show cancelled")

    // A stale exit for another row does nothing.
    let stale = m.enter(hoverA)
    check(stale.phase == .showing(hoverA), "showing again")
    let ignored = m.exit(hoverB)
    check(ignored.phase == .showing(hoverA) && ignored.action == .none, "stale exit ignored")
}

func testHoverDismissClearsEveryPhase() {
    var showing = DaxHoverStateMachine()
    _ = showing.enter(hoverA)
    let d1 = showing.dismiss()
    check(d1.phase == .hidden && d1.action == .cancelTimers, "dismiss from showing")

    var visible = DaxHoverStateMachine()
    _ = visible.enter(hoverA)
    _ = visible.showTimerFired(for: hoverA)
    let d2 = visible.dismiss()
    check(d2.phase == .hidden && d2.action == .cancelTimers, "dismiss from visible")

    var hiding = DaxHoverStateMachine()
    _ = hiding.enter(hoverA)
    _ = hiding.showTimerFired(for: hoverA)
    _ = hiding.exit(hoverA)
    let d3 = hiding.dismiss()
    check(d3.phase == .hidden && d3.action == .cancelTimers, "dismiss from hiding")

    var hidden = DaxHoverStateMachine()
    let d4 = hidden.dismiss()
    check(d4.phase == .hidden && d4.action == .none, "dismiss while hidden is a no-op")
}

func testHoverStaleTimersIgnored() {
    var m = DaxHoverStateMachine()
    _ = m.enter(hoverA)
    let wrongShow = m.showTimerFired(for: hoverB)
    check(wrongShow.phase == .showing(hoverA) && wrongShow.action == .none, "wrong show timer ignored")
    _ = m.exit(hoverA)
    let lateShow = m.showTimerFired(for: hoverA)
    check(lateShow.phase == .hidden && lateShow.action == .none, "late show timer ignored")
    let earlyHide = m.hideTimerFired(for: hoverA)
    check(earlyHide.phase == .hidden && earlyHide.action == .none, "hide timer while hidden ignored")
}

func testHoverCardGeometryAboveRow() {
    let visible = CGRect(x: 0, y: 0, width: 1728, height: 1080)
    let panelContent = CGRect(x: 400, y: 200, width: 600, height: 700)
    let row = CGRect(x: 420, y: 400, width: 500, height: 20)
    let card = CGSize(width: 320, height: 120)
    let f = DaxHoverCardGeometry.frame(anchorRow: row, panelContent: panelContent, cardSize: card,
                                       visible: visible, scale: 1)
    check(f.minX == panelContent.minX, "aligns with panel content column: \(f)")
    check(f.minY == row.maxY + 6, "sits 6 pt above the row: \(f)")
    check(f.size == card, "keeps card size: \(f)")
}

func testHoverCardGeometryFlipsBelowNearTop() {
    let visible = CGRect(x: 0, y: 0, width: 1728, height: 1080)
    let panelContent = CGRect(x: 400, y: 200, width: 600, height: 700)
    let row = CGRect(x: 420, y: 1020, width: 500, height: 20)
    let card = CGSize(width: 320, height: 120)
    let f = DaxHoverCardGeometry.frame(anchorRow: row, panelContent: panelContent, cardSize: card,
                                       visible: visible, scale: 1)
    check(f.maxY == row.minY - 6, "flips below the row near the top of the screen: \(f)")
    check(visible.contains(f), "stays on screen: \(f)")
}

func testHoverCardGeometryClampsHorizontally() {
    let visible = CGRect(x: 0, y: 0, width: 800, height: 900)
    let panelContent = CGRect(x: 700, y: 100, width: 200, height: 600)
    let row = CGRect(x: 710, y: 300, width: 180, height: 20)
    let card = CGSize(width: 320, height: 120)
    let f = DaxHoverCardGeometry.frame(anchorRow: row, panelContent: panelContent, cardSize: card,
                                       visible: visible, scale: 1)
    check(f.maxX <= visible.maxX, "clamped to the right screen edge: \(f)")
    check(f.minX >= visible.minX, "clamped to the left screen edge: \(f)")

    let leftPanel = CGRect(x: 2, y: 100, width: 200, height: 600)
    let leftRow = CGRect(x: 8, y: 300, width: 180, height: 20)
    let g = DaxHoverCardGeometry.frame(anchorRow: leftRow, panelContent: leftPanel, cardSize: card,
                                       visible: visible, scale: 1)
    check(g.minX >= visible.minX + DaxHoverCardGeometry.screenMargin, "margin kept on left: \(g)")
}

func testHoverCardGeometryClampsWithinVisible() {
    let visible = CGRect(x: 0, y: 0, width: 1000, height: 200)
    let panelContent = CGRect(x: 100, y: 0, width: 600, height: 200)
    let row = CGRect(x: 100, y: 90, width: 500, height: 20)
    let card = CGSize(width: 400, height: 300)
    let f = DaxHoverCardGeometry.frame(anchorRow: row, panelContent: panelContent, cardSize: card,
                                       visible: visible, scale: 1)
    check(f.width <= visible.width && f.height <= visible.height, "oversized card clamped to visible: \(f)")
    check(visible.contains(f), "stays strictly inside visible: \(f)")
}

func testHoverCardGeometryScalesGapAndMargin() {
    let visible = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let panelContent = CGRect(x: 600, y: 200, width: 900, height: 900)
    let row = CGRect(x: 620, y: 600, width: 800, height: 25)
    let card = CGSize(width: 400, height: 150)
    let f = DaxHoverCardGeometry.frame(anchorRow: row, panelContent: panelContent, cardSize: card,
                                       visible: visible, scale: 1.25)
    check(f.minY == row.maxY + 6 * 1.25, "gap scales: \(f)")
    check(f.minX == panelContent.minX, "aligns before clamping: \(f)")

    let edgePanel = CGRect(x: 2520, y: 200, width: 40, height: 900)
    let edgeRow = CGRect(x: 2520, y: 600, width: 40, height: 25)
    let g = DaxHoverCardGeometry.frame(anchorRow: edgeRow, panelContent: edgePanel, cardSize: card,
                                       visible: visible, scale: 1.25)
    check(g.maxX <= visible.maxX - DaxHoverCardGeometry.screenMargin * 1.25, "margin scales: \(g)")
}

func testMiniElbowPathIsConcave() {
    let spine = DaxHoverCardMetrics.spine
    let bar = DaxHoverCardMetrics.bar
    let inner = DaxHoverCardMetrics.innerRadius
    let path = DaxMiniElbowPath.cgPath(width: 90, height: 100)
    // Inside the concave inner fillet material just inside the corner.
    check(path.contains(CGPoint(x: spine + 2, y: bar + 2)), "concave fillet contains corner pixel")
    // In the open body region where an inverted convex bulge would protrude.
    check(!path.contains(CGPoint(x: spine + inner - 1, y: bar + inner - 1)), "open body stays outside fillet")
    // Outside the rounded top-left outer corner and bottom-left spine corner.
    check(!path.contains(CGPoint(x: 1, y: 1)), "outer top-left corner is rounded")
    check(!path.contains(CGPoint(x: 1, y: 99)), "bottom-left spine corner is rounded")
}

func testHoverPanelContentColumnAlignment() {
    let win = CGRect(x: 400, y: 50, width: 546, height: 900)
    let col0 = DaxHoverCardGeometry.panelContentColumn(windowFrame: win, railWidth: 72, backdropInset: 0, scale: 1)
    check(col0.minX == 408 && col0.width == 416 && col0.minY == 50 && col0.height == 900,
          "scale 1 no inset: \(col0)")

    let colInset = DaxHoverCardGeometry.panelContentColumn(windowFrame: win, railWidth: 72, backdropInset: 10, scale: 1)
    check(colInset.minX == 418 && colInset.width == 396, "scale 1 inset 10: \(colInset)")

    let scaledWin = CGRect(x: 200, y: 100, width: 546 * 1.25, height: 900 * 1.25)
    let colScaled = DaxHoverCardGeometry.panelContentColumn(windowFrame: scaledWin, railWidth: 72,
                                                            backdropInset: 10, scale: 1.25)
    check(abs(colScaled.minX - (200 + 18 * 1.25)) < 1e-6, "scaled minX: \(colScaled)")
    check(abs(colScaled.width - 396 * 1.25) < 1e-6, "scaled width: \(colScaled)")
}
