import CoreGraphics
import Foundation

/// Sizes for the Slack dock and the strip pinned under the TUI pane (unscaled points; × scale at call sites).
enum SlackDockMetrics {
    /// The full dock pane's desired width, left of the side panel.
    static let desiredWidth: CGFloat = 900
    /// The always-on strip's desired width; it tracks the TUI pane's slot, not the full dock's.
    static let stripDesiredWidth: CGFloat = 720
    /// The strip's height with all three rows: header, rows and the activity line.
    static let stripHeight: CGFloat = 116
    /// The strip with no rows: header and activity line only, no empty slab.
    static let stripBaseHeight: CGFloat = 64
    static let stripRowHeight: CGFloat = 18
    /// The dock window's top bar.
    static let barHeight: CGFloat = 30
    /// Gap between the strip and whatever sits above it.
    static let gap: CGFloat = LCARSSpec.panelGap
    static let connector = LCARSSpec.bridgeGap
    static let margin: CGFloat = 14
}

/// Where the Slack dock and its strip sit, beside the COMMS side panel. Pure, so placement and clamping
/// are tested without AppKit, like TerminalGeometry.
enum SlackDockGeometry {
    /// The room left of the side panel: from the panel's connector gap back to just right of the column.
    private static func room(panel: CGRect, visible: CGRect, columnMaxX: CGFloat?, scale: CGFloat) -> CGFloat {
        let right = panel.minX - SlackDockMetrics.connector * scale
        let minLeft = max(visible.minX, columnMaxX ?? visible.minX) + SlackDockMetrics.margin * scale
        return max(0, right - minLeft)
    }

    private static func rightAligned(panel: CGRect, visible: CGRect, columnMaxX: CGFloat?,
                                     desiredWidth: CGFloat, scale: CGFloat) -> (x: CGFloat, width: CGFloat) {
        let right = panel.minX - SlackDockMetrics.connector * scale
        let width = min(desiredWidth * scale,
                        room(panel: panel, visible: visible, columnMaxX: columnMaxX, scale: scale))
        return (right - width, width)
    }

    /// The full Slack pane: the panel's full height, flush against its connector gap.
    static func dockFrame(panel: CGRect, visible: CGRect, scale: CGFloat, columnMaxX: CGFloat?) -> CGRect {
        let (x, width) = rightAligned(panel: panel, visible: visible, columnMaxX: columnMaxX,
                                      desiredWidth: SlackDockMetrics.desiredWidth, scale: scale)
        return CGRect(x: x, y: panel.minY, width: width, height: panel.height)
    }

    /// The always-on strip: bottom-aligned with the panel, or tucked directly under the TUI pane when
    /// `below` is its frame, so the stack reads as one column with a panel-gap seam, not a floating slab.
    /// Height follows the row count: header and footer always, one stripRowHeight per shown row.
    static func stripFrame(panel: CGRect, visible: CGRect, scale: CGFloat, columnMaxX: CGFloat?,
                           below: CGRect? = nil, rowCount: Int = 0) -> CGRect {
        let (x, width) = rightAligned(panel: panel, visible: visible, columnMaxX: columnMaxX,
                                      desiredWidth: SlackDockMetrics.stripDesiredWidth, scale: scale)
        let wanted = min(SlackDockMetrics.stripHeight,
                         SlackDockMetrics.stripBaseHeight + CGFloat(max(0, rowCount)) * SlackDockMetrics.stripRowHeight)
        let height = min(wanted * scale, panel.height)
        let y = below.map { max(panel.minY, $0.minY - SlackDockMetrics.gap * scale - height) } ?? panel.minY
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
