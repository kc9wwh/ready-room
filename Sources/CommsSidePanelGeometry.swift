import CoreGraphics
import Foundation

/// Sizes, placement and reveal timings of the COMMS side panel (unscaled points; multiply by `layout.scale`).
enum CommsSidePanelMetrics {
    static let width: CGFloat = 360, right: CGFloat = 14, top: CGFloat = 6, bottom: CGFloat = 14, rail: CGFloat = 64
    static let sections = 5
    static let openDuration = 0.28, openStagger = 0.09, closeDuration = 0.2, closeStagger = 0.05

    /// Seconds before section `section` starts clipping in (top section first).
    static func openDelay(_ section: Int) -> Double { Double(section) * openStagger }
    /// Seconds before section `section` starts clipping out (bottom section first).
    static func closeDelay(_ section: Int) -> Double { Double(sections - 1 - section) * closeStagger }
    /// How long a close takes in all: the window is ordered out after this.
    static var closeTotal: Double { closeDuration + Double(sections - 1) * closeStagger }

    /// The panel's window frame (AppKit coordinates, bottom-left origin) in a screen's visibleFrame, with every
    /// metric × scale, clamped so it never leaves `visible` (width at most visible.width − 2 × right × scale).
    static func frame(in visible: CGRect, scale: CGFloat) -> CGRect {
        let inset = right * scale
        let w = max(0, min(width * scale, visible.width - 2 * inset))
        let h = max(0, visible.height - (top + bottom) * scale)
        return CGRect(x: visible.maxX - inset - w, y: visible.minY + bottom * scale, width: w, height: h)
    }

    /// Left-panel-matched placement: `margin`, `top` and `bottom` match `main.swift` (`width * scale` wide,
    /// `screen.minY + bottom` to `visible.maxY - top` tall).
    static func frame(screen: CGRect, visible: CGRect, width: CGFloat, margin: CGFloat,
                      top: CGFloat, bottom: CGFloat, scale: CGFloat) -> CGRect {
        let y = screen.minY + bottom
        let h = max(200, visible.maxY - top - y)
        let w = max(0, min(width * scale, visible.width - 2 * margin))
        return CGRect(x: visible.maxX - margin - w, y: y, width: w, height: h)
    }
}

enum DebriefMetrics {
    static let width: CGFloat = 585, connector: CGFloat = 26, barHeight: CGFloat = 14, gap: CGFloat = 0
    static var windowWidth: CGFloat { width + connector }

    static func frame(panel: CGRect, visible: CGRect, scale: CGFloat) -> CGRect {
        let right = panel.minX - gap * scale
        let minLeft = visible.minX + CommsSidePanelMetrics.right * scale
        let room = max(0, right - minLeft)
        let w = min(windowWidth * scale, room)
        return CGRect(x: right - w, y: panel.minY, width: w, height: panel.height)
    }

    /// Top y (unscaled, top-left origin) for a debrief display of `height` centered on `anchorY` inside `boundsHeight`.
    static func panelTop(anchorY: CGFloat, height: CGFloat, in boundsHeight: CGFloat) -> CGFloat {
        let maxTop = max(0, boundsHeight - height)
        return min(max(0, anchorY - height / 2), maxTop)
    }
}

/// Where the side panel's window was put, and at what scale.
struct CommsSidePanelPlacement: Equatable {
    let frame: CGRect
    let scale: CGFloat

    /// What a show does to the window.
    enum Step: Equatable {
        /// Frame it and order it front: it isn't on screen.
        case orderIn
        /// Move or resize it where it is, without raising it above other windows.
        case reframe
        /// Leave it: it's already there at that size.
        case keep
    }

    /// The step for a show at `next`. `visible` is whether the window is ordered in, closing included, and `last` where
    /// it was last framed. Showing again at the same place never re-raises it, so whichever window was clicked last
    /// stays on top.
    static func step(visible: Bool, last: CommsSidePanelPlacement?, next: CommsSidePanelPlacement) -> Step {
        guard visible else { return .orderIn }
        return last == next ? .keep : .reframe
    }
}
