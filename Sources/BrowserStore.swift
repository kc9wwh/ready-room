import AppKit
import Combine
import Foundation

/// A request for the caret in one window's address field; the serial makes each request new.
struct BrowserFocusRequest: Equatable {
    let window: BrowserWindowKind?
    let serial: Int
}

/// Which browser window a tab lives in: the rail flyout (v1) or the top drawer (v2).
enum BrowserWindowKind: Equatable {
    case rail, drawer
}

/// Both browser windows' tabs, over one engine and so one profile: cookies and sign-ins are shared, and a tab
/// moves between the rail and the drawer without reloading.
@MainActor
final class BrowserStore: ObservableObject {
    @Published private(set) var rail = BrowserTabSet()
    @Published private(set) var drawer = BrowserTabSet()
    /// The drawer shows two pages side by side; the second is `splitSecond`.
    @Published var split = false
    @Published private(set) var splitSecond: UUID?
    @Published var splitRatio: CGFloat = 0.5
    /// The Library is out over the page, in the rail or the drawer.
    @Published var library: BrowserWindowKind?
    /// Bumped to put the caret in that window's address field (⌘L, ⌘T).
    @Published private(set) var addressFocus = BrowserFocusRequest(window: nil, serial: 0)

    let engine: BrowserEngine
    private let config: () -> BrowserConfig
    private let bookmarksFile: BrowserBookmarksFile?
    private let sessionFile: BrowserSessionFile?
    private var restoredRailPages = false
    @Published private var bookmarks: BrowserBookmarks
    /// Asks the drawer to come down (EXPAND from the rail).
    var onShowDrawer: (() -> Void)?
    /// Esc from a native page hides the window that owns it.
    var onHideWindow: ((BrowserWindowKind) -> Void)?
    /// DAX: hand the showing page and its selected text to Dax. Nil until COMMS wires it, which greys the button.
    var onAskDax: ((BrowserTab, String) -> Void)?
    /// + ADD THIS PAGE in the Library. Nil until bookmarks are stored, which hides the button.
    var onAddBookmark: ((BrowserTab) -> Void)?

    init(engine: BrowserEngine, config: @escaping () -> BrowserConfig,
         bookmarksFile: BrowserBookmarksFile? = nil, sessionFile: BrowserSessionFile? = nil) {
        self.engine = engine
        self.config = config
        self.bookmarksFile = bookmarksFile
        self.sessionFile = sessionFile
        bookmarks = bookmarksFile?.load(fallback: config()) ?? BrowserBookmarks(config: config())
        if let sessionFile { rail = sessionFile.load() }
        engine.onChange = { [weak self] id, url, title in self?.update(id, url: url, title: title) }
        engine.onPopup = { [weak self] opener, popup, url in self?.openPopup(opener, popup: popup, url: url) ?? false }
        engine.onPageClose = { [weak self] popup, opener in self?.pageClosed(popup, opener: opener) }
        engine.onKey = { [weak self] tab, command in self?.key(command, from: tab) }
        if bookmarksFile != nil {
            onAddBookmark = { [weak self] tab in self?.addBookmark(tab) }
        }
        restoredRailPages = sessionFile == nil
    }

    /// Restore only when the rail is actually shown: a disabled browser must not make network requests at launch.
    func restoreRailPages() {
        guard !restoredRailPages else { return }
        restoredRailPages = true
        for tab in rail.tabs {
            if let url = tab.url { engine.load(url, in: tab.id) }
        }
    }

    var launchers: [BrowserLink] { config().launchers }
    var quickLinks: [BrowserLink] { bookmarks.quickLinks }
    var libraryGroups: [BrowserLibraryGroup] { bookmarks.library }

    func tabs(_ w: BrowserWindowKind) -> BrowserTabSet { w == .rail ? rail : drawer }

    private func set(_ w: BrowserWindowKind, _ tabs: BrowserTabSet) {
        if w == .rail {
            rail = tabs
            saveRail()
        } else {
            drawer = tabs
            reconcileSplit()
        }
    }

    /// One native page can only be in one pane. Keep the second pane on a tab other than the active left page.
    private func reconcileSplit() {
        guard split else { return }
        if splitSecond == nil || splitSecond == drawer.activeID || !drawer.contains(splitSecond!) {
            splitSecond = drawer.tabs.first { $0.id != drawer.activeID }?.id
        }
    }

    private func saveRail() {
        guard let sessionFile else { return }
        do {
            try sessionFile.save(rail)
        } catch {
            NSLog("Ready Room: couldn't save browser tabs: %@", error.localizedDescription)
        }
    }

    // MARK: Tabs

    /// A new tab, shown, loading `url` (nil: a blank tab with the caret in the address field).
    func open(_ url: URL?, in w: BrowserWindowKind) {
        let tabs = tabs(w)
        guard tabs.canOpen else { return focusAddress(in: w) }
        let tab = BrowserTab(url: url)
        set(w, tabs.opening(tab))
        if let url {
            engine.load(url, in: tab.id)
            engine.focus(tab.id)
        } else {
            focusAddress(in: w)
        }
    }

    /// A pinned launcher: back to its tab when one is open on that site, else a new one.
    func launch(_ index: Int, in w: BrowserWindowKind) {
        guard launchers.indices.contains(index) else { return }
        follow(launchers[index], in: w)
    }

    /// A quick link or bookmark: like a launcher.
    func follow(_ link: BrowserLink, in w: BrowserWindowKind) {
        library = nil
        if let tab = tabs(w).tab(onHostOf: link.url) {
            set(w, tabs(w).activating(tab.id))
            if tab.url != link.url { engine.load(link.url, in: tab.id) }
            engine.focus(tab.id)
        } else {
            open(link.url, in: w)
        }
    }

    /// The address field's Return: loads in the showing tab, or a new one when there's none.
    func navigate(_ typed: String, in w: BrowserWindowKind) {
        guard let url = BrowserAddress.resolve(typed) else { return }
        guard let active = tabs(w).active else { return open(url, in: w) }
        set(w, tabs(w).updating(active.id, url: url, title: ""))
        engine.load(url, in: active.id)
        engine.focus(active.id)
    }

    func activate(_ id: UUID, in w: BrowserWindowKind) {
        set(w, tabs(w).activating(id))
        engine.focus(id)
    }

    func close(_ id: UUID, in w: BrowserWindowKind) {
        guard tabs(w).contains(id) else { return }
        set(w, tabs(w).closing(id))
        if splitSecond == id { splitSecond = nil }
        engine.close(id)
        if let active = tabs(w).active { engine.focus(active.id) }
    }

    func closeActive(in w: BrowserWindowKind) {
        if let id = tabs(w).active?.id { close(id, in: w) }
    }

    /// Hands a tab to the other window, page and all.
    func move(_ id: UUID, to w: BrowserWindowKind) {
        let from: BrowserWindowKind = w == .rail ? .drawer : .rail
        guard let moved = BrowserTabMove.move(id, from: tabs(from), to: tabs(w)) else { return }
        set(from, moved.from)
        set(w, moved.to)
        if splitSecond == id { splitSecond = nil }
        engine.focus(id)
    }

    /// The rail's EXPAND: its showing tab goes to the drawer, which comes down.
    func expandActive() {
        if let id = rail.active?.id { move(id, to: .drawer) }
        onShowDrawer?()
    }

    /// ⌘1-9 on the drawer's tabs, and ⌘1-5 on the rail's launchers.
    func select(numbered n: Int, in w: BrowserWindowKind) {
        if w == .rail { return launch(n - 1, in: w) }
        let tabs = drawer.tabs
        guard n >= 1, n <= tabs.count else { return }
        activate(tabs[n - 1].id, in: w)
    }

    // MARK: Page commands

    func back(in w: BrowserWindowKind) { if let id = tabs(w).active?.id { engine.goBack(id) } }
    func forward(in w: BrowserWindowKind) { if let id = tabs(w).active?.id { engine.goForward(id) } }
    func reload(in w: BrowserWindowKind) { if let id = tabs(w).active?.id { engine.reload(id) } }
    func passwords(in w: BrowserWindowKind) { if let id = tabs(w).active?.id { engine.showPasswordManager(for: id) } }

    /// DAX gets the selection as it was on this page. If the tab closes while WebKit reads it, send nothing.
    func askDax(_ tab: BrowserTab) {
        guard let onAskDax else { return }
        Task { [weak self] in
            guard let self else { return }
            let selection = await engine.selectedText(for: tab.id)
            guard rail.contains(tab.id) || drawer.contains(tab.id) else { return }
            onAskDax(tab, selection)
        }
    }

    private func key(_ command: BrowserKeyCommand, from tab: UUID) {
        guard let w = [BrowserWindowKind.rail, .drawer].first(where: { tabs($0).contains(tab) }) else { return }
        switch command {
        case .address: focusAddress(in: w)
        case .newTab: open(nil, in: w)
        case .close: close(tab, in: w)
        case .reload: engine.reload(tab)
        case .back: engine.goBack(tab)
        case .forward: engine.goForward(tab)
        case .select(let n): select(numbered: n, in: w)
        case .cancel: onHideWindow?(w)
        }
    }

    func focusAddress(in w: BrowserWindowKind) {
        addressFocus = BrowserFocusRequest(window: w, serial: addressFocus.serial + 1)
    }

    func toggleLibrary(in w: BrowserWindowKind) { library = library == w ? nil : w }

    // MARK: Split

    /// SPLIT: the showing tab on the left, the next one (or a new blank) on the right.
    func toggleSplit() {
        split.toggle()
        guard split else { return }
        let others = drawer.tabs.filter { $0.id != drawer.activeID }
        if let next = others.first {
            splitSecond = next.id
        } else if drawer.canOpen {
            let tab = BrowserTab(url: nil)
            drawer = BrowserTabSet(tabs: drawer.tabs + [tab], activeID: drawer.activeID)
            splitSecond = tab.id
        }
    }

    /// The split's right pane, when it's out and its tab still exists.
    var splitTab: BrowserTab? {
        guard split, let id = splitSecond, id != drawer.activeID else { return nil }
        return drawer.tabs.first { $0.id == id }
    }

    private func update(_ id: UUID, url: URL?, title: String) {
        for w in [BrowserWindowKind.rail, .drawer] where tabs(w).contains(id) {
            set(w, tabs(w).updating(id, url: url, title: title))
        }
    }

    // MARK: Engine callbacks and bookmarks

    private func openPopup(_ opener: UUID, popup: UUID, url: URL?) -> Bool {
        for w in [BrowserWindowKind.rail, .drawer] where tabs(w).contains(opener) {
            let next = BrowserPopupRules.opened(BrowserTab(id: popup, url: url), opener: opener, in: tabs(w))
            guard next.contains(popup) else { return false }
            set(w, next)
            engine.focus(popup)
            return true
        }
        return false
    }

    private func pageClosed(_ popup: UUID, opener: UUID?) {
        for w in [BrowserWindowKind.rail, .drawer] where tabs(w).contains(popup) {
            set(w, BrowserPopupRules.closed(popup, opener: opener, in: tabs(w)))
            if splitSecond == popup { splitSecond = nil }
            engine.close(popup)
            if let active = tabs(w).active { engine.focus(active.id) }
            return
        }
    }

    private func addBookmark(_ tab: BrowserTab) {
        guard let bookmarksFile, tab.url != nil else { return }
        let updated = bookmarks.adding(tab)
        guard updated != bookmarks else { return }
        bookmarks = updated
        do {
            try bookmarksFile.save(updated)
        } catch {
            NSLog("Ready Room: couldn't save bookmarks: %@", error.localizedDescription)
        }
    }
}

extension BrowserStore: BrowserToolSource {
    func browserToolTabs() -> [BrowserToolTab] {
        [BrowserWindowKind.rail, .drawer].flatMap { w in
            tabs(w).tabs.map { tab in
                BrowserToolTab(id: tab.id, window: w == .rail ? "rail" : "drawer",
                               active: tabs(w).activeID == tab.id, url: tab.url, title: tab.title)
            }
        }
    }

    func browserToolPageText(id: UUID) async -> (tab: BrowserToolTab, text: String)? {
        let text = await engine.pageText(for: id)
        guard let tab = browserToolTabs().first(where: { $0.id == id }) else { return nil }
        return (tab, text)
    }
}
