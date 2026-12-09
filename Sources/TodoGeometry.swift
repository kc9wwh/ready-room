import CoreGraphics

/// Where the task flyout's panels go, in screen coordinates (bottom-left origin). Sizes come in already
/// multiplied by `layout.scale`.
enum TodoGeometry {
    /// Scale-1 sizes of the flyout's panels.
    static let detailSize = CGSize(width: 374, height: 400)
    static let backlogWidth = TodoBacklogLayout.width

    /// Centered vertically on the row that opened it, kept fully on screen.
    static func detailRect(anchorY: CGFloat, x: CGFloat, size: CGSize, bounds: CGRect) -> CGRect {
        let y = clamp(anchorY - size.height / 2, bounds.minY, bounds.maxY - size.height)
        return CGRect(x: clamp(x, bounds.minX, bounds.maxX - size.width), y: y, width: size.width, height: size.height)
    }

    /// Sits on the TASKS header's bottom edge and grows upward, as far as the screen allows.
    static func backlogRect(headerBottomY: CGFloat, x: CGFloat, size: CGSize, bounds: CGRect) -> CGRect {
        let y = clamp(headerBottomY, bounds.minY, bounds.maxY)
        let h = min(size.height, bounds.maxY - y)
        return CGRect(x: clamp(x, bounds.minX, bounds.maxX - size.width), y: y, width: size.width, height: h)
    }

    /// Corner radii of a panel's outline: the rail's elbows on its side, round caps on the other.
    struct PanelOutline: Equatable {
        let topLeading: CGFloat
        let bottomLeading: CGFloat
        let bottomTrailing: CGFloat
        let topTrailing: CGFloat
    }

    /// The outline radii for a panel whose rail is on the left or the right.
    static func outline(railOnRight: Bool, elbow: CGFloat, cap: CGFloat) -> PanelOutline {
        railOnRight
            ? PanelOutline(topLeading: cap, bottomLeading: cap, bottomTrailing: elbow, topTrailing: elbow)
            : PanelOutline(topLeading: elbow, bottomLeading: elbow, bottomTrailing: cap, topTrailing: cap)
    }

    private static func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { max(lo, min(v, max(lo, hi))) }
}
