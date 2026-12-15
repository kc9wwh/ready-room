import CoreGraphics
import Foundation

let popoutLayoutTests: [(String, () throws -> Void)] = [
    ("testPopoutLayoutSingleLeftAndRight", testPopoutLayoutSingleLeftAndRight),
    ("testPopoutLayoutStacksVerticallyInLaneZero", testPopoutLayoutStacksVerticallyInLaneZero),
    ("testPopoutLayoutShrinksHeightsBeforeOpeningLaneOne", testPopoutLayoutShrinksHeightsBeforeOpeningLaneOne),
    ("testPopoutLayoutOpensLaneOneWhenVerticalRoomIsShort", testPopoutLayoutOpensLaneOneWhenVerticalRoomIsShort),
    ("testPopoutLayoutShrinksWidthsAcrossTwoSidedLanes", testPopoutLayoutShrinksWidthsAcrossTwoSidedLanes),
    ("testPopoutLayoutSlidesInwardAndReExpandsOnClose", testPopoutLayoutSlidesInwardAndReExpandsOnClose),
    ("testPopoutLayoutRefusesWhenTrulyNoRoomRemains", testPopoutLayoutRefusesWhenTrulyNoRoomRemains),
    ("testPopoutLayoutHybridConnectors", testPopoutLayoutHybridConnectors),
    ("testPopoutLayoutRespectsScaleAndAlignments", testPopoutLayoutRespectsScaleAndAlignments),
    ("testPopoutLayoutSixPopoutsNeverOverlap", testPopoutLayoutSixPopoutsNeverOverlap),
    ("testPopoutCoordinatorMaintainsLanesAndOverflowFlash", testPopoutCoordinatorMaintainsLanesAndOverflowFlash),
    ("testDebriefPopoutWindowFramePadding", testDebriefPopoutWindowFramePadding),
]

private let standardStrip = CGRect(x: 374, y: 14, width: 1440, height: 1000)

private func req(_ id: PopoutID, side: PopoutSide, anchorY: CGFloat, pref: CGSize, min: CGSize,
                 align: PopoutAnchorAlign = .center, lane: Int? = nil, order: Int = 0) -> PopoutSpec {
    PopoutSpec(id: id, side: side, anchorY: anchorY, preferredSize: pref, minSize: min,
               anchorAlign: align, preferredLane: lane, order: order)
}

private func assertNoOverlap(_ slots: [PopoutSlot], in strip: CGRect, file: String = #fileID, line: Int = #line) {
    for slot in slots {
        check(slot.rect.minX >= strip.minX - 0.5 && slot.rect.maxX <= strip.maxX + 0.5
              && slot.rect.minY >= strip.minY - 0.5 && slot.rect.maxY <= strip.maxY + 0.5,
              "slot \(slot.id) out of strip \(strip): \(slot.rect)", file: file, line: line)
    }
    for i in 0..<slots.count {
        for j in (i + 1)..<slots.count {
            let a = slots[i].rect, b = slots[j].rect
            check(!a.intersects(b), "overlap between \(slots[i].id) (\(a)) and \(slots[j].id) (\(b))",
                  file: file, line: line)
        }
    }
}

func testPopoutLayoutSingleLeftAndRight() {
    let left = req(.todo, side: .left, anchorY: 320, pref: CGSize(width: 374, height: 400),
                   min: CGSize(width: 300, height: 240), order: 1)
    let right = req(.debrief, side: .right, anchorY: 600, pref: CGSize(width: 585, height: 640),
                    min: CGSize(width: 400, height: 300), order: 2)
    let res = PopoutLayout.solve(requests: [left, right], strip: standardStrip, scale: 1)
    check(res.accepted, "both should fit")
    guard let l = res.slots[.todo], let r = res.slots[.debrief] else {
        check(false, "missing slots")
        return
    }
    check(l.lane == 0 && r.lane == 0, "lanes: \(l.lane), \(r.lane)")
    check(abs(l.rect.minX - (standardStrip.minX + LCARSSpec.bridgeGap)) < 0.5, "left minX: \(l.rect)")
    check(abs(r.rect.maxX - (standardStrip.maxX - LCARSSpec.bridgeGap)) < 0.5, "right maxX: \(r.rect)")
    check(l.rect.size == CGSize(width: 374, height: 400), "left size: \(l.rect.size)")
    check(r.rect.size == CGSize(width: 585, height: 640), "right size: \(r.rect.size)")
    check(l.connector == .full(length: LCARSSpec.bridgeGap), "left connector: \(l.connector)")
    check(r.connector == .full(length: LCARSSpec.bridgeGap), "right connector: \(r.connector)")
    assertNoOverlap([l, r], in: standardStrip)
}

func testPopoutLayoutStacksVerticallyInLaneZero() {
    let wx = req(.weather, side: .left, anchorY: 820, pref: CGSize(width: 416, height: 460),
                 min: CGSize(width: 320, height: 260), order: 1)
    let todo = req(.todo, side: .left, anchorY: 260, pref: CGSize(width: 374, height: 400),
                   min: CGSize(width: 300, height: 240), order: 2)
    let ops = req(.daxOps, side: .right, anchorY: 780, pref: CGSize(width: 520, height: 420),
                  min: CGSize(width: 360, height: 240), order: 3)
    let tui = req(.terminal, side: .right, anchorY: 220, pref: CGSize(width: 840, height: 480),
                  min: CGSize(width: 420, height: 260), order: 4)
    let res = PopoutLayout.solve(requests: [wx, todo, ops, tui], strip: standardStrip, scale: 1)
    check(res.accepted, "all 4 should fit in lane 0 on each side")
    guard let sWx = res.slots[.weather], let sTodo = res.slots[.todo],
          let sOps = res.slots[.daxOps], let sTui = res.slots[.terminal] else {
        check(false, "missing slots")
        return
    }
    check(sWx.lane == 0 && sTodo.lane == 0 && sOps.lane == 0 && sTui.lane == 0, "expected all in lane 0")
    check(sWx.rect.minY >= sTodo.rect.maxY + 13.5, "weather above todo: wx=\(sWx.rect), todo=\(sTodo.rect)")
    check(sOps.rect.minY >= sTui.rect.maxY + 13.5, "ops above tui: ops=\(sOps.rect), tui=\(sTui.rect)")
    assertNoOverlap([sWx, sTodo, sOps, sTui], in: standardStrip)
}

func testPopoutLayoutShrinksHeightsBeforeOpeningLaneOne() {
    // Strip height 820, preferred 492 + 400 + 14 = 906 -> 806/892 ~= 90.4% >= 80%, so stays in Lane 0 and shrinks vertically!
    let compactStrip = CGRect(x: 374, y: 14, width: 1400, height: 820)
    let wx = req(.weather, side: .left, anchorY: 660, pref: CGSize(width: 416, height: 492),
                 min: CGSize(width: 320, height: 260), lane: 0, order: 1)
    let todo = req(.todo, side: .left, anchorY: 200, pref: CGSize(width: 374, height: 400),
                   min: CGSize(width: 300, height: 240), lane: nil, order: 2)
    let res = PopoutLayout.solve(requests: [wx, todo], strip: compactStrip, scale: 1)
    check(res.accepted, "should pack into Lane 0 with vertical shrink")
    guard let sWx = res.slots[.weather], let sTodo = res.slots[.todo] else {
        check(false, "missing slots")
        return
    }
    check(sWx.lane == 0 && sTodo.lane == 0, "expected vertical shrink in lane 0, got lanes \(sWx.lane), \(sTodo.lane)")
    check(sWx.rect.height < 492 && sWx.rect.height >= 260, "weather shrunk height: \(sWx.rect.height)")
    check(sTodo.rect.height < 400 && sTodo.rect.height >= 240, "todo shrunk height: \(sTodo.rect.height)")
    assertNoOverlap([sWx, sTodo], in: compactStrip)
}

func testPopoutLayoutOpensLaneOneWhenVerticalRoomIsShort() {
    // Weather (492) + Todo (400) + Plex (440) cannot fit in height 900 at >= 80%; Plex opens Lane 1, leaving Weather & Todo in Lane 0!
    let strip = CGRect(x: 374, y: 14, width: 1200, height: 900)
    let wx = req(.weather, side: .left, anchorY: 700, pref: CGSize(width: 416, height: 492),
                 min: CGSize(width: 320, height: 260), lane: 0, order: 1)
    let todo = req(.todo, side: .left, anchorY: 280, pref: CGSize(width: 374, height: 400),
                   min: CGSize(width: 300, height: 240), lane: 0, order: 2)
    let plex = req(.plex, side: .left, anchorY: 160, pref: CGSize(width: 380, height: 440),
                   min: CGSize(width: 300, height: 240), lane: nil, order: 3)
    let res = PopoutLayout.solve(requests: [wx, todo, plex], strip: strip, scale: 1)
    check(res.accepted, "plex should open Lane 1")
    guard let sWx = res.slots[.weather], let sTodo = res.slots[.todo], let sPlex = res.slots[.plex] else {
        check(false, "missing slots")
        return
    }
    check(sWx.lane == 0 && sTodo.lane == 0, "existing popouts stayed in Lane 0")
    check(sPlex.lane == 1, "plex should open Lane 1, got \(sPlex.lane)")
    check(sPlex.rect.minX > max(sWx.rect.maxX, sTodo.rect.maxX), "plex right of lane 0")
    assertNoOverlap([sWx, sTodo, sPlex], in: strip)
}

func testPopoutLayoutShrinksWidthsAcrossTwoSidedLanes() {
    // Strip width 1400: L0 (416) + L1 (380) + R1 (520) + R0 (585) = 1901 pref > 1400, mins = 320+300+360+400 = 1380 -> wait add gaps:
    // Let strip width be 1560: mins + 4*26 + 18 = 1380 + 122 = 1502 <= 1560 < 1901 + 122 = 2023.
    let strip = CGRect(x: 374, y: 14, width: 1560, height: 900)
    let wx = req(.weather, side: .left, anchorY: 680, pref: CGSize(width: 416, height: 492),
                 min: CGSize(width: 320, height: 260), lane: 0, order: 1)
    let todo = req(.todo, side: .left, anchorY: 240, pref: CGSize(width: 374, height: 400),
                   min: CGSize(width: 300, height: 240), lane: 0, order: 2)
    let plex = req(.plex, side: .left, anchorY: 150, pref: CGSize(width: 380, height: 440),
                   min: CGSize(width: 300, height: 240), lane: 1, order: 3)
    let debrief = req(.debrief, side: .right, anchorY: 640, pref: CGSize(width: 585, height: 640),
                      min: CGSize(width: 400, height: 300), lane: 0, order: 4)
    let tui = req(.terminal, side: .right, anchorY: 160, pref: CGSize(width: 840, height: 560),
                  min: CGSize(width: 420, height: 260), lane: nil, order: 5)
    //Wait: debrief (640) + tui (560) > 900 height so tui opens R1 if R0 doesn't fit comfortably.
    let res = PopoutLayout.solve(requests: [wx, todo, plex, debrief, tui], strip: strip, scale: 1)
    check(res.accepted, "two-sided lanes should shrink horizontally and fit")
    let slots = Array(res.slots.values)
    check(slots.count == 5, "all 5 placed")
    for s in slots {
        let reqSpec = [wx, todo, plex, debrief, tui].first { $0.id == s.id }!
        check(s.rect.width >= reqSpec.minSize.width - 0.5 && s.rect.width <= reqSpec.preferredSize.width + 0.5,
              "\(s.id) width \(s.rect.width) out of bounds")
    }
    assertNoOverlap(slots, in: strip)
}

func testPopoutLayoutSlidesInwardAndReExpandsOnClose() {
    let strip = CGRect(x: 374, y: 14, width: 820, height: 520)
    let wx = req(.weather, side: .left, anchorY: 400, pref: CGSize(width: 416, height: 420),
                 min: CGSize(width: 320, height: 260), lane: 0, order: 1)
    let plex = req(.plex, side: .left, anchorY: 140, pref: CGSize(width: 380, height: 420),
                   min: CGSize(width: 300, height: 240), lane: nil, order: 2)
    let withBoth = PopoutLayout.solve(requests: [wx, plex], strip: strip, scale: 1)
    check(withBoth.accepted, "both open side-by-side")
    guard let plexL1 = withBoth.slots[.plex] else { check(false, "missing plex"); return }
    check(plexL1.lane == 1, "plex in lane 1: \(plexL1.lane)")
    check(plexL1.rect.width < 380, "width shrank to fit strip 820: \(plexL1.rect.width)")

    // Close Weather (Lane 0) -> Plex keeps old preferredLane 1, should compact inward to Lane 0 and re-expand to 380!
    let plexAfter = req(.plex, side: .left, anchorY: 140, pref: CGSize(width: 380, height: 420),
                        min: CGSize(width: 300, height: 240), lane: 1, order: 2)
    let afterClose = PopoutLayout.solve(requests: [plexAfter], strip: strip, scale: 1)
    check(afterClose.accepted, "remaining popout fits")
    guard let plexL0 = afterClose.slots[.plex] else { check(false, "missing plex after close"); return }
    check(plexL0.lane == 0, "slid inward to lane 0, got \(plexL0.lane)")
    check(abs(plexL0.rect.width - 380) < 0.5, "re-expanded to preferred width: \(plexL0.rect.width)")
    check(abs(plexL0.rect.minX - (strip.minX + LCARSSpec.bridgeGap)) < 0.5, "aligned to lane 0 minX")
}

func testPopoutLayoutRefusesWhenTrulyNoRoomRemains() {
    let tinyStrip = CGRect(x: 374, y: 14, width: 650, height: 500)
    let wx = req(.weather, side: .left, anchorY: 360, pref: CGSize(width: 416, height: 380),
                 min: CGSize(width: 320, height: 260), lane: 0, order: 1)
    let todo = req(.todo, side: .left, anchorY: 160, pref: CGSize(width: 374, height: 360),
                   min: CGSize(width: 300, height: 260), lane: nil, order: 2)
    // Neither vertical (260+260+14=534 > 500) nor horizontal (320+300+52+14=686 > 650) fits!
    let res = PopoutLayout.solve(requests: [wx, todo], strip: tinyStrip, scale: 1)
    check(!res.accepted && res.slots.isEmpty, "must refuse when min sizes cannot fit: \(res)")
}

func testPopoutLayoutHybridConnectors() {
    // Left side: Weather (Lane 0, top) and Todo (Lane 0, bottom) leave middle clear, while Plex (Lane 1)
    // tests both clear corridor and blocked corridor, plus vertically shifted panel.
    let strip = CGRect(x: 374, y: 14, width: 1200, height: 960)
    let todo = req(.todo, side: .left, anchorY: 220, pref: CGSize(width: 374, height: 400),
                   min: CGSize(width: 300, height: 240), lane: 0, order: 1)
    // 1. Blocked Lane 1: Plex anchorY=200 sits directly behind Todo (y=20..420) -> .stubAndCap
    let plexBlocked = req(.plex, side: .left, anchorY: 200, pref: CGSize(width: 380, height: 440),
                          min: CGSize(width: 300, height: 240), lane: 1, order: 2)
    let blockedRes = PopoutLayout.solve(requests: [todo, plexBlocked], strip: strip, scale: 1)
    check(blockedRes.accepted, "blocked case fits")
    check(blockedRes.slots[.todo]?.connector == .full(length: LCARSSpec.bridgeGap), "lane 0 full")
    check(blockedRes.slots[.plex]?.connector == .stubAndCap,
          "blocked lane 1 should be stubAndCap, got \(String(describing: blockedRes.slots[.plex]?.connector))")

    // 2. Clear Lane 1: Comms anchorY=700 sits well above Todo (y=20..420) -> .full spanning across!
    let commsClear = req(.comms, side: .left, anchorY: 700, pref: CGSize(width: 380, height: 320),
                         min: CGSize(width: 300, height: 220), lane: 1, order: 3)
    let clearRes = PopoutLayout.solve(requests: [todo, commsClear], strip: strip, scale: 1)
    check(clearRes.accepted, "clear corridor fits")
    if let c = clearRes.slots[.comms] {
        let expectedLen = c.rect.minX - strip.minX
        check(c.connector == .full(length: expectedLen),
              "clear lane 1 should get full bridge length \(expectedLen), got \(c.connector)")
    } else {
        check(false, "missing comms slot")
    }

    // 3. Vertically shifted Lane 1 (anchorY near bottom 40, pushed up above bottom edge or by another Lane 1 panel so anchorY misses rect) -> .stubAndCap
    let plexTop = req(.plex, side: .left, anchorY: 720, pref: CGSize(width: 380, height: 460),
                      min: CGSize(width: 300, height: 320), lane: 1, order: 2)
    let commsBottom = req(.comms, side: .left, anchorY: 480, pref: CGSize(width: 380, height: 440),
                          min: CGSize(width: 300, height: 360), lane: 1, order: 3)
    let shiftedRes = PopoutLayout.solve(requests: [todo, plexTop, commsBottom], strip: strip, scale: 1)
    check(shiftedRes.accepted, "two lane-1 panels fit")
    if let topSlot = shiftedRes.slots[.plex], let botSlot = shiftedRes.slots[.comms] {
        // Check: at least if anchorY sits outside [rect.minY + pad, rect.maxY - pad], connector becomes .stubAndCap
        if abs(topSlot.connectorY - topSlot.anchorY) > 1 {
            check(topSlot.connector == .stubAndCap, "shifted lane 1 must use stubAndCap, got \(topSlot.connector)")
        }
        assertNoOverlap([shiftedRes.slots[.todo]!, topSlot, botSlot], in: strip)
    }
}

func testPopoutLayoutRespectsScaleAndAlignments() {
    let strip = CGRect(x: 450, y: 18, width: 1600, height: 1100)
    for s in [CGFloat(0.8), 1.25] {
        let backlog = req(.todo, side: .left, anchorY: 320, pref: CGSize(width: 420 * s, height: 500 * s),
                          min: CGSize(width: 340 * s, height: 260 * s), align: .fromBottom(18 * s), order: 1)
        let debrief = req(.debrief, side: .right, anchorY: 660, pref: CGSize(width: 585 * s, height: 640 * s),
                          min: CGSize(width: 400 * s, height: 300 * s), align: .fromTop(135 * s), order: 2)
        let res = PopoutLayout.solve(requests: [backlog, debrief], strip: strip, scale: s)
        check(res.accepted, "fits at scale \(s)")
        guard let b = res.slots[.todo], let d = res.slots[.debrief] else { check(false, "missing"); return }
        check(abs(b.rect.minX - (strip.minX + LCARSSpec.bridgeGap * s)) <= 1.0, "scaled left gap at \(s): \(b.rect)")
        check(abs(d.rect.maxX - (strip.maxX - LCARSSpec.bridgeGap * s)) <= 1.0, "scaled right gap at \(s): \(d.rect)")
        check(abs(b.rect.minY - (320 - 18 * s)) <= 1.0, "fromBottom aligned at \(s): \(b.rect)")
        check(abs(d.rect.maxY - (660 + 135 * s)) <= 1.0, "fromTop aligned at \(s): \(d.rect)")
        check(b.connector == .full(length: LCARSSpec.bridgeGap * s), "scaled connector at \(s)")
    }
}

func testPopoutLayoutSixPopoutsNeverOverlap() {
    let strip = CGRect(x: 374, y: 14, width: 1700, height: 1020)
    let items: [PopoutSpec] = [
        req(.weather, side: .left, anchorY: 840, pref: CGSize(width: 416, height: 492), min: CGSize(width: 320, height: 260), order: 1),
        req(.todo, side: .left, anchorY: 300, pref: CGSize(width: 374, height: 400), min: CGSize(width: 300, height: 240), order: 2),
        req(.comms, side: .left, anchorY: 540, pref: CGSize(width: 380, height: 320), min: CGSize(width: 300, height: 220), order: 3),
        req(.daxOps, side: .right, anchorY: 820, pref: CGSize(width: 520, height: 420), min: CGSize(width: 360, height: 240), order: 4),
        req(.debrief, side: .right, anchorY: 560, pref: CGSize(width: 585, height: 640), min: CGSize(width: 400, height: 300), order: 5),
        req(.terminal, side: .right, anchorY: 200, pref: CGSize(width: 840, height: 560), min: CGSize(width: 420, height: 260), order: 6),
    ]
    var active: [PopoutSpec] = []
    var persistedLanes: [PopoutID: Int] = [:]
    for item in items {
        let withCurrent = active.map { spec in
            PopoutSpec(id: spec.id, side: spec.side, anchorY: spec.anchorY, preferredSize: spec.preferredSize,
                       minSize: spec.minSize, anchorAlign: spec.anchorAlign, preferredLane: persistedLanes[spec.id],
                       order: spec.order)
        } + [item]
        let res = PopoutLayout.solve(requests: withCurrent, strip: strip, scale: 1)
        check(res.accepted, "failed adding \(item.id) as #\(withCurrent.count)")
        active.append(item)
        for (id, slot) in res.slots { persistedLanes[id] = slot.lane }
        assertNoOverlap(Array(res.slots.values), in: strip)
    }
}

func testPopoutCoordinatorMaintainsLanesAndOverflowFlash() {
    onMain {
        let coord = PopoutCoordinator()
        coord.updateStrip(leftColumn: CGRect(x: 14, y: 14, width: 360, height: 500),
                          rightComms: nil,
                          visible: CGRect(x: 0, y: 14, width: 1024, height: 500),
                          scale: 1)
        var applied: [PopoutID: PopoutSlot] = [:]
        let wx = coord.openOrUpdate(PopoutCoordinator.Entry(
            id: .weather, side: .left, anchorY: 360,
            preferredSize: CGSize(width: 416, height: 380),
            minSize: CGSize(width: 320, height: 260),
            applySlot: { applied[.weather] = $0 }
        ))
        check(wx != nil && applied[.weather] != nil, "weather accepted")

        // Strip is 1024 - 374 = 650 wide, 500 tall: Todo (min 300x260) cannot fit alongside Weather (min 320x260)
        let todo = coord.openOrUpdate(PopoutCoordinator.Entry(
            id: .todo, side: .left, anchorY: 160,
            preferredSize: CGSize(width: 374, height: 360),
            minSize: CGSize(width: 300, height: 260),
            applySlot: { applied[.todo] = $0 }
        ))
        check(todo == nil && applied[.todo] == nil, "overflow refused")
        check(coord.flashingID == .todo && coord.isFlashing(.todo), "flashed refused trigger red")
        check(coord.slots[.weather] == wx, "existing popout untouched on overflow")

        // Close weather -> room opens up and flash settles
        coord.close(.weather)
        check(coord.slots.isEmpty, "weather closed")
        let todoRetry = coord.openOrUpdate(PopoutCoordinator.Entry(
            id: .todo, side: .left, anchorY: 160,
            preferredSize: CGSize(width: 374, height: 360),
            minSize: CGSize(width: 300, height: 260),
            applySlot: { applied[.todo] = $0 }
        ))
        check(todoRetry != nil && coord.connector(for: .todo) == .full(length: LCARSSpec.bridgeGap),
              "todo opens cleanly once room exists")
    }
}

func testDebriefPopoutWindowFramePadding() {
    let rect = CGRect(x: 900, y: 200, width: 500, height: 600)
    let fullSlot = PopoutSlot(id: .debrief, side: .right, lane: 0, rect: rect, anchorY: 500,
                              connector: .full(length: 26), connectorY: 500)
    let fullFrame = DebriefMetrics.popoutWindowFrame(for: fullSlot, scale: 1)
    check(fullFrame == CGRect(x: 886, y: 186, width: 540, height: 628),
          "full frame should pad left/top/bottom by 14 and right by connector 26: \(fullFrame)")

    let stubSlot = PopoutSlot(id: .daxOps, side: .right, lane: 1, rect: rect, anchorY: 500,
                              connector: .stubAndCap, connectorY: 500)
    let stubFrame = DebriefMetrics.popoutWindowFrame(for: stubSlot, scale: 1.5)
    // m = 21, cap = 21 => x = 879, y = 179, w = 500 + 21 + 21 + 21 = 563, h = 600 + 42 = 642
    check(stubFrame == CGRect(x: 879, y: 179, width: 563, height: 642),
          "stub frame should pad cap + shadow on right: \(stubFrame)")
}
