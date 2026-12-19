import AppKit
import Foundation

/// The TUI pane's tabs: each one is a live login shell with its own PTY, screen and scrollback, listed down the
/// frame's right rail. Minimizing the pane keeps them all running; only closing a tab (or its shell exiting) ends one.
@MainActor
final class TerminalTabsModel: ObservableObject {
    struct Tab: Identifiable {
        let id: Int
        let session: TerminalSession
    }

    @Published private(set) var tabs: [Tab] = []
    @Published private(set) var activeID: Int?

    /// The last tab ended, so the pane has nothing left to show.
    var onEmpty: (() -> Void)?
    /// The active tab changed, so the pane should give it the keyboard.
    var onActiveChange: ((TerminalSession) -> Void)?
    /// The tab count changed, for the QUICK pill.
    var onTabsChange: ((Int) -> Void)?

    private var order = TerminalTabOrder()
    let home: String
    private var viewportSize: CGSize = .zero
    private var screenScale: CGFloat = 2
    /// Weak: the pane owns the tabs, and each tab's view reaches the pane through its session.
    weak var flyout: TerminalFlyoutWindow?

    init(home: String = FileManager.default.homeDirectoryForCurrentUser.path) {
        self.home = home
    }

    var isEmpty: Bool { tabs.isEmpty }

    var activeTab: Tab? { tabs.first { $0.id == activeID } }

    /// The rail's panels: the tabs in order, then a + while there's room.
    var railItems: [TerminalRailItem] {
        TerminalRail.items(tabs: tabs.map { TerminalRailTab(id: $0.id) }, active: activeID)
    }

    /// The viewport the pane last laid out, so a tab opened while the pane is out starts at the right grid.
    func setViewport(size: CGSize, screenScale: CGFloat) {
        viewportSize = size
        self.screenScale = screenScale
    }

    /// The + and ⌘T: opens a login shell in a new tab and makes it active. Nothing happens on a full rail.
    func openTab() {
        guard TerminalRail.canOpen(count: tabs.count) else { return }
        let session = TerminalSession()
        add(session)
        if viewportSize.width > 0 && viewportSize.height > 0 {
            session.resize(viewportSize: viewportSize, screenScale: screenScale)
        }
        session.start(home: home)
    }

    /// Types a line into the active tab's shell and runs it, as if it were typed. The PTY buffers the
    /// line until the shell's line editor is ready, so this is safe right after `openTab`.
    func run(_ command: String) {
        guard let tab = activeTab else { return }
        tab.session.send(Data((command + "\n").utf8))
    }

    /// Adds an already-prepared session as a tab without starting it, for offline renders.
    func adopt(_ session: TerminalSession) {
        add(session)
    }

    private func add(_ session: TerminalSession) {
        let id = order.open()
        tabs.append(Tab(id: id, session: session))
        activeID = id
        session.flyout = flyout
        session.onClose = { [weak self] in self?.ended(id) }
        session.onFocusRequest = { [weak self] in self?.activate(id) }
        // No onActiveChange: the new tab's view takes the keyboard when it mounts (setViewRef).
        onTabsChange?(tabs.count)
    }

    /// A rail panel's click: that session takes the pane.
    func activate(_ id: Int) {
        guard activeID != id else { return }
        order.activate(id)
        guard order.active == id else { return }
        activeID = id
        if let tab = tabs.first(where: { $0.id == id }) { onActiveChange?(tab.session) }
    }

    /// A tab's Close: ends its shell. The exit path removes the tab.
    func close(_ id: Int) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        if tab.session.isRunning {
            tab.session.close()
        } else {
            ended(id)
        }
    }

    /// ⌘W: the active tab, not the whole pane.
    func closeActive() {
        guard let activeID else { return }
        close(activeID)
    }

    /// CLOSE in the frame: the pane goes away, not just its tabs.
    func closePane() {
        flyout?.close()
    }

    /// The pane is closing: end every shell and forget the tabs.
    func closeAll() {
        let sessions = tabs.map(\.session)
        tabs = []
        activeID = nil
        order = TerminalTabOrder()
        for session in sessions { session.close() }
        onTabsChange?(0)
    }

    /// ⌘1-9: the nth panel from the top.
    func select(numbered n: Int) {
        guard n >= 1 && n <= tabs.count else { return }
        activate(tabs[n - 1].id)
    }

    /// ⌘⇧[ / ⌘⇧]: wrap around the rail.
    func cycle(_ step: Int) {
        guard tabs.count > 1, let activeID,
              let index = tabs.firstIndex(where: { $0.id == activeID }) else { return }
        let next = (index + step + tabs.count) % tabs.count
        activate(tabs[next].id)
    }

    /// A shell ended (Close, ⌘W, exit, or shutdown): drop its tab and hand over to the neighbor.
    private func ended(_ id: Int) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        let wasActive = activeID == id
        tabs.removeAll { $0.id == id }
        order.close(id)
        activeID = order.active
        if order.isEmpty {
            onEmpty?()
        } else if wasActive, let tab = activeTab {
            onActiveChange?(tab.session)
        }
        onTabsChange?(tabs.count)
    }
}
