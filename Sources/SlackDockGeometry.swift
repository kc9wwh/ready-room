import CoreGraphics
import Foundation

/// Sizes for the Slack pane (unscaled points; × scale at call sites). The pane is terminal-sized —
/// a bit larger than the TUI's default — and sits on the screen bottom under the TUI when both are out.
enum SlackDockMetrics {
    static let desiredWidth: CGFloat = 1104
    static let desiredHeight: CGFloat = 768
    /// Gap between the Slack pane and the TUI pane stacked above it: two ordinary panel gaps.
    static let gap: CGFloat = 2 * LCARSSpec.panelGap
    static let connector = LCARSSpec.bridgeGap
    static let margin: CGFloat = 14
}

/// Where the Slack pane sits, beside the COMMS side panel. Pure, so placement and clamping are
/// tested without AppKit, like TerminalGeometry.
enum SlackDockGeometry {
    /// The Slack pane: bottom-aligned with the side panel, flush against its connector gap. Alone it
    /// sits at the screen bottom; with the TUI open, the TUI stacks above it (its bottomLimit is this
    /// frame's top plus the gap, applied in CommsController).
    static func dockFrame(panel: CGRect, visible: CGRect, scale: CGFloat, columnMaxX: CGFloat?) -> CGRect {
        let right = panel.minX - SlackDockMetrics.connector * scale
        let minLeft = max(visible.minX, columnMaxX ?? visible.minX) + SlackDockMetrics.margin * scale
        let room = max(0, right - minLeft)
        let width = min(SlackDockMetrics.desiredWidth * scale, room)
        let height = min(SlackDockMetrics.desiredHeight * scale, panel.height)
        return CGRect(x: right - width, y: panel.minY, width: width, height: height)
    }

    /// How far the QUICK spine extends above Slack. With the TUI open, only the seam separates their
    /// rails; Slack alone draws through the empty TUI-sized area above it.
    static func spineLength(distanceToPaneAbove: CGFloat?, scale: CGFloat) -> CGFloat {
        if let distanceToPaneAbove { return max(0, distanceToPaneAbove) }
        return (TerminalMetrics.defaultSize.height + SlackDockMetrics.gap) * scale
    }

    /// The Slack pane's bottom status: always words, never a blank segment.
    static func status(unread: Int?, activity: Int?, todos: Int?) -> String {
        let count = unread.map { $0 == 0 ? "ALL CAUGHT UP" : "\($0) UNREAD" } ?? "CONNECTING"
        let a = activity.map(String.init) ?? "—"
        let d = todos.map(String.init) ?? "—"
        return [count, "ACTIVITY \(a)", "TO-DOS \(d)"].joined(separator: " · ")
    }
}
