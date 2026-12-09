import CoreGraphics
import Foundation

/// The debrief display's R2 frame: a 40 flyout rail on the right, the TEAM panel and its top elbow above,
/// the LOG panel and its bottom elbow below, and where the bridge from the mission card meets it.
/// Foundation-only, so tests/DebriefChromeTests.swift covers it.
enum DebriefFrame {
    static let rail = LCARSSpec.railFlyout
    /// The elbow's width: rail + inner corner, where the bar's first segment starts.
    static var elbowWidth: CGFloat { LCARSElbow.armEnd(rail: rail) }
    /// The elbow's height: bar + inner corner.
    static var elbowHeight: CGFloat { LCARSElbow.height }
    /// The visualizer, state and TALK/HIDE column.
    static let leftColumn: CGFloat = 140
    static let columnGap: CGFloat = 16
    /// The log's YOU / leader labels, as wide as COMMS's.
    static let whoWidth: CGFloat = 48
    /// Content starts past the end cap's curve and stops 24 short of the rail.
    static let contentLeading: CGFloat = 12
    static var contentTrailing: CGFloat { rail + LCARSSpec.contentInset }
    /// The CLOSE end cap on the top bar.
    static let closeWidth: CGFloat = 70
    /// The LOG frame never gets shorter than its elbow plus a 44 rail panel.
    static var minLog: CGFloat { elbowHeight + 44 }
    /// How far the bridge reaches into the rail, so fractional scales leave no seam.
    static let bridgeOverlap: CGFloat = 4

    struct Placement: Equatable {
        /// The panel's top in the window, backdrop inset included.
        let top: CGFloat
        /// The LOG frame's height.
        let logHeight: CGFloat
        /// The whole panel's height, backdrop inset included.
        let height: CGFloat
        /// The bridge's center line, in window coordinates.
        let barY: CGFloat
    }

    /// Where the bridge's center may sit, from the frame's top: on the TEAM panel's straight rail, clear of the
    /// top inner corner, the TEAM/LOG seam and the bottom inner corner.
    static func bridgeRange(teamHeight: CGFloat, frameHeight: CGFloat) -> ClosedRange<CGFloat> {
        let half = LCARSSpec.bridgeHeight / 2
        let low = elbowHeight + half
        let high = min(teamHeight, frameHeight - elbowHeight) - half
        return low...max(low, high)
    }

    /// Sizes the LOG frame and places the panel so the card's center meets the TEAM panel: centered on the card
    /// when that lands in TEAM, moved just enough when it doesn't, and kept inside the window.
    static func place(teamHeight: CGFloat, logWanted: CGFloat, anchorY: CGFloat?, bounds: CGFloat, inset: CGFloat) -> Placement {
        let gap = LCARSSpec.panelGap
        let room = max(0, bounds - 2 * inset - teamHeight - gap)
        let logHeight = min(room, max(minLog, logWanted))
        let frameHeight = teamHeight + gap + logHeight
        let height = frameHeight + 2 * inset
        let range = bridgeRange(teamHeight: teamHeight, frameHeight: frameHeight)
        guard let anchorY else {
            let barY = bridgeY(anchorY: nil, frameTop: inset, teamHeight: teamHeight, frameHeight: frameHeight)
            return Placement(top: 0, logHeight: logHeight, height: height, barY: barY)
        }
        var top = anchorY - height / 2
        let local = anchorY - top - inset
        if local > range.upperBound { top = anchorY - inset - range.upperBound }
        if local < range.lowerBound { top = anchorY - inset - range.lowerBound }
        top = min(max(0, top), max(0, bounds - height))
        let barY = bridgeY(anchorY: anchorY, frameTop: top + inset, teamHeight: teamHeight, frameHeight: frameHeight)
        return Placement(top: top, logHeight: logHeight, height: height, barY: barY)
    }

    /// The bridge's center line for a frame already placed: the card's center, kept in `bridgeRange`; the
    /// frame's middle without a card. The frame shell draws the bridge from this.
    static func bridgeY(anchorY: CGFloat?, frameTop: CGFloat, teamHeight: CGFloat, frameHeight: CGFloat) -> CGFloat {
        let range = bridgeRange(teamHeight: teamHeight, frameHeight: frameHeight)
        return frameTop + clamp((anchorY ?? frameTop + frameHeight / 2) - frameTop, range)
    }

    private static func clamp(_ v: CGFloat, _ r: ClosedRange<CGFloat>) -> CGFloat { min(max(v, r.lowerBound), r.upperBound) }
}
