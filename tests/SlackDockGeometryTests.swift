import CoreGraphics
import Foundation

let slackDockGeometryTests: [(String, () throws -> Void)] = [
    ("testDockFrameBottomAligned", testDockFrameBottomAligned),
    ("testDockFrameClampedToRoom", testDockFrameClampedToRoom),
    ("testDockFrameClampedToPanelHeight", testDockFrameClampedToPanelHeight),
    ("testMessagesDockNarrowFrame", testMessagesDockNarrowFrame),
    ("testSlackSplitViewWidth", testSlackSplitViewWidth),
    ("testDockStatusNeverBlank", testDockStatusNeverBlank),
    ("testDockSizeAndGap", testDockSizeAndGap),
    ("testContentRectWrapsFrameInterior", testContentRectWrapsFrameInterior),
    ("testInteriorMaskPathCurvesRightCornersOnly", testInteriorMaskPathCurvesRightCornersOnly),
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
    check(SlackDockMetrics.desiredWidth == 1214, "Slack width is 1104 × 1.10")
    check(SlackDockMetrics.desiredHeight == 806, "Slack height is 768 × 1.05")
    check(SlackDockMetrics.gap == 2 * LCARSSpec.panelGap, "the TUI-to-Slack seam is doubled")
    check(TerminalMetrics.defaultSize.width == SlackDockMetrics.desiredWidth,
          "the TUI matches Slack's width")
}

func testContentRectWrapsFrameInterior() {
    let rect1 = CGRect(x: 100, y: 200, width: 1104, height: 768)
    let c1 = SlackDockGeometry.contentRect(in: rect1, scale: 1)
    check(c1.minX == rect1.minX + LCARSSpec.capRadius, "left edge aligns with CLOSE cap radius: \(c1.minX)")
    check(c1.minY == rect1.minY + LCARSSpec.bar, "top edge sits flush against top bar: \(c1.minY)")
    check(c1.maxX == rect1.maxX - LCARSSpec.railFlyout, "right edge sits flush against flyout rail: \(c1.maxX)")
    check(c1.maxY == rect1.maxY - LCARSSpec.bar, "bottom edge sits flush against bottom bar: \(c1.maxY)")

    let s: CGFloat = 1.5
    let rect2 = CGRect(x: 100, y: 200, width: 1104 * s, height: 768 * s)
    let c2 = SlackDockGeometry.contentRect(in: rect2, scale: s)
    check(abs(c2.minX - (rect2.minX + LCARSSpec.capRadius * s)) < 0.001, "scaled minX")
    check(abs(c2.minY - (rect2.minY + LCARSSpec.bar * s)) < 0.001, "scaled minY")
    check(abs(c2.maxX - (rect2.maxX - LCARSSpec.railFlyout * s)) < 0.001, "scaled maxX")
    check(abs(c2.maxY - (rect2.maxY - LCARSSpec.bar * s)) < 0.001, "scaled maxY")
}

func testInteriorMaskPathCurvesRightCornersOnly() {
    let size = CGSize(width: 1053, height: 724)
    let path = SlackDockGeometry.interiorMaskPath(size: size, innerCorner: LCARSSpec.innerCorner)
    check(path.contains(CGPoint(x: 1, y: 1)), "top-left corner is square")
    check(path.contains(CGPoint(x: 1, y: size.height - 1)), "bottom-left corner is square")
    check(!path.contains(CGPoint(x: size.width - 1, y: 1)), "top-right corner is curved by inner elbow")
    check(!path.contains(CGPoint(x: size.width - 1, y: size.height - 1)), "bottom-right corner is curved by inner elbow")
    check(path.contains(CGPoint(x: size.width - 1, y: size.height / 2)), "mid-right edge reaches the rail")
    check(path.contains(CGPoint(x: size.width / 2, y: size.height / 2)), "center is inside mask")
}

func testSlackZoomConfig() {
    check(AppConfig.load(data: Data("{}".utf8)).slack.zoom == 1.0, "Slack defaults to 1.0 zoom now that frame wraps it")
    let cfg = AppConfig.load(data: Data(#"{"slack": {"zoom": 1.35}}"#.utf8))
    check(cfg.slack.zoom == 1.35, "slack.zoom parses for UI tuning")
    let clampedHigh = AppConfig.load(data: Data(#"{"slack": {"zoom": 9}}"#.utf8))
    check(clampedHigh.slack.zoom == 2, "absurd zoom values are clamped high")
    let clampedLow = AppConfig.load(data: Data(#"{"slack": {"zoom": 0.1}}"#.utf8))
    check(clampedLow.slack.zoom == 0.8, "too-small zoom values are clamped low")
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

func testSlackSplitViewWidth() {
    check(SlackDockMetrics.width(splitView: false) == SlackDockMetrics.desiredWidth,
          "normal width without Split view: \(SlackDockMetrics.width(splitView: false))")
    check(SlackDockMetrics.width(splitView: true) == 1578,
          "Split view grows the pane 30%: \(SlackDockMetrics.width(splitView: true))")
    let frame = SlackDockGeometry.dockFrame(panel: dockComms, visible: dockVisible, scale: 1,
                                            columnMaxX: dockColumnMaxX,
                                            width: SlackDockMetrics.width(splitView: true))
    check(frame.width == 1578, "the grown pane takes its width: \(frame.width)")
    check(frame.maxX == dockComms.minX - SlackDockMetrics.connector,
          "still anchored at the connector gap: \(frame.maxX)")
    check(frame.minY == dockComms.minY, "still bottom-aligned with the panel")
    check(frame.height == SlackDockMetrics.desiredHeight, "height unchanged")
}

func testMessagesDockNarrowFrame() {
    check(MessagesDockMetrics.desiredWidth == 500, "TXT pane width: \(MessagesDockMetrics.desiredWidth)")
    check(MessagesDockMetrics.desiredHeight == SlackDockMetrics.desiredHeight,
          "same height, so the TUI stacks above it the same way")
    let frame = SlackDockGeometry.dockFrame(panel: dockComms, visible: dockVisible, scale: 1,
                                            columnMaxX: dockColumnMaxX,
                                            width: MessagesDockMetrics.desiredWidth)
    check(frame.width == MessagesDockMetrics.desiredWidth, "the narrow pane takes its width: \(frame.width)")
    check(frame.maxX == dockComms.minX - SlackDockMetrics.connector,
          "still flush at the connector gap: \(frame.maxX)")
    check(frame.minY == dockComms.minY, "still bottom-aligned with the panel")
    check(frame.height == MessagesDockMetrics.desiredHeight, "height unchanged")
}
