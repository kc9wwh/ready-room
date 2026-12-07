import CoreGraphics
import Foundation

let terminalGeometryTests: [(String, () throws -> Void)] = [
    ("testCoverLeftFrame", testCoverLeftFrame),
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
    ("testLeftGrowMaskAndContentShareOrigin", testLeftGrowMaskAndContentShareOrigin),
    ("testPanelAvoidsLeftColumn", testPanelAvoidsLeftColumn),
    ("testTerminalContentRectMatchesFrameInsets", testTerminalContentRectMatchesFrameInsets),
    ("testConnectorPlacementUsesTopLeftWindowCoordinates", testConnectorPlacementUsesTopLeftWindowCoordinates),
]

private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
private let visible = CGRect(x: 0, y: 0, width: 1920, height: 1055)
private let comms = CGRect(x: 1546, y: 14, width: 360, height: 1027)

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

func testTerminalContentRectMatchesFrameInsets() {
    let rail: CGFloat = 64
    let insets = TerminalMetrics.contentInsets(rail: rail)
    check(insets.top == 30 && insets.bottom == 46,
          "grid clears the top bar and the bottom section")
    check(insets.left == 4 && insets.right == rail + 14,
          "grid clears the section paddings and stops at the configured rail")
    let content = TerminalGeometry.contentRect(in: growRect, rail: rail)
    check(content.origin == CGPoint(x: growRect.minX + insets.left, y: growRect.minY + insets.top),
          "content starts at the section's padded origin")
    check(content.width == growRect.width - insets.left - insets.right, "content width excludes rail and paddings")
    check(content.height == growRect.height - insets.top - insets.bottom, "content height excludes bars and the bottom section")
}

func testConnectorPlacementUsesTopLeftWindowCoordinates() {
    let window = TerminalGeometry.coverLeftFrame(commsPanel: comms, visible: visible)
    let placement = TerminalGeometry.connectorPlacement(panelScreenRect: growRect, windowFrame: window, anchorY: 500)
    check(placement.panel.origin == CGPoint(x: growRect.minX - window.minX, y: window.maxY - growRect.maxY),
          "panel origin converts from bottom-left screen coordinates to top-left window coordinates")
    check(placement.barY == window.maxY - 500, "anchor uses the same top-left conversion")
}
