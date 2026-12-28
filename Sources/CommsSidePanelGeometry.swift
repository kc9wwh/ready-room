import CoreGraphics
import Foundation

/// Sizes, placement and reveal timings of the COMMS side panel (unscaled points; multiply by `layout.scale`).
enum CommsSidePanelMetrics {
    static let width: CGFloat = 360, right: CGFloat = 14, top: CGFloat = 6, bottom: CGFloat = 14, rail = LCARSSpec.railColumn
    static let sections = 7
    static let diagIndex = 4
    static let quickIndex = 5
    static let sysIndex = 6
    static let openDuration = 0.28, openStagger = 0.09, closeDuration = 0.2, closeStagger = 0.05

    /// Seconds before section `section` starts clipping in (top section first).
    static func openDelay(_ section: Int) -> Double { Double(section) * openStagger }
    /// Seconds before section `section` starts clipping out (bottom section first).
    static func closeDelay(_ section: Int, total: Int = sections) -> Double {
        Double(max(0, total - 1 - section)) * closeStagger
    }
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

/// Pure layout for the COMMS side panel: header, voice, missions, log, (diag,) quick, sys.
enum CommsSidePanelLayout {
    /// Returns section heights in [header, voice, missions, log, (diag,) quick, sys] order.
    /// Fixed sections are header, voice, and the tail (diag, quick, sys); the remaining vertical space is split
    /// between MISSIONS (up to its natural height) and LOG (at least `logMinimum`). `divider` is the gap between
    /// the header's top frame and the main frame (`spacing` when nil); the other gaps are `spacing`.
    static func heights(boundsHeight: CGFloat, natural: [CGFloat], spacing: CGFloat, logMinimum: CGFloat,
                        divider: CGFloat? = nil, diagMinimum: CGFloat? = nil,
                        missionsFloor: CGFloat = 0) -> [CGFloat] {
        guard natural.count >= 6 else { return natural }
        let header = natural[0], voice = natural[1]
        var tail = Array(natural[4...])
        let gaps = spacing * CGFloat(natural.count - 2) + (divider ?? spacing)
        var fixedTail = tail.reduce(0, +)
        var rest = max(0, boundsHeight - header - voice - fixedTail - gaps)
        if natural.count >= 7, let diagMin = diagMinimum, missionsFloor > 0 {
            let wantMissions = min(natural[2], missionsFloor)
            let availableForMissions = max(0, rest - logMinimum)
            if availableForMissions < wantMissions, tail[0] > diagMin {
                let shrink = min(tail[0] - diagMin, wantMissions - availableForMissions)
                tail[0] -= shrink
                fixedTail -= shrink
                rest = max(0, boundsHeight - header - voice - fixedTail - gaps)
            }
        }
        let missions = min(natural[2], max(0, rest - logMinimum))
        let log = rest - missions
        return [header, voice, missions, log] + tail
    }
}

enum DebriefMetrics {
    static let width: CGFloat = 585, connector = LCARSSpec.bridgeGap, barHeight = LCARSSpec.bridgeHeight, gap: CGFloat = 0
    static var windowWidth: CGFloat { width + connector }

    static func frame(panel: CGRect, visible: CGRect, scale: CGFloat) -> CGRect {
        let right = panel.minX - gap * scale
        let minLeft = visible.minX + CommsSidePanelMetrics.right * scale
        let room = max(0, right - minLeft)
        let w = min(windowWidth * scale, room)
        let minY = max(panel.minY, visible.minY)
        let h = max(0, panel.maxY - minY)
        return CGRect(x: right - w, y: minY, width: w, height: h)
    }

    struct ConnectorPlacement: Equatable {
        let top: CGFloat
        let barY: CGFloat
        let useTopRail: Bool
    }

    /// Top y (unscaled, top-left origin) for a debrief display of `height` centered on `anchorY` inside `boundsHeight`.
    static func panelTop(anchorY: CGFloat, height: CGFloat, in boundsHeight: CGFloat) -> CGFloat {
        let maxTop = max(0, boundsHeight - height)
        return min(max(0, anchorY - height / 2), maxTop)
    }

    /// Vertical position of the debrief panel and connector bar, kept clear of the outer elbows and the seam between sections.
    static func connectorPlacement(anchorY: CGFloat?, topHeight: CGFloat, panelHeight: CGFloat,
                                   boundsHeight: CGFloat, spacing: CGFloat = LCARSSpec.panelGap,
                                   elbow: CGFloat = LCARSSpec.outerElbow(rail: LCARSSpec.railColumn)) -> ConnectorPlacement {
        let top = anchorY.map { panelTop(anchorY: $0, height: panelHeight, in: boundsHeight) } ?? 0
        let edgeInset = min(elbow, panelHeight / 2)
        let minY = top + edgeInset
        let maxY = top + panelHeight - edgeInset
        let raw = anchorY ?? (top + panelHeight / 2)
        var barY = min(max(raw, minY), maxY)
        let seamTop = top + topHeight
        let seamBottom = seamTop + spacing
        let half = barHeight / 2
        if barY + half > seamTop && barY - half < seamBottom {
            let above = seamTop - half - 1
            let below = seamBottom + half + 1
            let canAbove = above >= minY
            let canBelow = below <= maxY
            if canAbove && canBelow {
                barY = abs(above - barY) <= abs(below - barY) ? above : below
            } else if canAbove {
                barY = above
            } else if canBelow {
                barY = below
            }
        }
        return ConnectorPlacement(top: top, barY: barY, useTopRail: barY < seamTop)
    }
}

/// Sizes and placement of the Dax ops sub-panel, which pops out to the left of the COMMS side panel.
enum DaxPanelMetrics {
    static let width: CGFloat = 520, connector = LCARSSpec.bridgeGap, barHeight = LCARSSpec.bridgeHeight, gap: CGFloat = 0
    /// The widest the panel may auto-expand: no more than double its baseline width.
    static let maxWidth: CGFloat = width * 2
    static let minTagWidth: CGFloat = 64, maxTagWidth: CGFloat = 140
    static let tagSpacing: CGFloat = 8, tagHorizontalPadding: CGFloat = 16
    /// Horizontal body padding on top of the rail: 8 leading + LCARSSpec.contentInset trailing.
    static let contentHorizontalPadding: CGFloat = 8 + LCARSSpec.contentInset
    /// Mission title row pieces shared with `MissionCard`.
    static let missionCodeWidth: CGFloat = 56, missionGap: CGFloat = 8
    static var windowWidth: CGFloat { width + connector }

    /// The window frame flush against the side panel's left edge, clamped to the visible screen. `panelWidth` is
    /// the unscaled panel body width (clamped to `width...maxWidth`) before the connector bar.
    static func frame(panel: CGRect, visible: CGRect, scale: CGFloat, panelWidth: CGFloat = width) -> CGRect {
        let right = panel.minX - gap * scale
        let minLeft = visible.minX + CommsSidePanelMetrics.right * scale
        let room = max(0, right - minLeft)
        let clampedPanel = min(max(panelWidth, width), maxWidth)
        let w = min((clampedPanel + connector) * scale, room)
        let minY = max(panel.minY, visible.minY)
        let h = max(0, panel.maxY - minY)
        return CGRect(x: right - w, y: minY, width: w, height: h)
    }
}

/// Whether a show supersedes pending bar-to-panel grow work.
enum CommsSidePanelOpening {
    /// A repeat only reframes the visible panel; its pending grow must finish.
    static func shouldCancel(wasRevealed: Bool) -> Bool { !wasRevealed }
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
