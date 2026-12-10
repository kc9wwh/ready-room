import CoreGraphics
import Foundation

/// A screen as the drawer sees it, in screen points (bottom-left origin). `safeTop` and the two auxiliary
/// areas come from NSScreen and say where a notch is.
struct BrowserScreen: Equatable {
    let frame: CGRect
    let visible: CGRect
    let safeTop: CGFloat
    let auxLeft: CGRect?
    let auxRight: CGRect?
}

/// Where the rail's panel goes: right of the column, a bridge away, level with the WEB row.
enum BrowserRailGeometry {
    /// Wide enough for a web app: the rail and toolbar take about 56, leaving over 1000 for the page.
    static let size = CGSize(width: 1120, height: 760)
    static let toolbarHeight: CGFloat = 24
    /// Between the bars and what's inside the frame.
    static let gap: CGFloat = 8

    /// The toolbar row, under the top bar, in the frame's own points.
    static func toolbarRect(frame size: CGSize) -> CGRect {
        let left = LCARSSpec.railFlyout + 12
        return CGRect(x: left, y: LCARSSpec.bar + gap, width: max(0, size.width - left - 4), height: toolbarHeight)
    }

    /// The page: right of the rail, under the toolbar, above the bottom bar.
    static func pageRect(frame size: CGSize) -> CGRect {
        let bar = toolbarRect(frame: size)
        let top = bar.maxY + gap
        let bottom = LCARSSpec.bar + gap
        return CGRect(x: bar.minX, y: top, width: bar.width, height: max(0, size.height - top - bottom))
    }

    static func panel(columnMaxX: CGFloat, anchorY: CGFloat, visible: CGRect, scale: CGFloat) -> CGRect {
        let x = columnMaxX + LCARSSpec.bridgeGap * scale
        // As wide as asked, but never off the screen (the flyout window ends there too).
        let w = max(0, min(size.width * scale, visible.maxX - x))
        let h = min(size.height * scale, visible.height)
        let y = max(visible.minY, min(anchorY - h / 2, visible.maxY - h))
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

/// The v2 drawer: a pod hanging from the top center of the screen, and its handle while it's put away. On a
/// notched laptop with the menu bar hidden the drawer's top bar runs along the screen's top edge and splits
/// around the notch, and the handle cradles under it.
enum BrowserDrawerGeometry {
    static let margin: CGFloat = 24
    static let maxWidth: CGFloat = 1440
    static let heightFraction: CGFloat = 0.9
    static let handleSize = CGSize(width: 260, height: 26)
    /// Clearance either side of the notch.
    static let notchPad: CGFloat = 12

    /// The notch's x range in screen points, when nothing covers it: the menu bar is hidden or the app is
    /// full screen. Nil on a screen without one.
    static func notch(_ s: BrowserScreen) -> ClosedRange<CGFloat>? {
        guard s.safeTop > 0, let left = s.auxLeft, let right = s.auxRight, right.minX > left.maxX,
              s.visible.maxY > s.frame.maxY - s.safeTop + 0.5 else { return nil }
        return left.maxX...right.minX
    }

    static func drawerRect(_ s: BrowserScreen) -> CGRect {
        let exposed = notch(s)
        let top = exposed == nil ? s.visible.maxY : s.frame.maxY
        let w = min(maxWidth, s.visible.width - 2 * margin)
        let h = ((top - s.visible.minY) * heightFraction).rounded()
        // Over an exposed notch the bar must straddle it, so center on the screen; otherwise on what's usable.
        let center = exposed == nil ? s.visible.midX : s.frame.midX
        let x = min(max(center - w / 2, s.visible.minX + margin), s.visible.maxX - margin - w)
        return CGRect(x: x.rounded(), y: top - h, width: w, height: h)
    }

    static func handleRect(_ s: BrowserScreen) -> CGRect {
        let size = handleSize
        guard let gap = notch(s) else {
            return CGRect(x: (s.visible.midX - size.width / 2).rounded(), y: s.visible.maxY - size.height,
                          width: size.width, height: size.height)
        }
        let w = max(size.width, gap.upperBound - gap.lowerBound + 2 * notchPad)
        let mid = (gap.lowerBound + gap.upperBound) / 2
        return CGRect(x: (mid - w / 2).rounded(), y: s.frame.maxY - s.safeTop - size.height, width: w,
                      height: size.height)
    }

    /// The notch in the drawer's own x, padded, for the top bar to leave open.
    static func notchGap(in drawer: CGRect, _ s: BrowserScreen) -> ClosedRange<CGFloat>? {
        guard let gap = notch(s) else { return nil }
        return (gap.lowerBound - drawer.minX - notchPad)...(gap.upperBound - drawer.minX + notchPad)
    }

    static let toolbarHeight: CGFloat = 26

    /// The toolbar row under the top bar, between the two rails, in the drawer's own points.
    static func toolbarRect(frame size: CGSize) -> CGRect {
        let side = LCARSSpec.railFlyout + 16
        return CGRect(x: side, y: LCARSSpec.bar + 10, width: max(0, size.width - 2 * side), height: toolbarHeight)
    }

    /// The page (or the split's two), under the toolbar, above the bottom bar.
    static func pageRect(frame size: CGSize) -> CGRect {
        let bar = toolbarRect(frame: size)
        let top = bar.maxY + 10
        return CGRect(x: bar.minX, y: top, width: bar.width, height: max(0, size.height - top - LCARSSpec.bar - 10))
    }

    /// The handle's words: "RR-01 BROWSER · 05 TABS ▾", the arrow saying which way it goes.
    static func handleTitle(tabs: Int, open: Bool) -> String {
        let count = tabs > 0 ? String(format: " · %02d TABS", tabs) : ""
        return "RR-01 BROWSER" + count + (open ? " ▴" : " ▾")
    }

    /// How many tabs sit left of the notch; the odd one goes left.
    static func leftTabs(count: Int) -> Int { (count + 1) / 2 }

    /// SPLIT: two panes with the frame divider between; neither thinner than a quarter.
    static func splitPanes(_ content: CGRect, ratio: CGFloat) -> (CGRect, CGRect) {
        let gap = LCARSSpec.frameDivider
        let r = max(0.25, min(0.75, ratio))
        let left = ((content.width - gap) * r).rounded()
        let a = CGRect(x: content.minX, y: content.minY, width: left, height: content.height)
        let b = CGRect(x: a.maxX + gap, y: content.minY, width: content.width - left - gap, height: content.height)
        return (a, b)
    }
}
