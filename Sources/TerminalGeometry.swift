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
    static let contentInsets = TerminalInsets(top: 30, left: 6, bottom: 30, right: 40)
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
    static func terminalPanel(commsPanel: CGRect, visible: CGRect, scale: CGFloat, anchorY: CGFloat) -> CGRect {
        let right = commsPanel.minX - TerminalMetrics.gap * scale
        let minLeft = visible.minX + TerminalMetrics.rightMargin * scale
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
