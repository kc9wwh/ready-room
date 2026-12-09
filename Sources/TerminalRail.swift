import CoreGraphics
import Foundation

/// A live shell tab as the rail sees it.
struct TerminalRailTab: Equatable {
    let id: Int
}

/// One panel on the terminal's right rail: a shell tab, or the + that opens another.
struct TerminalRailItem: Equatable {
    enum Kind: Equatable {
        case tab(Int)
        case add
    }

    let kind: Kind
    let code: String
    let label: String
    /// The open tab is accent, the others railAgenda, the + pillAllDay.
    let role: String
}

/// What the rail shows. Pure, so the order and colors are testable.
enum TerminalRail {
    /// The most tabs the rail holds above the quick panel.
    static let maxTabs = 6

    /// Whether the + (and ⌘T) may open another tab.
    static func canOpen(count: Int) -> Bool { count < maxTabs }

    /// The tabs numbered down the rail, as ⌘1-9 count them, then a + while there's room.
    static func items(tabs: [TerminalRailTab], active: Int?) -> [TerminalRailItem] {
        let panels = tabs.enumerated().map { index, tab in
            TerminalRailItem(kind: .tab(tab.id), code: String(format: "%02d", index + 1), label: "ZSH",
                             role: tab.id == active ? "accent" : "railAgenda")
        }
        guard canOpen(count: tabs.count) else { return panels }
        return panels + [TerminalRailItem(kind: .add, code: "", label: "+", role: "pillAllDay")]
    }
}

/// Where the rail's panels sit, top-down in the frame's own points, x 0 at the rail's left edge.
enum TerminalRailLayout {
    /// The terminal is a flyout: the 40 rail.
    static let rail = LCARSSpec.railFlyout
    static let maxTabHeight: CGFloat = 60
    static let minTabHeight: CGFloat = 26
    static let addHeight: CGFloat = 40
    /// Below this a panel shows only its number.
    static let labelledHeight: CGFloat = 40

    /// The run of rail the tabs and + share, above the quick panel: four full panels' worth.
    static var tabBudget: CGFloat { 4 * maxTabHeight + 3 * LCARSSpec.panelGap }

    /// Each tab's height with `count` tabs: full height while they fit, then shared evenly.
    static func tabHeight(count: Int) -> CGFloat {
        guard count > 0 else { return maxTabHeight }
        let add = TerminalRail.canOpen(count: count) ? addHeight + LCARSSpec.panelGap : 0
        let room = tabBudget - add - CGFloat(count - 1) * LCARSSpec.panelGap
        return min(maxTabHeight, max(minTabHeight, (room / CGFloat(count)).rounded(.down)))
    }

    /// The first panel's top: under the top elbow, a panel gap down.
    static var tabsTop: CGFloat { LCARSElbow.height + LCARSSpec.panelGap }

    /// The panels for the given heights, 5 apart.
    static func panelFrames(heights: [CGFloat]) -> [CGRect] {
        var y = tabsTop
        return heights.map { h in
            defer { y += h + LCARSSpec.panelGap }
            return CGRect(x: 0, y: y, width: rail, height: h)
        }
    }

    /// The quick panel's top: a panel gap below the last panel, or right under the top elbow.
    static func quickTop(after frames: [CGRect]) -> CGFloat {
        frames.last.map { $0.maxY + LCARSSpec.panelGap } ?? tabsTop
    }

    /// The quick panel's top with a full rail, the most the rail ever holds above it.
    static var quickTopMost: CGFloat { tabsTop + tabBudget + LCARSSpec.panelGap }

    /// The bridge's middle: halfway down the quick panel's straight run at its shortest, so it lands on the
    /// quick panel whatever the tab count.
    static func bridgeY(frameHeight: CGFloat) -> CGFloat {
        (quickTopMost + frameHeight - LCARSElbow.height) / 2
    }
}
