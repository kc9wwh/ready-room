import CoreGraphics
import Foundation

let commsSidePanelTests: [(String, () throws -> Void)] = [
    ("testSidePanelFrame", testSidePanelFrame),
    ("testRevealDelays", testRevealDelays),
    ("testSidePanelShowStep", testSidePanelShowStep),
    ("testDebriefSitsLeftOfPanel", testDebriefSitsLeftOfPanel),
    ("testDebriefNeverCoversPanel", testDebriefNeverCoversPanel),
    ("testDebriefScales", testDebriefScales),
    ("testSidePanelFloatsWhileLive", testSidePanelFloatsWhileLive),
    ("testSidePanelFloatsForTheLinger", testSidePanelFloatsForTheLinger),
    ("testSidePanelLingerStarts", testSidePanelLingerStarts),
]

private let idleStates: [CommsState] = [.standby, .needsApproval([]), .error(CommsProblem(title: "FAULT", fix: nil))]
private let liveStates: [CommsState] = [.listening, .transcribing, .working, .speaking, .awaitingApproval(ask("r1"))]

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

func testSidePanelFrame() {
    let vis = CGRect(x: 0, y: 80, width: 1728, height: 1000)
    check(CommsSidePanelMetrics.frame(in: vis, scale: 1) == CGRect(x: 1728 - 14 - 390, y: 80 + 14, width: 390, height: 1000 - 6 - 14), "scale 1")
    let big = CommsSidePanelMetrics.frame(in: CGRect(x: 0, y: 0, width: 600, height: 500), scale: 2)
    check(big.minX >= 0 && big.maxX <= 600 && big.minY >= 0 && big.maxY <= 500, "left the screen: \(big)")
}

func testRevealDelays() {
    check(CommsSidePanelMetrics.openDelay(0) == 0 && abs(CommsSidePanelMetrics.openDelay(4) - 0.36) < 1e-9, "open stagger")
    check(abs(CommsSidePanelMetrics.closeDelay(0) - 0.2) < 1e-9 && CommsSidePanelMetrics.closeDelay(4) == 0, "close order")
    check(abs(CommsSidePanelMetrics.closeTotal - 0.4) < 1e-9, "close total")
}

func testDebriefSitsLeftOfPanel() {
    let visible = CGRect(x: 0, y: 0, width: 1728, height: 1080)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1)
    let f = DebriefMetrics.frame(panel: panel, visible: visible, scale: 1)
    check(f.maxX == panel.minX && f.width == 585 && f.minY == panel.minY && f.height == panel.height, "frame \(f)")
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
    check(DebriefMetrics.frame(panel: panel, visible: visible, scale: 1.25).width == 585 * 1.25, "scaled")
}
