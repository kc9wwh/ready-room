import CoreGraphics
import Foundation

let slackDockGeometryTests: [(String, () throws -> Void)] = [
    ("testDockFrameFullHeight", testDockFrameFullHeight),
    ("testDockFrameClampedToRoom", testDockFrameClampedToRoom),
    ("testStripFrameBottomAligned", testStripFrameBottomAligned),
    ("testStripFrameClampedToPanel", testStripFrameClampedToPanel),
    ("testStripFrameBelowTerminal", testStripFrameBelowTerminal),
    ("testStripFrameSlimWithoutRows", testStripFrameSlimWithoutRows),
]

private let dockVisible = CGRect(x: 0, y: 0, width: 1920, height: 1055)
private let dockComms = CGRect(x: 1546, y: 14, width: 360, height: 1027)
private let dockColumnMaxX: CGFloat = 428

func testDockFrameFullHeight() {
    let frame = SlackDockGeometry.dockFrame(panel: dockComms, visible: dockVisible, scale: 1,
                                            columnMaxX: dockColumnMaxX)
    check(frame.minY == dockComms.minY && frame.height == dockComms.height,
          "dock spans the panel's height: \(frame)")
    check(frame.maxX == dockComms.minX - SlackDockMetrics.connector,
          "dock leaves the connector gap: \(frame.maxX)")
    check(frame.width == SlackDockMetrics.desiredWidth, "desired width when the room allows: \(frame.width)")
}

func testDockFrameClampedToRoom() {
    let visible = CGRect(x: 0, y: 0, width: 900, height: 1055)
    let comms = CGRect(x: 526, y: 14, width: 360, height: 1027)
    let frame = SlackDockGeometry.dockFrame(panel: comms, visible: visible, scale: 1,
                                            columnMaxX: dockColumnMaxX)
    check(frame.width > 0 && frame.minX >= dockColumnMaxX + SlackDockMetrics.margin,
          "clamped inside the room right of the column: \(frame)")
    check(frame.maxX == comms.minX - SlackDockMetrics.connector, "still leaves the connector gap")
}

func testStripFrameBottomAligned() {
    let frame = SlackDockGeometry.stripFrame(panel: dockComms, visible: dockVisible, scale: 1,
                                             columnMaxX: dockColumnMaxX, rowCount: 3)
    check(frame.minY == dockComms.minY, "strip sits on the panel's bottom: \(frame.minY)")
    check(frame.height == SlackDockMetrics.stripHeight, "strip height with rows: \(frame.height)")
    check(frame.maxX == dockComms.minX - SlackDockMetrics.connector, "strip leaves the connector gap")
    check(frame.width == SlackDockMetrics.stripDesiredWidth, "strip width: \(frame.width)")
}

func testStripFrameBelowTerminal() {
    let terminal = CGRect(x: 2160, y: 800, width: 840, height: 560)
    let frame = SlackDockGeometry.stripFrame(panel: dockComms, visible: dockVisible, scale: 1,
                                             columnMaxX: dockColumnMaxX, below: terminal)
    check(frame.maxY == terminal.minY - SlackDockMetrics.gap,
          "strip tucks under the pane with one gap: \(frame.maxY) vs \(terminal.minY)")
    check(frame.minY > dockComms.minY, "strip rides up with the pane, not the panel bottom")
}

func testStripFrameSlimWithoutRows() {
    let frame = SlackDockGeometry.stripFrame(panel: dockComms, visible: dockVisible, scale: 1,
                                             columnMaxX: dockColumnMaxX, rowCount: 0)
    check(frame.height == SlackDockMetrics.stripBaseHeight,
          "no rows, no slab: the strip shrinks to its header and footer: \(frame.height)")
    let one = SlackDockGeometry.stripFrame(panel: dockComms, visible: dockVisible, scale: 1,
                                           columnMaxX: dockColumnMaxX, rowCount: 1)
    check(one.height == SlackDockMetrics.stripBaseHeight + SlackDockMetrics.stripRowHeight,
          "one row adds one row height: \(one.height)")
}

func testStripFrameClampedToPanel() {
    let short = CGRect(x: 1546, y: 14, width: 360, height: 80)
    let frame = SlackDockGeometry.stripFrame(panel: short, visible: dockVisible, scale: 1,
                                             columnMaxX: dockColumnMaxX)
    check(frame.height <= short.height, "a short panel clamps the strip: \(frame.height)")
    check(frame.minY == short.minY, "still bottom-aligned")
}
