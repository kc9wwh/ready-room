import CoreGraphics
import Foundation

let terminalGeometryTests: [(String, () throws -> Void)] = [
    ("testCoverLeftFrame", testCoverLeftFrame),
    ("testCoverLeftIncludesPanelBottom", testCoverLeftIncludesPanelBottom),
    ("testPanelStaysLeftOfComms", testPanelStaysLeftOfComms),
    ("testPanelInsideBounds", testPanelInsideBounds),
    ("testScaling", testScaling),
    ("testNarrowScreenClamps", testNarrowScreenClamps),
    ("testConnectorAndAnchorInBounds", testConnectorAndAnchorInBounds),
    ("testDefaultSize", testDefaultSize),
    ("testContentCellRectUsesLocalCoordinates", testContentCellRectUsesLocalCoordinates),
    ("testLeftGrowClosedRevealsNothing", testLeftGrowClosedRevealsNothing),
    ("testLeftGrowBarRevealsRightConnector", testLeftGrowBarRevealsRightConnector),
    ("testLeftGrowOpenRevealsPanelAndShadow", testLeftGrowOpenRevealsPanelAndShadow),
    ("testLeftGrowCoversCurvedConnector", testLeftGrowCoversCurvedConnector),
    ("testLeftGrowMaskAndContentShareOrigin", testLeftGrowMaskAndContentShareOrigin),
    ("testPanelAvoidsLeftColumn", testPanelAvoidsLeftColumn),
    ("testTerminalContentRectMatchesFrameInsets", testTerminalContentRectMatchesFrameInsets),
    ("testConnectorPlacementUsesTopLeftWindowCoordinates", testConnectorPlacementUsesTopLeftWindowCoordinates),
    ("testConnectorPlacementReportsTargetY", testConnectorPlacementReportsTargetY),
    ("testConnectorPathStraightAndCurved", testConnectorPathStraightAndCurved),
    ("testViewportRectScalesWithPanel", testViewportRectScalesWithPanel),
    ("testRailPanelsStackUnderTopElbow", testRailPanelsStackUnderTopElbow),
    ("testBridgeLandsOnQuickPanel", testBridgeLandsOnQuickPanel),
    ("testPanelAnchorsAtBridge", testPanelAnchorsAtBridge),
    ("testConnectorPlacementClearsBottomSeamAndElbows", testConnectorPlacementClearsBottomSeamAndElbows),
    ("testPanelRespectsBottomLimit", testPanelRespectsBottomLimit),
]

private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
private let visible = CGRect(x: 0, y: 0, width: 1920, height: 1055)
private let comms = CGRect(x: 1546, y: 14, width: 360, height: 1027)

func testCoverLeftIncludesPanelBottom() {
    let menuVisible = CGRect(x: 0, y: 30, width: 1920, height: 1025)
    let frame = TerminalGeometry.coverLeftFrame(commsPanel: comms, visible: menuVisible, bottom: comms.minY)
    check(frame.minY == comms.minY, "window includes the panel's bottom margin: \(frame.minY)")
    check(frame.maxY == menuVisible.maxY, "top unchanged")
    check(frame.height == menuVisible.maxY - comms.minY, "height grows by the bottom margin")
}

func testPanelRespectsBottomLimit() {
    let panel = TerminalGeometry.terminalPanel(commsPanel: comms, visible: visible, scale: 1, anchorY: 500,
                                               bottomLimit: 800)
    check(panel.minY >= 800, "panel bottom stays at or above the limit: \(panel.minY)")
    check(panel.maxY <= visible.maxY, "top inside")
    check(panel.height < TerminalMetrics.defaultSize.height, "shrunk to fit above the limit: \(panel.height)")
}

func testCoverLeftFrame() {
    let frame = TerminalGeometry.coverLeftFrame(commsPanel: comms, visible: visible)
    check(frame.minX == visible.minX, "left edge at visible minX")
    check(frame.maxX == comms.minX, "right edge at comms left")
    check(frame.minY == visible.minY && frame.height == visible.height, "full visible height")
}

func testPanelStaysLeftOfComms() {
    let panel = TerminalGeometry.terminalPanel(commsPanel: comms, visible: visible, scale: 1, anchorY: 500)
    let gap = TerminalMetrics.connector
    check(panel.maxX <= comms.minX - gap, "panel leaves connector gap: \(panel.maxX) <= \(comms.minX - gap)")
}

func testPanelInsideBounds() {
    let panel = TerminalGeometry.terminalPanel(commsPanel: comms, visible: visible, scale: 1, anchorY: 500)
    let window = TerminalGeometry.coverLeftFrame(commsPanel: comms, visible: visible)
    check(panel.minX >= window.minX, "left inside")
    check(panel.maxX <= window.maxX, "right inside")
    check(panel.minY >= window.minY, "bottom inside")
    check(panel.maxY <= window.maxY, "top inside")
}

func testScaling() {
    let panel = TerminalGeometry.terminalPanel(commsPanel: comms, visible: visible, scale: 1.5, anchorY: 500)
    let maxW = TerminalMetrics.defaultSize.width * 1.5
    let maxH = TerminalMetrics.defaultSize.height * 1.5
    check(panel.width <= maxW + 0.001, "width scaled")
    check(panel.height <= maxH + 0.001, "height scaled")
}

func testNarrowScreenClamps() {
    let narrowVisible = CGRect(x: 0, y: 0, width: 400, height: 1055)
    let narrowComms = CGRect(x: 360, y: 14, width: 360, height: 1027)
    let panel = TerminalGeometry.terminalPanel(commsPanel: narrowComms, visible: narrowVisible, scale: 1, anchorY: 500)
    let window = TerminalGeometry.coverLeftFrame(commsPanel: narrowComms, visible: narrowVisible)
    check(panel.width > 0 && panel.width < window.width, "clamped width positive")
    check(panel.maxX <= narrowComms.minX - TerminalMetrics.connector, "still left of comms")
}

func testConnectorAndAnchorInBounds() {
    let panel = TerminalGeometry.terminalPanel(commsPanel: comms, visible: visible, scale: 1, anchorY: 500)
    let window = TerminalGeometry.coverLeftFrame(commsPanel: comms, visible: visible)
    let cp = TerminalGeometry.connectorPlacement(panelScreenRect: panel, windowFrame: window, anchorY: 500)
    let barMinY = cp.barY - TerminalMetrics.barHeight / 2
    let barMaxY = cp.barY + TerminalMetrics.barHeight / 2
    check(barMinY >= panel.minY && barMaxY <= panel.maxY, "connector bar on panel edge")
    check(cp.armLength == TerminalMetrics.connector, "arm length")
}

func testDefaultSize() {
    let panel = TerminalGeometry.terminalPanel(commsPanel: comms, visible: visible, scale: 1, anchorY: 500)
    check(panel.width == TerminalMetrics.defaultSize.width, "default width")
    check(panel.height == TerminalMetrics.defaultSize.height, "default height")
}

func testContentCellRectUsesLocalCoordinates() {
    let cell = CGSize(width: 8, height: 16)
    let topDown = TerminalGeometry.contentCellRect(row: 2, col: 3, cellSize: cell, contentHeight: 160, topDown: true)
    check(topDown.origin == CGPoint(x: 24, y: 32), "offline canvas uses top-down content-local coordinates")
    let bottomUp = TerminalGeometry.contentCellRect(row: 2, col: 3, cellSize: cell, contentHeight: 160, topDown: false)
    check(bottomUp.origin == CGPoint(x: 24, y: 112), "live view uses the same content-local column and bottom-up rows")
}

private let growRect = CGRect(x: 680, y: 240, width: 840, height: 560)
private let growWindow = CGSize(width: 1546, height: 1055)
private let growAnchor: CGFloat = 520
private let growMargin: CGFloat = 14

private func leftGrow(_ phase: TerminalRevealPhase) -> TerminalGrowGeometry {
    TerminalGeometry.leftGrow(panelRect: growRect, windowSize: growWindow, anchorY: growAnchor,
                              scale: 1, margin: growMargin, phase: phase)
}

func testLeftGrowClosedRevealsNothing() {
    let mask = leftGrow(.closed).mask
    check(mask.width == 0 && mask.height == 0, "closed mask has no area")
}

func testLeftGrowBarRevealsRightConnector() {
    let mask = leftGrow(.bar).mask
    check(mask.minX == growRect.maxX, "bar starts at the panel's right-edge connector")
    check(mask.maxX == growWindow.width + growMargin, "bar grows right toward COMMS and includes shadow room")
    check(mask.minY == growAnchor - TerminalMetrics.barHeight / 2 - growMargin, "bar is centered on the TUI anchor")
    check(mask.height == TerminalMetrics.barHeight + 2 * growMargin, "bar mask includes vertical shadow room")
}

func testLeftGrowOpenRevealsPanelAndShadow() {
    let mask = leftGrow(.open).mask
    let expected = CGRect(x: growRect.minX - growMargin, y: growRect.minY - growMargin,
                          width: growRect.width + TerminalMetrics.connector + 2 * growMargin,
                          height: growRect.height + 2 * growMargin)
    check(mask == expected, "open mask contains the panel, right connector, and shadow margin: \(mask)")
    check(mask.maxX == growWindow.width + growMargin, "open mask reaches the right edge of the left-covering window")
}

func testLeftGrowCoversCurvedConnector() {
    let defaultMask = TerminalGeometry.leftGrow(panelRect: growRect, windowSize: growWindow, anchorY: growAnchor,
                                                scale: 1, margin: growMargin, phase: .open, targetY: nil).mask
    check(defaultMask == leftGrow(.open).mask, "nil targetY matches standard open mask")

    let sameMask = TerminalGeometry.leftGrow(panelRect: growRect, windowSize: growWindow, anchorY: growAnchor,
                                             scale: 1, margin: growMargin, phase: .open, targetY: growAnchor).mask
    check(sameMask == leftGrow(.open).mask, "equal targetY matches standard open mask")

    let lowTarget: CGFloat = 950
    let barMask = TerminalGeometry.leftGrow(panelRect: growRect, windowSize: growWindow, anchorY: growAnchor,
                                            scale: 1, margin: growMargin, phase: .bar, targetY: lowTarget).mask
    let half = TerminalMetrics.barHeight / 2
    check(barMask.minX == growRect.maxX, "curved bar mask starts at panel right edge")
    check(barMask.maxX == growWindow.width + growMargin, "curved bar mask reaches COMMS plus margin")
    check(barMask.minY == growAnchor - half - growMargin, "curved bar mask starts at anchorY: \(barMask.minY)")
    check(barMask.maxY == lowTarget + half + growMargin, "curved bar mask extends down to targetY: \(barMask.maxY)")

    let openMask = TerminalGeometry.leftGrow(panelRect: growRect, windowSize: growWindow, anchorY: growAnchor,
                                             scale: 1, margin: growMargin, phase: .open, targetY: lowTarget).mask
    check(openMask.minY == growRect.minY - growMargin, "open mask keeps panel top margin: \(openMask.minY)")
    check(openMask.maxY == max(growRect.maxY, lowTarget + half) + growMargin,
          "open mask extends down to cover curved connector: \(openMask.maxY)")
}

func testLeftGrowMaskAndContentShareOrigin() {
    let geometry = leftGrow(.open)
    check(geometry.contentOrigin == growRect.origin, "content is placed at the panel's top-left window origin")
    check(geometry.mask.minX - geometry.contentOrigin.x == -growMargin,
          "mask is expressed in the same window coordinates before converting to content-local offsets")
    check(geometry.mask.maxX > growRect.maxX, "reveal direction is left panel to right connector")
}

func testPanelAvoidsLeftColumn() {
    let narrowVisible = CGRect(x: 0, y: 0, width: 1200, height: 1055)
    let narrowComms = CGRect(x: 840, y: 14, width: 360, height: 1027)
    let columnMaxX: CGFloat = 500
    let panel = TerminalGeometry.terminalPanel(commsPanel: narrowComms, visible: narrowVisible, scale: 1,
                                               anchorY: 500, columnMaxX: columnMaxX)
    check(panel.minX >= columnMaxX, "terminal never extends beneath the Ready Room column")
    check(panel.maxX <= narrowComms.minX - TerminalMetrics.connector, "terminal and connector stay left of COMMS")
}


/// The grid sits inside the R2 frame: below the top bar, above the bottom bar, past the CLOSE cap's curve,
/// and left of the rail's arm so it never runs under the elbows.
func testTerminalContentRectMatchesFrameInsets() {
    let rail = TerminalRailLayout.rail
    let insets = TerminalMetrics.contentInsets(rail: rail)
    check(insets.top == LCARSSpec.bar + 12 && insets.bottom == LCARSSpec.bar + 14,
          "grid clears the top bar by 12 and the bottom bar by 14")
    check(insets.left == LCARSSpec.capRadius + 8, "grid starts past the cap curve plus 8pt padding")
    check(insets.right == LCARSElbow.armEnd(rail: rail) + 18, "grid stops 18 short of the elbows' arms")
    let content = TerminalGeometry.contentRect(in: growRect, rail: rail)
    check(content.origin == CGPoint(x: growRect.minX + insets.left, y: growRect.minY + insets.top),
          "content starts at the padded origin")
    check(content.width == growRect.width - insets.left - insets.right, "content width excludes rail and paddings")
    check(content.height == growRect.height - insets.top - insets.bottom, "content height excludes top and bottom bars")
}

/// Session tabs are rail panels under the top elbow, 5 apart, and the quick panel follows the last one.
func testRailPanelsStackUnderTopElbow() {
    let frames = TerminalRailLayout.panelFrames(heights: [TerminalRailLayout.maxTabHeight, TerminalRailLayout.maxTabHeight,
                                                         TerminalRailLayout.addHeight])
    let top = LCARSElbow.height + LCARSSpec.panelGap
    check(frames.map(\.minY) == [top, top + 65, top + 130], "panels stack 5 apart: \(frames.map(\.minY))")
    check(frames.map(\.height) == [60, 60, TerminalRailLayout.addHeight], "tab and + heights")
    check(frames.allSatisfy { $0.width == LCARSSpec.railFlyout && $0.minX == 0 }, "each spans the 40 rail")
    let quick = TerminalRailLayout.quickTop(after: frames)
    check(quick == frames[2].maxY + LCARSSpec.panelGap, "the quick panel starts a panel gap below the last")
    check(TerminalRailLayout.quickTop(after: []) == top, "with no tabs it starts right under the top elbow")
    check(TerminalRailLayout.quickTopMost == top + 4 * (60 + LCARSSpec.panelGap),
          "at most four panels sit above it: \(TerminalRailLayout.quickTopMost)")
}

/// The bridge from the QUICK pill lands on the quick panel's straight run, whatever the tab count.
func testBridgeLandsOnQuickPanel() {
    for height in [CGFloat(560), 480, 420] {
        let y = TerminalRailLayout.bridgeY(frameHeight: height)
        let half = TerminalMetrics.barHeight / 2
        check(y - half >= TerminalRailLayout.quickTopMost, "\(height): bridge below the most tabs (\(y))")
        check(y + half <= height - LCARSElbow.height, "\(height): bridge above the bottom elbow (\(y))")
    }
}

/// The pane sits so the QUICK pill's anchor meets the bridge, and the bar stays in the quick panel when clamped.
func testPanelAnchorsAtBridge() {
    let inset: CGFloat = 10
    let scale: CGFloat = 1.25
    let panel = TerminalGeometry.terminalPanel(commsPanel: comms, visible: visible, scale: scale, anchorY: 400,
                                               inset: inset)
    let frameHeight = panel.height / scale - 2 * inset
    let bridge = panel.maxY - (inset + TerminalRailLayout.bridgeY(frameHeight: frameHeight)) * scale
    check(abs(bridge - 400) < 0.001, "the anchor meets the bridge: \(bridge)")

    let window = TerminalGeometry.coverLeftFrame(commsPanel: comms, visible: visible)
    let top = window.maxY - panel.maxY
    let half = TerminalMetrics.barHeight / 2 * scale
    for anchor in [panel.minY + 4, panel.maxY - 4] {
        let p = TerminalGeometry.connectorPlacement(panelScreenRect: panel, windowFrame: window, anchorY: anchor,
                                                    scale: scale, inset: inset)
        check(p.barY - half >= top + (inset + TerminalRailLayout.quickTopMost) * scale - 0.001,
              "a clamped bar stays below the tabs: \(p.barY)")
        check(p.barY + half <= top + (inset + frameHeight - LCARSElbow.height) * scale + 0.001,
              "and above the bottom elbow: \(p.barY)")
    }
}

func testConnectorPlacementUsesTopLeftWindowCoordinates() {
    let window = TerminalGeometry.coverLeftFrame(commsPanel: comms, visible: visible)
    let placement = TerminalGeometry.connectorPlacement(panelScreenRect: growRect, windowFrame: window, anchorY: 390)
    check(placement.panel.origin == CGPoint(x: growRect.minX - window.minX, y: window.maxY - growRect.maxY),
          "panel origin converts from bottom-left screen coordinates to top-left window coordinates")
    check(placement.barY == window.maxY - 390, "an anchor on the quick panel uses the same top-left conversion")
}

func testConnectorPlacementReportsTargetY() {
    let window = TerminalGeometry.coverLeftFrame(commsPanel: comms, visible: visible)
    // When TUI is not displaced, targetY equals barY.
    let unpushedPanel = TerminalGeometry.terminalPanel(commsPanel: comms, visible: visible, scale: 1, anchorY: 500)
    let normal = TerminalGeometry.connectorPlacement(panelScreenRect: unpushedPanel, windowFrame: window, anchorY: 500)
    check(abs(normal.targetY - normal.barY) < 0.001, "when not displaced, targetY == barY: \(normal)")

    // When bottomLimit pushes TUI above anchorY, barY clamps onto QUICK panel while targetY stays at anchorY.
    let lowAnchor: CGFloat = 120
    let pushedPanel = TerminalGeometry.terminalPanel(commsPanel: comms, visible: visible, scale: 1, anchorY: lowAnchor,
                                                     bottomLimit: 450)
    let displaced = TerminalGeometry.connectorPlacement(panelScreenRect: pushedPanel, windowFrame: window, anchorY: lowAnchor)
    let expectedTargetY = window.maxY - lowAnchor
    check(abs(displaced.targetY - expectedTargetY) < 0.001, "targetY tracks anchorY in top-left coords: \(displaced.targetY)")
    check(displaced.targetY > displaced.barY, "targetY is below clamped barY when TUI is pushed up: \(displaced)")
}

func testConnectorPathStraightAndCurved() {
    let railX: CGFloat = 1104
    let armLength: CGFloat = TerminalMetrics.connector
    let barY: CGFloat = 480
    let straight = TerminalGeometry.connectorPath(railX: railX, inset: 0, armLength: armLength,
                                                  barY: barY, targetY: barY, stacked: false)
    let straightBox = straight.boundingBoxOfPath
    check(abs(straightBox.height - TerminalMetrics.barHeight) < 0.01,
          "straight path height equals bridgeHeight: \(straightBox)")
    check(abs(straightBox.minX - (railX - 4)) < 0.01 && abs(straightBox.maxX - (railX + armLength)) < 0.01,
          "straight path spans rail-4 to rail+armLength: \(straightBox)")

    let targetY: CGFloat = 1200
    for stacked in [true, false] {
        let curved = TerminalGeometry.connectorPath(railX: railX, inset: 0, armLength: armLength,
                                                    barY: barY, targetY: targetY, stacked: stacked)
        let box = curved.boundingBoxOfPath
        check(abs(box.minX - (railX - 4)) < 0.1, "curved minX at rail - 4 (stacked=\(stacked)): \(box)")
        check(abs(box.maxX - (railX + armLength)) < 0.1, "curved maxX at rail + armLength (stacked=\(stacked)): \(box)")
        check(abs(box.minY - (barY - 7)) < 0.1, "curved minY at barY - 7 (stacked=\(stacked)): \(box)")
        check(abs(box.maxY - (targetY + 7)) < 0.1, "curved maxY at targetY + 7 (stacked=\(stacked)): \(box)")

        let midY = (barY + targetY) / 2
        check(curved.contains(CGPoint(x: railX + 13, y: midY)), "mid-shaft centered in 26pt corridor")
        check(!curved.contains(CGPoint(x: railX + 3, y: midY)), "clears Slack rail by 6pt on left")
        check(!curved.contains(CGPoint(x: railX + 23, y: midY)), "clears DAX glass by 6pt on right")
        check(curved.contains(CGPoint(x: railX + 25, y: targetY)), "bottom junction reaches DAX edge")
        if stacked {
            check(curved.contains(CGPoint(x: railX + 7, y: targetY + 6)), "stacked bottom stays flat to join Slack")
        } else {
            check(!curved.contains(CGPoint(x: railX + 7, y: targetY + 6)), "unstacked bottom curves smoothly")
        }
    }
}

func testViewportRectScalesWithPanel() {
    let rail = TerminalRailLayout.rail
    let inset: CGFloat = 10
    let scale: CGFloat = 1.5
    let panel = CGRect(x: 100, y: 50, width: 840 * scale, height: 560 * scale)
    let vp = TerminalGeometry.viewportRect(in: panel, rail: rail, inset: inset, scale: scale)
    let insets = TerminalMetrics.contentInsets(rail: rail)
    check(abs(vp.minX - (100 + (inset + insets.left) * scale)) < 0.001, "scaled minX \(vp.minX)")
    check(abs(vp.minY - (50 + (inset + insets.top) * scale)) < 0.001, "scaled minY \(vp.minY)")
    check(abs(vp.width - (840 - 2 * inset - insets.left - insets.right) * scale) < 0.001, "scaled width \(vp.width)")
    check(abs(vp.height - (560 - 2 * inset - insets.top - insets.bottom) * scale) < 0.001, "scaled height \(vp.height)")
}

func testConnectorPlacementClearsBottomSeamAndElbows() {
    let window = TerminalGeometry.coverLeftFrame(commsPanel: comms, visible: visible)
    let scale: CGFloat = 1.25
    let inset: CGFloat = 0
    let panel = CGRect(x: 400, y: 100, width: 840 * scale, height: 560 * scale)
    // Anchor near the bottom: the arm stays above the bottom elbow.
    let low = TerminalGeometry.connectorPlacement(panelScreenRect: panel, windowFrame: window,
                                                  anchorY: panel.minY + 20 * scale, scale: scale, inset: inset)
    let elbowTopInWindow = (window.maxY - panel.maxY) + panel.height - (inset + LCARSElbow.height) * scale
    let armBottom = low.barY + (TerminalMetrics.barHeight / 2) * scale
    check(armBottom <= elbowTopInWindow + 0.001, "arm bottom \(armBottom) stays above the bottom elbow \(elbowTopInWindow)")

    // Anchor near the top: the arm stays below the session tabs.
    let high = TerminalGeometry.connectorPlacement(panelScreenRect: panel, windowFrame: window,
                                                   anchorY: panel.maxY - 10 * scale, scale: scale, inset: inset)
    let tabsBottomInWindow = (window.maxY - panel.maxY) + (inset + TerminalRailLayout.quickTopMost) * scale
    let armTop = high.barY - (TerminalMetrics.barHeight / 2) * scale
    check(armTop >= tabsBottomInWindow - 0.001, "arm top \(armTop) clears the session tabs \(tabsBottomInWindow)")
}
