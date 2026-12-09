import CoreGraphics
import Foundation

/// A live session tab as the rail sees it.
struct TerminalRailTab: Equatable {
    let id: Int
    let launcher: TerminalLauncher
}

/// One panel on the terminal's right rail: a session tab, or the + that starts the next idle launcher.
struct TerminalRailItem: Equatable {
    enum Kind: Equatable {
        case tab(Int)
        case add(TerminalLauncher)
    }

    let kind: Kind
    let code: String
    let label: String
    /// The open session is accent, live ones railAgenda, the + pillAllDay.
    let role: String
}

/// What the rail shows. Pure, so the order and colors are testable.
enum TerminalRail {
    /// The first launcher, in rail order, without a live tab.
    static func nextLauncher(live: Set<TerminalLauncher>) -> TerminalLauncher? {
        TerminalLauncher.allCases.first { !live.contains($0) }
    }

    /// The tabs in the order given (the pane's), then a + when a launcher is idle.
    static func items(tabs: [TerminalRailTab], active: Int?) -> [TerminalRailItem] {
        let panels = tabs.map { tab in
            TerminalRailItem(kind: .tab(tab.id), code: tab.launcher.code, label: tab.launcher.railLabel,
                             role: tab.id == active ? "accent" : "railAgenda")
        }
        guard let next = nextLauncher(live: Set(tabs.map(\.launcher))) else { return panels }
        return panels + [TerminalRailItem(kind: .add(next), code: "", label: "+", role: "pillAllDay")]
    }
}

/// Where the rail's panels sit, top-down in the frame's own points, x 0 at the rail's left edge.
enum TerminalRailLayout {
    /// The terminal is a flyout: the 40 rail.
    static let rail = LCARSSpec.railFlyout
    static let tabHeight: CGFloat = 60
    static let addHeight: CGFloat = 48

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

    /// The quick panel's top with every launcher live, the most the rail ever holds above it.
    static var quickTopMost: CGFloat {
        quickTop(after: panelFrames(heights: Array(repeating: tabHeight, count: TerminalLauncher.allCases.count)))
    }

    /// The bridge's middle: halfway down the quick panel's straight run at its shortest, so it lands on the
    /// quick panel whatever the tab count.
    static func bridgeY(frameHeight: CGFloat) -> CGFloat {
        (quickTopMost + frameHeight - LCARSElbow.height) / 2
    }
}
