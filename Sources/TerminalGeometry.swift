import CoreGraphics
import Foundation

struct TerminalInsets {
    let top: CGFloat
    let left: CGFloat
    let bottom: CGFloat
    let right: CGFloat
}

enum TerminalMetrics {
    static let defaultSize = CGSize(width: 840, height: 560)
    static let connector: CGFloat = 26
    static let barHeight: CGFloat = 14
    static let gap: CGFloat = 0
    static let rightMargin: CGFloat = 14
    /// The terminal panel's frame is built from `RSection`s, like the debrief display; its rail follows
    /// the configured column rail width.
    static let frameBarHeight: CGFloat = 20
    static let bottomSectionHeight: CGFloat = 36
    static let sectionSpacing: CGFloat = 4

    /// Grid insets inside the panel: the top section's bar (20) plus its content padding (10), the section's
    /// leading padding (4), the trailing padding (14) plus the rail, and the bottom section (36) plus its
    /// padding (6) and the 4pt gap between sections.
    static func contentInsets(rail: CGFloat) -> TerminalInsets {
        TerminalInsets(top: frameBarHeight + 10, left: 4,
                      bottom: sectionSpacing + bottomSectionHeight + 6, right: rail + 14)
    }

    /// A value rounded up to the nearest whole pixel at the display's backing scale. A cell off the
    /// pixel grid puts every colored background fill on a subpixel boundary, which antialiases into a
    /// faint line between each letter of a prompt segment.
    static func snapToPixels(_ value: CGFloat, screenScale: CGFloat) -> CGFloat {
        let scale = max(1, screenScale)
        return ceil(value * scale) / scale
    }
}

enum TerminalRevealPhase {
    case closed, bar, open
}

struct TerminalGrowGeometry: Equatable {
    /// Mask and content placement in the left-covering window's top-left coordinates.
    let mask: CGRect
    let contentOrigin: CGPoint
}

struct TerminalConnectorPlacement: Equatable {
    let panel: CGRect
    let barY: CGFloat
    let armLength: CGFloat
}

enum TerminalGeometry {
    static func coverLeftFrame(commsPanel: CGRect, visible: CGRect) -> CGRect {
        return CGRect(x: visible.minX, y: visible.minY, width: max(0, commsPanel.minX - visible.minX), height: visible.height)
    }

    /// Returns the panel frame (including LCARS rails) in screen coordinates.
    static func terminalPanel(commsPanel: CGRect, visible: CGRect, scale: CGFloat, anchorY: CGFloat,
                              columnMaxX: CGFloat? = nil) -> CGRect {
        let right = commsPanel.minX - TerminalMetrics.gap * scale
        let minLeft = max(visible.minX, columnMaxX ?? visible.minX) + TerminalMetrics.rightMargin * scale
        let room = max(0, right - minLeft - TerminalMetrics.connector * scale)
        let desired = CGSize(width: TerminalMetrics.defaultSize.width * scale,
                             height: TerminalMetrics.defaultSize.height * scale)
        let size = CGSize(width: min(desired.width, room),
                          height: min(desired.height, visible.height))
        let x = right - TerminalMetrics.connector * scale - size.width
        let window = coverLeftFrame(commsPanel: commsPanel, visible: visible)
        let y = max(window.minY, min(window.maxY - size.height, anchorY - size.height / 2))
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// The AppKit terminal's bounds inside the LCARS panel, in top-left coordinates.
    static func contentRect(in panel: CGRect, rail: CGFloat) -> CGRect {
        let insets = TerminalMetrics.contentInsets(rail: rail)
        return CGRect(x: panel.minX + insets.left, y: panel.minY + insets.top,
                      width: max(0, panel.width - insets.left - insets.right),
                      height: max(0, panel.height - insets.top - insets.bottom))
    }

    /// Reveal geometry for a panel attached to COMMS on its right. The closed mask is empty; the bar mask starts
    /// at the panel's right edge and grows toward COMMS; the open mask includes the panel, connector and shadows.
    static func leftGrow(panelRect rect: CGRect, windowSize: CGSize, anchorY: CGFloat,
                         scale: CGFloat, margin: CGFloat, phase: TerminalRevealPhase) -> TerminalGrowGeometry {
        let barHeight = TerminalMetrics.barHeight * scale
        let connector = max(0, windowSize.width - rect.maxX)
        let mask: CGRect
        switch phase {
        case .closed:
            mask = CGRect(x: rect.maxX, y: anchorY, width: 0, height: 0)
        case .bar:
            mask = CGRect(x: rect.maxX, y: anchorY - barHeight / 2 - margin,
                          width: connector + margin, height: barHeight + 2 * margin)
        case .open:
            mask = CGRect(x: rect.minX - margin, y: rect.minY - margin,
                          width: rect.width + connector + 2 * margin, height: rect.height + 2 * margin)
        }
        return TerminalGrowGeometry(mask: mask, contentOrigin: rect.origin)
    }

    /// A cell inside the terminal content, without the LCARS frame's insets.
    static func contentCellRect(row: Int, col: Int, cellSize: CGSize, contentHeight: CGFloat, topDown: Bool) -> CGRect {
        let y = topDown ? CGFloat(row) * cellSize.height : contentHeight - CGFloat(row + 1) * cellSize.height
        return CGRect(x: CGFloat(col) * cellSize.width, y: y, width: cellSize.width, height: cellSize.height)
    }

    static func connectorPlacement(panelScreenRect: CGRect, windowFrame: CGRect, anchorY: CGFloat) -> TerminalConnectorPlacement {
        let panel = CGRect(x: panelScreenRect.minX - windowFrame.minX,
                           y: windowFrame.maxY - panelScreenRect.maxY,
                           width: panelScreenRect.width,
                           height: panelScreenRect.height)
        let barY = windowFrame.maxY - anchorY
        return TerminalConnectorPlacement(panel: panel, barY: barY, armLength: TerminalMetrics.connector)
    }
}
