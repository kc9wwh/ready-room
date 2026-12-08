import CoreGraphics

/// Sizes of the MISSION LOGS flyout (unscaled points): a compact list, and a larger reader for one log.
enum MissionLogsMetrics {
    static let listWidth: CGFloat = 430, listHeight: CGFloat = 500
    static let readerWidth: CGFloat = 860, readerHeight: CGFloat = 1000

    /// The panel's size in a flyout window of `window`, clamped to the room beside the connector.
    static func panelSize(reading: Bool, scale: CGFloat, window: CGSize, connector: CGFloat) -> CGSize {
        let base = reading ? CGSize(width: readerWidth, height: readerHeight)
                           : CGSize(width: listWidth, height: listHeight)
        return CGSize(width: min(base.width * scale, max(0, window.width - connector * scale)),
                      height: min(base.height * scale, max(0, window.height)))
    }

    /// The panel's left edge, so its right edge sits a connector's width in from `rightEdge`.
    static func panelX(rightEdge: CGFloat, connector: CGFloat, width: CGFloat, scale: CGFloat) -> CGFloat {
        rightEdge - connector * scale - width
    }
}
