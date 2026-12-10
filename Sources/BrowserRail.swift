import CoreGraphics
import Foundation

/// One panel on the web rail: a pinned launcher, the TABS divider, a tab, or the + that opens one.
struct BrowserRailItem: Equatable {
    enum Kind: Equatable {
        case launcher(Int)
        case divider
        case tab(UUID)
        case add
    }

    let kind: Kind
    let code: String
    let label: String
    let role: String

    /// Unique down the rail, for the views.
    var key: String {
        switch kind {
        case .launcher(let i): return "launcher-\(i)"
        case .divider: return "divider"
        case .tab(let id): return id.uuidString
        case .add: return "add"
        }
    }
}

/// What the rail shows, top-down. Pure, so the order and colors are testable.
enum BrowserRail {
    static func items(launchers: [BrowserLink], tabs: BrowserTabSet) -> [BrowserRailItem] {
        let pinned = launchers.enumerated().map { i, link in
            BrowserRailItem(kind: .launcher(i), code: "⌘\(i + 1)", label: link.label,
                            role: i % 2 == 0 ? "railCore" : "railAgenda")
        }
        let divider = BrowserRailItem(kind: .divider, code: "",
                                      label: "TABS " + String(format: "%02d", tabs.tabs.count), role: "pillAllDay")
        let pages = tabs.tabs.enumerated().map { i, tab in
            BrowserRailItem(kind: .tab(tab.id), code: String(format: "%02d", i + 1), label: BrowserAddress.label(tab),
                            role: tab.id == tabs.activeID ? "accent" : "pillNext")
        }
        let add = tabs.canOpen ? [BrowserRailItem(kind: .add, code: "", label: "+", role: "pillAllDay")] : []
        return pinned + [divider] + pages + add
    }
}

/// Where the rail's panels sit, top-down in the frame's own points, x 0 at the rail's outer edge.
enum BrowserRailLayout {
    static let rail = LCARSSpec.railFlyout
    static let launcherHeight: CGFloat = 34
    static let dividerHeight: CGFloat = 18
    static let addHeight: CGFloat = 30
    static let maxTab: CGFloat = 52
    static let minTab: CGFloat = 22
    /// Below this a tab shows only its number.
    static let labelledHeight: CGFloat = 36

    /// Under the top elbow, a panel gap down.
    static var top: CGFloat { LCARSElbow.height + LCARSSpec.panelGap }
    /// The bottom elbow (LIBRARY) and a gap above it.
    static var bottomRoom: CGFloat { LCARSElbow.height + LCARSSpec.panelGap }

    /// The panels for a frame `height` tall: fixed launchers, divider and +, and the tabs sharing what's left.
    static func frames(items: [BrowserRailItem], height: CGFloat) -> [CGRect] {
        let tabCount = items.filter { if case .tab = $0.kind { return true }; return false }.count
        let fixed = items.reduce(CGFloat(0)) { $0 + (fixedHeight($1.kind) ?? 0) }
        let gaps = CGFloat(max(0, items.count - 1)) * LCARSSpec.panelGap
        let room = height - top - bottomRoom - fixed - gaps
        let tab = tabCount == 0 ? maxTab : min(maxTab, max(minTab, (room / CGFloat(tabCount)).rounded(.down)))
        var y = top
        return items.map { item in
            let h = fixedHeight(item.kind) ?? tab
            defer { y += h + LCARSSpec.panelGap }
            return CGRect(x: 0, y: y, width: rail, height: h)
        }
    }

    private static func fixedHeight(_ kind: BrowserRailItem.Kind) -> CGFloat? {
        switch kind {
        case .launcher: return launcherHeight
        case .divider: return dividerHeight
        case .add: return addHeight
        case .tab: return nil
        }
    }
}
