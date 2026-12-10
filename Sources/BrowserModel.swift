import Foundation

// The browser's pure model: links, tabs and a window's tab set. The rail (v1) and the drawer (v2) each hold a
// tab set; tab ids are unique across both, so a tab keeps its live page when it moves between them.

/// Commands a focused native page sends back to the LCARS chrome.
enum BrowserKeyCommand: Equatable {
    case address, newTab, close, reload, back, forward, select(Int), cancel
}

/// A launcher, quick link or Library bookmark.
struct BrowserLink: Codable, Equatable {
    let label: String
    let url: URL
}

/// One Library group: a name, its color role and its links.
struct BrowserLibraryGroup: Codable, Equatable {
    let name: String
    let role: String
    let links: [BrowserLink]
}

/// One page.
struct BrowserTab: Codable, Equatable, Identifiable {
    let id: UUID
    let url: URL?
    let title: String

    init(id: UUID = UUID(), url: URL?, title: String = "") {
        self.id = id
        self.url = url
        self.title = title
    }
}

/// A window's tabs and which one is showing. Every change returns a new set.
struct BrowserTabSet: Equatable {
    static let maxTabs = 8

    let tabs: [BrowserTab]
    let activeID: UUID?

    init(tabs: [BrowserTab] = [], activeID: UUID? = nil) {
        self.tabs = tabs
        self.activeID = activeID
    }

    var active: BrowserTab? { tabs.first { $0.id == activeID } }
    var canOpen: Bool { tabs.count < Self.maxTabs }
    var isEmpty: Bool { tabs.isEmpty }

    func contains(_ id: UUID) -> Bool { tabs.contains { $0.id == id } }

    /// The first tab on the same site as `url`, ignoring www., so a launcher goes back to its tab.
    func tab(onHostOf url: URL) -> BrowserTab? {
        guard let host = Self.site(url) else { return nil }
        return tabs.first { $0.url.flatMap(Self.site) == host }
    }

    private static func site(_ url: URL) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Adds the tab at the end and shows it; a full set stays as it is.
    func opening(_ tab: BrowserTab) -> BrowserTabSet {
        guard canOpen, !contains(tab.id) else { return self }
        return BrowserTabSet(tabs: tabs + [tab], activeID: tab.id)
    }

    /// Removes the tab. Closing the one showing shows the next, or the one before when it was last.
    func closing(_ id: UUID) -> BrowserTabSet {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return self }
        let rest = tabs.filter { $0.id != id }
        guard id == activeID else { return BrowserTabSet(tabs: rest, activeID: activeID) }
        let next = rest.isEmpty ? nil : rest[min(index, rest.count - 1)].id
        return BrowserTabSet(tabs: rest, activeID: next)
    }

    func activating(_ id: UUID) -> BrowserTabSet {
        contains(id) ? BrowserTabSet(tabs: tabs, activeID: id) : self
    }

    /// The page reported a new address or title.
    func updating(_ id: UUID, url: URL?, title: String) -> BrowserTabSet {
        BrowserTabSet(tabs: tabs.map { $0.id == id ? BrowserTab(id: id, url: url, title: title) : $0 },
                      activeID: activeID)
    }
}

enum BrowserTabMove {
    /// The open tabs that follow `id`: its popups, then theirs, in tab order.
    static func followers(of id: UUID, in tabs: BrowserTabSet, openers: [UUID: UUID]) -> [UUID] {
        var out: [UUID] = []
        func walk(_ opener: UUID) {
            for tab in tabs.tabs where openers[tab.id] == opener && tab.id != opener && !out.contains(tab.id) {
                out.append(tab.id)
                walk(tab.id)
            }
        }
        walk(id)
        return out
    }

    /// Takes a tab out of one window's set and shows it in the other's; its popups follow while the other
    /// has room. `moved` is what actually went (the tab first). Nil when the tab isn't in `from` or `to` is full.
    static func move(_ id: UUID, from: BrowserTabSet, to: BrowserTabSet,
                     openers: [UUID: UUID] = [:]) -> (from: BrowserTabSet, to: BrowserTabSet, moved: [UUID])? {
        guard from.contains(id), to.canOpen else { return nil }
        var source = from
        var destination = to
        var moved: [UUID] = []
        for tabID in [id] + followers(of: id, in: from, openers: openers) {
            guard let tab = source.tabs.first(where: { $0.id == tabID }), destination.canOpen else { break }
            source = source.closing(tabID)
            destination = destination.opening(tab)
            moved.append(tabID)
        }
        guard moved.first == id else { return nil }
        return (source, destination.activating(id), moved)
    }
}

/// Which of SPLIT's two pages has focus: the left is the window's active tab, the right `splitSecond`.
enum BrowserPane: Equatable {
    case left, right
}

enum BrowserSplit {
    /// The pane showing a tab, or nil when it's in neither.
    static func pane(of id: UUID?, left: UUID?, right: UUID?) -> BrowserPane? {
        guard let id else { return nil }
        if id == right { return .right }
        if id == left { return .left }
        return nil
    }

    /// The tab browser commands act on: the focused pane's when SPLIT shows two different pages, else the
    /// window's active tab.
    static func target(left: UUID?, right: UUID?, split: Bool, focus: BrowserPane) -> UUID? {
        guard split, let right, right != left else { return left }
        return focus == .right ? right : left
    }

    /// A tab picked from the top bar (or ⌘1-9): it focuses the pane it's already in, else replaces the
    /// focused pane's page. The replaced tab stays open.
    static func selecting(_ id: UUID, left: UUID?, right: UUID?, split: Bool,
                          focus: BrowserPane) -> (left: UUID?, right: UUID?, focus: BrowserPane) {
        guard split else { return (id, right, .left) }
        if id == left { return (left, right, .left) }
        if id == right { return (left, right, .right) }
        return focus == .right ? (left, id, .right) : (id, right, .left)
    }

    /// The left pane's share after dragging the divider `translation` points from `start`, clamped so neither
    /// page is thinner than a quarter.
    static func ratio(start: CGFloat, translation: CGFloat, in width: CGFloat) -> CGFloat {
        guard width > 0 else { return start }
        return clamped(start + translation / width)
    }

    /// The divider dragged to `x` in a `width`-wide content.
    static func ratio(at x: CGFloat, in width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0.5 }
        return clamped(x / width)
    }

    static func clamped(_ ratio: CGFloat) -> CGFloat { max(0.25, min(0.75, ratio)) }
}

/// When a tab's page may be put into its window's view tree.
enum BrowserPageGate {
    /// A page attaches only once the window's content is fully shown. Attached while its SwiftUI wrapper is at
    /// opacity 0 (or clipped to a sliver, as the grow/drop masks start), WebKit's layer never joins the
    /// window's render tree: JavaScript, accessibility and snapshots keep working, but the page draws
    /// nothing, and toggling opacity, hiding it or reordering the window doesn't bring it back.
    static func canHost(open: Bool, libraryOut: Bool) -> Bool { open && !libraryOut }
}
