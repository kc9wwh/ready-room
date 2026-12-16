import CoreGraphics
import Foundation

struct TerminalInsets {
    let top: CGFloat
    let left: CGFloat
    let bottom: CGFloat
    let right: CGFloat
}

enum TerminalMetrics {
    /// The TUI and the Slack pane stacked below it share one width.
    static let defaultSize = CGSize(width: SlackDockMetrics.desiredWidth, height: 560)
    static let connector = LCARSSpec.bridgeGap
    static let barHeight = LCARSSpec.bridgeHeight
    static let gap: CGFloat = 0
    static let rightMargin: CGFloat = 14
    /// The R2 frame's bars and the flyout rail's outer elbow.
    static let frameBarHeight = LCARSSpec.bar
    static let capRadius = LCARSSpec.capRadius
    static let elbow = LCARSSpec.outerElbow(rail: LCARSSpec.railFlyout)
    /// The lowest rail panel, the bottom elbow and the bridge wear the open QUICK pill's color.
    static let quickRole = "pillNow"
    /// Extra dark glass behind the grid, so terminal text reads on any wallpaper.
    static let gridShade = 0.72
    static let gridShadeHex = "#06080E"

    /// Grid insets inside the panel: 12 under the top bar, 14 over the bottom bar, past the CLOSE cap's
    /// curve plus 8, and 18 short of the elbows' arms so the grid never runs under them.
    static func contentInsets(rail: CGFloat) -> TerminalInsets {
        TerminalInsets(top: frameBarHeight + 12, left: capRadius + 8,
                       bottom: frameBarHeight + 14, right: LCARSElbow.armEnd(rail: rail) + 18)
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
    let targetY: CGFloat
}

enum TerminalGeometry {
    /// The left-covering flyout window. `bottom` extends it below the menu bar's visible frame when a
    /// pane is bottom-aligned with the side panel; otherwise its LCARS bottom bar is clipped away.
    static func coverLeftFrame(commsPanel: CGRect, visible: CGRect, bottom: CGFloat? = nil) -> CGRect {
        let minY = min(visible.minY, bottom ?? visible.minY)
        return CGRect(x: visible.minX, y: minY, width: max(0, commsPanel.minX - visible.minX),
                      height: visible.maxY - minY)
    }

    /// Returns the panel frame (including LCARS rails) in screen coordinates, placed so `anchorY` (the QUICK
    /// pill's middle) meets the bridge on the quick panel. `inset` is the backdrop's padding around the frame.
    /// `bottomLimit`, when set, is a screen-coordinate floor the panel's bottom may not cross (the Slack
    /// pane's top, when that pane is out below it): the pane shrinks and rides up to clear it.
    static func terminalPanel(commsPanel: CGRect, visible: CGRect, scale: CGFloat, anchorY: CGFloat,
                              columnMaxX: CGFloat? = nil, inset: CGFloat = 0, bottomLimit: CGFloat = 0) -> CGRect {
        let right = commsPanel.minX - TerminalMetrics.gap * scale
        let minLeft = max(visible.minX, columnMaxX ?? visible.minX) + TerminalMetrics.rightMargin * scale
        let room = max(0, right - minLeft - TerminalMetrics.connector * scale)
        let desired = CGSize(width: TerminalMetrics.defaultSize.width * scale,
                             height: TerminalMetrics.defaultSize.height * scale)
        let window = coverLeftFrame(commsPanel: commsPanel, visible: visible)
        let floor = max(window.minY, bottomLimit)
        let size = CGSize(width: min(desired.width, room),
                          height: min(desired.height, max(0, window.maxY - floor)))
        let x = right - TerminalMetrics.connector * scale - size.width
        let frameHeight = size.height / max(scale, 0.01) - 2 * inset
        let bridgeFromTop = (inset + TerminalRailLayout.bridgeY(frameHeight: frameHeight)) * scale
        let y = max(floor, min(window.maxY - size.height, anchorY + bridgeFromTop - size.height))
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

    /// Reveal geometry for a panel attached to COMMS on its right. The closed mask is empty; the bar mask starts
    /// at the panel's right edge and grows toward COMMS; the open mask includes the panel, connector and shadows.
    /// When `targetY` is below `anchorY` (TUI displaced above Slack), the mask reaches down to cover the curved bridge.
    static func leftGrow(panelRect rect: CGRect, windowSize: CGSize, anchorY: CGFloat,
                         scale: CGFloat, margin: CGFloat, phase: TerminalRevealPhase,
                         targetY: CGFloat? = nil) -> TerminalGrowGeometry {
        let barHeight = TerminalMetrics.barHeight * scale
        let connector = max(0, windowSize.width - rect.maxX)
        let barMinY = min(anchorY, targetY ?? anchorY)
        let barMaxY = max(anchorY, targetY ?? anchorY)
        let mask: CGRect
        switch phase {
        case .closed:
            mask = CGRect(x: rect.maxX, y: anchorY, width: 0, height: 0)
        case .bar:
            mask = CGRect(x: rect.maxX, y: barMinY - barHeight / 2 - margin,
                          width: connector + margin, height: (barMaxY - barMinY) + barHeight + 2 * margin)
        case .open:
            let topY = min(rect.minY, barMinY - barHeight / 2) - margin
            let bottomY = max(rect.maxY, barMaxY + barHeight / 2) + margin
            mask = CGRect(x: rect.minX - margin, y: topY,
                          width: rect.width + connector + 2 * margin, height: bottomY - topY)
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
        // The bar stays on the quick panel: below the most tabs the rail holds, above the bottom elbow.
        let halfBar = (TerminalMetrics.barHeight / 2) * scale
        let minBarY = panel.minY + (inset + TerminalRailLayout.quickTopMost) * scale + halfBar
        let maxBarY = panel.maxY - (inset + LCARSElbow.height) * scale - halfBar
        let barY = minBarY <= maxBarY ? min(max(rawBarY, minBarY), maxBarY) : panel.midY
        return TerminalConnectorPlacement(panel: panel, barY: barY, armLength: TerminalMetrics.connector, targetY: rawBarY)
    }

    /// The Terminal's bridge bar path in frame-local unscaled coordinates: horizontal when `targetY == barY`,
    /// or curving smoothly down inside the 26pt corridor to meet the QUICK anchor (and Slack's line when `stacked`).
    static func connectorPath(railX: CGFloat, inset: CGFloat, armLength: CGFloat,
                              barY: CGFloat, targetY: CGFloat, stacked: Bool) -> CGPath {
        let t = TerminalMetrics.barHeight
        let half = t / 2
        let xStart = railX - 4
        let xEnd = railX + inset + armLength
        let drop = targetY - barY
        if drop < 1 {
            return CGPath(rect: CGRect(x: xStart, y: barY - half, width: xEnd - xStart, height: t), transform: nil)
        }
        let corridorPad = max(0, (armLength - t) / 2)
        let xL = railX + inset + corridorPad
        let xR = xL + t
        let rIn = min(corridorPad, max(0, (drop - t) / 2))
        let rOut = min(rIn + t, drop)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: xStart, y: barY - half))
        p.addArc(tangent1End: CGPoint(x: xR, y: barY - half), tangent2End: CGPoint(x: xR, y: targetY - half), radius: rOut)
        p.addArc(tangent1End: CGPoint(x: xR, y: targetY - half), tangent2End: CGPoint(x: xEnd, y: targetY - half), radius: rIn)
        p.addLine(to: CGPoint(x: xEnd, y: targetY - half))
        p.addLine(to: CGPoint(x: xEnd, y: targetY + half))
        if stacked {
            p.addLine(to: CGPoint(x: xL, y: targetY + half))
        } else {
            p.addArc(tangent1End: CGPoint(x: xL, y: targetY + half), tangent2End: CGPoint(x: xL, y: barY + half), radius: rOut)
        }
        p.addArc(tangent1End: CGPoint(x: xL, y: barY + half), tangent2End: CGPoint(x: xStart, y: barY + half), radius: rIn)
        p.addLine(to: CGPoint(x: xStart, y: barY + half))
        p.closeSubpath()
        return p
    }
}
