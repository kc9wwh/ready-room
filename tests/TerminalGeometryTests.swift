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
