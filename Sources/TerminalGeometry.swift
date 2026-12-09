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
    static let connector = LCARSSpec.bridgeGap
    static let barHeight = LCARSSpec.bridgeHeight
    static let gap: CGFloat = 0
    static let rightMargin: CGFloat = 14
    /// The terminal panel's frame uses the same bars, right rail elbows and inner corners as the
    /// other right-rail pop-outs, with a sleek bottom bar and bottom rail segment.
    static let frameBarHeight = LCARSSpec.bar
    static let innerCorner = LCARSSpec.innerCorner
    static let capRadius = LCARSSpec.capRadius
    static let elbow = LCARSSpec.outerElbow(rail: LCARSSpec.railColumn)
    static let bottomRailHeight: CGFloat = frameBarHeight + innerCorner
    static let sectionSpacing = LCARSSpec.panelGap
    /// The tab strip's band below the top bar, above the grid.
    static let tabStripHeight: CGFloat = 24

    /// Grid insets inside the panel: the top bar, the tab strip and 8pt breathing room, the bottom
    /// bar plus 8pt, left aligned inside the cap curve plus 8pt padding, and the configured rail plus
    /// 14pt trailing padding on the right.
    static func contentInsets(rail: CGFloat) -> TerminalInsets {
        TerminalInsets(top: frameBarHeight + tabStripHeight + 8, left: capRadius + 8,
                       bottom: frameBarHeight + 8, right: rail + 14)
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

    /// The unscaled screen-point viewport rect inside a scaled `panelRect`, so `TerminalKeyView`
    /// renders at native 1:1 display points without SwiftUI `.scaleEffect` resampling.
    static func viewportRect(in panelRect: CGRect, rail: CGFloat, inset: CGFloat, scale: CGFloat) -> CGRect {
        let insets = TerminalMetrics.contentInsets(rail: rail)
        let x = panelRect.minX + (inset + insets.left) * scale
        let y = panelRect.minY + (inset + insets.top) * scale
        let width = max(0, panelRect.width - (2 * inset + insets.left + insets.right) * scale)
        let height = max(0, panelRect.height - (2 * inset + insets.top + insets.bottom) * scale)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// The tab strip's band, in the flyout window's top-left coordinates: the grid's column, directly above it.
    static func tabStripRect(in panelRect: CGRect, rail: CGFloat, inset: CGFloat, scale: CGFloat) -> CGRect {
        let insets = TerminalMetrics.contentInsets(rail: rail)
        let x = panelRect.minX + (inset + insets.left) * scale
        let y = panelRect.minY + (inset + insets.top - TerminalMetrics.tabStripHeight) * scale
        let width = max(0, panelRect.width - (2 * inset + insets.left + insets.right) * scale)
        return CGRect(x: x, y: y, width: width, height: TerminalMetrics.tabStripHeight * scale)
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

    static func connectorPlacement(panelScreenRect: CGRect, windowFrame: CGRect, anchorY: CGFloat,
                                   scale: CGFloat = 1, inset: CGFloat = 0) -> TerminalConnectorPlacement {
        let panel = CGRect(x: panelScreenRect.minX - windowFrame.minX,
                           y: windowFrame.maxY - panelScreenRect.maxY,
                           width: panelScreenRect.width,
                           height: panelScreenRect.height)
        let rawBarY = windowFrame.maxY - anchorY
        let halfBar = (TerminalMetrics.barHeight / 2) * scale
        let minBarY = panel.minY + (inset + TerminalMetrics.elbow) * scale + halfBar
        let maxBarY = panel.maxY - (inset + TerminalMetrics.bottomRailHeight + TerminalMetrics.sectionSpacing) * scale - halfBar
        let barY = minBarY <= maxBarY ? min(max(rawBarY, minBarY), maxBarY) : panel.midY
        return TerminalConnectorPlacement(panel: panel, barY: barY, armLength: TerminalMetrics.connector)
    }
}
