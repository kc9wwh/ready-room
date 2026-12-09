import Foundation

/// LCARS R2 frame measurements. The rules behind them are in docs/design/lcars-r2.md.
enum LCARSSpec {
    /// The column's and the side panel's rail.
    static let railColumn: CGFloat = 72
    /// A flyout's rail.
    static let railFlyout: CGFloat = 40
    /// Every bar's height.
    static let bar: CGFloat = 22
    /// The bars' half-round end caps.
    static let capRadius: CGFloat = 11
    /// The inner corner of every frame: 2 × bar.
    static let innerCorner: CGFloat = 44
    /// Between rail panels.
    static let panelGap: CGFloat = 5
    /// Between bar segments.
    static let segmentGap: CGFloat = 8
    /// Between a top frame and a main frame.
    static let frameDivider: CGFloat = 10
    /// A connector ("bridge") bar's height.
    static let bridgeHeight: CGFloat = 14
    /// A connector bar's length.
    static let bridgeGap: CGFloat = 26
    /// How far content starts past the rail's inner edge.
    static let contentInset: CGFloat = 24
    /// The narrowest an end cap is drawn.
    static let capMinWidth: CGFloat = 34

    /// The outer elbow radius for a rail: 2/3 of it, rounded, never under 28.
    static func outerElbow(rail: CGFloat) -> CGFloat { max(28, (rail * 2 / 3).rounded()) }
}
