import CoreGraphics
import Foundation

/// Sizes for the Slack pane (unscaled points; × scale at call sites). The pane is terminal-sized —
/// a bit larger than the TUI's default — and sits on the screen bottom under the TUI when both are out.
enum SlackDockMetrics {
    static let desiredWidth: CGFloat = 1214
    static let desiredHeight: CGFloat = 806
    /// How much wider the Slack pane grows while Slack's own Split view is active: two conversations
    /// side by side need more room. The TUI stacked above it keeps the normal width.
    static let splitViewGrowth: CGFloat = 1.3
    /// Gap between a dock pane and the TUI pane stacked above it: two ordinary panel gaps.
    static let gap: CGFloat = 2 * LCARSSpec.panelGap
    static let connector = LCARSSpec.bridgeGap
    static let margin: CGFloat = 14
    static let backdropHex = "#12151C"
    static let backdropShade: Double = 0.88

    /// The Slack pane's width: the normal desired width, or 30% more while Slack's Split view is on.
    static func width(splitView: Bool) -> CGFloat {
        splitView ? (desiredWidth * splitViewGrowth).rounded() : desiredWidth
    }
}

/// Sizes for the TXT (Google Messages) pane, which shares the Slack pane's slot and R2 frame. It's
/// narrower than Slack's — 500 pt, like a desktop Messages window — and keeps the same height so the
/// TUI stacks above it the same way.
enum MessagesDockMetrics {
    static let desiredWidth: CGFloat = 500
    static let desiredHeight: CGFloat = SlackDockMetrics.desiredHeight
}

/// Where the dock panes (Slack, and the narrower Messages pane) sit, beside the COMMS side panel.
/// Pure, so placement and clamping are tested without AppKit, like TerminalGeometry.
enum SlackDockGeometry {
    /// A dock pane: bottom-aligned with the side panel, flush against its connector gap. Alone it
    /// sits at the screen bottom; with the TUI open, the TUI stacks above it (its bottomLimit is this
    /// frame's top plus the gap, applied in CommsController). `width` and `height` default to the
    /// Slack pane's; the narrower Messages pane passes its own width.
    static func dockFrame(panel: CGRect, visible: CGRect, scale: CGFloat, columnMaxX: CGFloat?,
                          width: CGFloat = SlackDockMetrics.desiredWidth,
                          height: CGFloat = SlackDockMetrics.desiredHeight) -> CGRect {
        let right = panel.minX - SlackDockMetrics.connector * scale
        let minLeft = max(visible.minX, columnMaxX ?? visible.minX) + SlackDockMetrics.margin * scale
        let room = max(0, right - minLeft)
        let w = min(width * scale, room)
        let h = min(height * scale, panel.height)
        return CGRect(x: right - w, y: panel.minY, width: w, height: h)
    }

    /// The Slack WebView's bounds inside the R2 frame: left edge matches Terminal's CLOSE cap radius,
    /// top/bottom sit flush against the 22pt bars, right edge sits flush against the 40pt rail.
    static func contentRect(in panelRect: CGRect, scale: CGFloat) -> CGRect {
        let x = panelRect.minX + LCARSSpec.capRadius * scale
        let y = panelRect.minY + LCARSSpec.bar * scale
        let width = max(0, panelRect.width - (LCARSSpec.capRadius + LCARSSpec.railFlyout) * scale)
        let height = max(0, panelRect.height - 2 * LCARSSpec.bar * scale)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Clips Slack's rectangular WebView to the frame's interior: square left corners, and quarter-circle
    /// cutouts matching the right rail's 44pt inner elbow curves at top-right and bottom-right.
    static func interiorMaskPath(size: CGSize, innerCorner: CGFloat) -> CGPath {
        let w = max(0, size.width), h = max(0, size.height)
        let r = min(max(0, innerCorner), w / 2, h / 2)
        let p = CGMutablePath()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: w - r, y: 0))
        if r > 0 {
            p.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w, y: r), radius: r)
        } else {
            p.addLine(to: CGPoint(x: w, y: 0))
        }
        p.addLine(to: CGPoint(x: w, y: h - r))
        if r > 0 {
            p.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: w - r, y: h), radius: r)
        } else {
            p.addLine(to: CGPoint(x: w, y: h))
        }
        p.addLine(to: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }

    /// The Slack pane's bottom status: always words, never a blank segment.
    static func status(unread: Int?, activity: Int?, todos: Int?) -> String {
        let count = unread.map { $0 == 0 ? "ALL CAUGHT UP" : "\($0) UNREAD" } ?? "CONNECTING"
        let a = activity.map(String.init) ?? "—"
        let d = todos.map(String.init) ?? "—"
        return [count, "ACTIVITY \(a)", "TO-DOS \(d)"].joined(separator: " · ")
    }
}
