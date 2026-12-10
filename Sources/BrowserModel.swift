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
    /// Takes a tab out of one window's set and shows it in the other's. Nil when the tab isn't in `from` or
    /// `to` is full.
    static func move(_ id: UUID, from: BrowserTabSet, to: BrowserTabSet) -> (from: BrowserTabSet, to: BrowserTabSet)? {
        guard let tab = from.tabs.first(where: { $0.id == id }), to.canOpen else { return nil }
        return (from.closing(id), to.opening(tab))
    }
}
