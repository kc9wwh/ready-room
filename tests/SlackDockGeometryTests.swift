import CoreGraphics
import Foundation

let slackDockGeometryTests: [(String, () throws -> Void)] = [
    ("testDockFrameBottomAligned", testDockFrameBottomAligned),
    ("testDockFrameClampedToRoom", testDockFrameClampedToRoom),
    ("testDockFrameClampedToPanelHeight", testDockFrameClampedToPanelHeight),
    ("testDockStatusNeverBlank", testDockStatusNeverBlank),
    ("testDockSizeAndGap", testDockSizeAndGap),
    ("testStackSpineLengths", testStackSpineLengths),
    ("testSlackZoomConfig", testSlackZoomConfig),
]

private let dockVisible = CGRect(x: 0, y: 0, width: 2560, height: 1055)
private let dockComms = CGRect(x: 2186, y: 14, width: 360, height: 1027)
private let dockColumnMaxX: CGFloat = 428

func testDockFrameBottomAligned() {
    let frame = SlackDockGeometry.dockFrame(panel: dockComms, visible: dockVisible, scale: 1,
                                            columnMaxX: dockColumnMaxX)
    check(frame.minY == dockComms.minY, "Slack pane sits on the screen bottom, aligned with the panel: \(frame)")
    check(frame.height == SlackDockMetrics.desiredHeight, "pane height, terminal-sized: \(frame.height)")
    check(frame.maxX == dockComms.minX - SlackDockMetrics.connector,
          "pane leaves the connector gap: \(frame.maxX)")
    check(frame.width == SlackDockMetrics.desiredWidth, "pane width when the room allows: \(frame.width)")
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

func testDockSizeAndGap() {
    check(SlackDockMetrics.desiredWidth == 1104, "Slack width is 920 × 1.2")
    check(SlackDockMetrics.desiredHeight == 768, "Slack height is 640 × 1.2")
    check(SlackDockMetrics.gap == 2 * LCARSSpec.panelGap, "the TUI-to-Slack seam is doubled")
    check(TerminalMetrics.defaultSize.width == SlackDockMetrics.desiredWidth,
          "the TUI matches Slack's width")
}

func testStackSpineLengths() {
    check(SlackDockGeometry.spineLength(distanceToPaneAbove: 10, scale: 1) == 10,
          "with the TUI open, the spine joins its bottom edge across the seam")
    check(SlackDockGeometry.spineLength(distanceToPaneAbove: nil, scale: 1)
          == TerminalMetrics.defaultSize.height + SlackDockMetrics.gap,
          "Slack alone extends the spine through the empty TUI-sized glass above")
}

func testSlackZoomConfig() {
    check(AppConfig.load(data: Data("{}".utf8)).slack.zoom == 1.2, "Slack starts zoomed to fill its frame")
    let cfg = AppConfig.load(data: Data(#"{"slack": {"zoom": 1.35}}"#.utf8))
    check(cfg.slack.zoom == 1.35, "slack.zoom parses for UI tuning")
    let clamped = AppConfig.load(data: Data(#"{"slack": {"zoom": 9}}"#.utf8))
    check(clamped.slack.zoom == 2, "absurd zoom values are clamped")
}

func testDockStatusNeverBlank() {
    check(SlackDockGeometry.status(unread: 2, activity: 3, todos: 13) == "2 UNREAD · ACTIVITY 3 · TO-DOS 13",
          SlackDockGeometry.status(unread: 2, activity: 3, todos: 13))
    check(SlackDockGeometry.status(unread: 0, activity: nil, todos: nil) == "ALL CAUGHT UP · ACTIVITY — · TO-DOS —",
          "caught up still names the module state")
    check(SlackDockGeometry.status(unread: nil, activity: nil, todos: nil) == "CONNECTING · ACTIVITY — · TO-DOS —",
          "connecting is a real status, not a blank bar")
}

func testDockFrameClampedToPanelHeight() {
    let short = CGRect(x: 1546, y: 14, width: 360, height: 300)
    let frame = SlackDockGeometry.dockFrame(panel: short, visible: dockVisible, scale: 1,
                                            columnMaxX: dockColumnMaxX)
    check(frame.height <= short.height, "a short panel clamps the pane: \(frame.height)")
    check(frame.minY == short.minY, "still bottom-aligned")
}
