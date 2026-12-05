import CoreGraphics
import Foundation

/// Sizes, placement and reveal timings of the COMMS side panel (unscaled points; multiply by `layout.scale`).
enum CommsSidePanelMetrics {
    static let width: CGFloat = 390, right: CGFloat = 14, top: CGFloat = 6, bottom: CGFloat = 14, rail: CGFloat = 64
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
}
