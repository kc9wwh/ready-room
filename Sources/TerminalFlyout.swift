import AppKit
import Combine
import SwiftUI

@MainActor
final class TerminalFlyoutState: ObservableObject, FlyoutAnimating {
    @Published var phase = FlyoutPhase.closed
    @Published var focused = false
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1
    /// Where the QUICK pill's midpoint sits in this window when displaced above a dock pane.
    @Published var targetY: CGFloat? = nil
    /// Whether a dock pane (Slack or Messages) is open below the TUI (flattens the curved connector's
    /// bottom into the pane's line).
    @Published var stackedWithDock = false
    /// Keeps the TUI above other apps when it loses focus, until it's unpinned.
    @Published var pinned = false
}

/// The one TUI pane: a single flyout hosting every shell tab. Tabs are live PTYs of their own, so
/// shrinking the pane or switching tabs never ends one.
@MainActor
final class TerminalFlyoutWindow {
    private let model: Model
    private let state: TerminalFlyoutState
    private let window: FlyoutWindow
    let tabs: TerminalTabsModel
    private var shown = false
    private var viewRef: TerminalKeyView?
    private var retainedUntilClosed: TerminalFlyoutWindow?
    private var pinWatch: AnyCancellable?
    var onFocusChange: ((Bool) -> Void)?
    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
    var onPinChange: ((Bool) -> Void)?
    /// The tab count changed, for the QUICK pill.
    var onTabsChange: ((Int) -> Void)?

    var isOpen: Bool { window.isOpen }
    var isFocused: Bool { window.panel?.isKeyWindow == true }
    var isPinned: Bool { state.pinned }

    init(model: Model) {
        self.model = model
        self.state = TerminalFlyoutState()
        let tabs = TerminalTabsModel()
        self.tabs = tabs
        self.window = FlyoutWindow(state: state,
                                   content: TerminalFlyoutRoot(model: model, state: state, tabs: tabs),
                                   glass: TerminalFlyoutRoot(model: model, state: state, tabs: tabs,
                                                             layer: .underlay))
        tabs.flyout = self
        tabs.onEmpty = { [weak self] in self?.paneEmptied() }
        tabs.onActiveChange = { [weak self] _ in self?.focus() }
        tabs.onTabsChange = { [weak self] count in self?.onTabsChange?(count) }
        window.floatsUnfocused = state.pinned
        // @Published fires before the value is stored: use the value handed over.
        pinWatch = state.$pinned.removeDuplicates().sink { [weak self] pinned in
            guard let self else { return }
            self.window.floatsUnfocused = pinned
            self.onPinChange?(pinned)
        }
        window.onCancel = { }
        // Another flyout took the slot: shrink, never end the tabs. CLOSE, the last ⌘W, exit or shutdown end them.
        window.onDisplaced = { [weak self] in self?.minimize() }
        window.onBecomeKey = { [weak self] in
            self?.onFocusChange?(true)
            self?.focusTerminalView()
        }
        window.onResignKey = { [weak self] in self?.onFocusChange?(false) }
    }

    func open(commsPanel: CGRect, tuiAnchorY: CGFloat, on screen: NSScreen,
              bottomLimit: CGFloat = 0, stackedWithDock: Bool = false) {
        relayout(commsPanel: commsPanel, tuiAnchorY: tuiAnchorY, on: screen,
                 bottomLimit: bottomLimit, stackedWithDock: stackedWithDock)
        if shown {
            focus()
            return
        }
        shown = true
        retainedUntilClosed = nil
        if tabs.isEmpty { tabs.openTab() }
        // A shell that failed to start closed the pane again: keep the window away so the next click retries.
        guard shown else { return }
        window.open(focus: true) { [weak self] in
            self?.onFocusChange?(true)
            self?.focus()
        }
        // Take key-window and first-responder focus immediately after the sidebar click completes.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.shown else { return }
            self.focus()
        }
    }

    func focus() {
        window.takeFocus()
        if isFocused { onFocusChange?(true) }
        focusTerminalView()
    }

    /// Pins the TUI above other apps, or lets it drop back to the desktop when unpinned and unfocused.
    func togglePin() { state.pinned.toggle() }

    private func focusTerminalView() {
        guard let panel = window.panel, let view = resolvedTerminalView(in: panel) else { return }
        panel.initialFirstResponder = view
        if panel.firstResponder !== view {
            panel.makeFirstResponder(view)
        }
        view.setNeedsDisplay(view.bounds)
    }

    private func resolvedTerminalView(in panel: NSWindow) -> TerminalKeyView? {
        if let view = viewRef, view.window === panel { return view }
        guard let root = panel.contentView, let found = firstTerminalView(in: root) else { return nil }
        viewRef = found
        return found
    }

    private func firstTerminalView(in view: NSView) -> TerminalKeyView? {
        if let terminal = view as? TerminalKeyView { return terminal }
        for sub in view.subviews {
            if let found = firstTerminalView(in: sub) { return found }
        }
        return nil
    }

    /// Shrinks the panel back into the sidebar without ending any tab: every shell keeps running,
    /// so the next TUI tap continues where it was.
    func minimize() {
        guard shown, window.isOpen else { return }
        shown = false
        retainedUntilClosed = self
        window.close { [weak self] in self?.retainedUntilClosed = nil }
        onMinimize?()
    }

    /// CLOSE: ends every tab and puts the pane away.
    func close() {
        guard shown || window.isOpen else {
            // The last shell exited while the panel was minimized; the owner must still learn,
            // so the next tap starts a fresh pane.
            onClose?()
            return
        }
        guard shown else { return }
        shown = false
        tabs.closeAll()
        if window.isOpen {
            retainedUntilClosed = self
            window.close { [weak self] in self?.retainedUntilClosed = nil }
        }
        onClose?()
    }

    /// The last tab ended on its own: the pane has nothing left to show.
    private func paneEmptied() {
        if shown {
            shown = false
            retainedUntilClosed = self
            window.close { [weak self] in self?.retainedUntilClosed = nil }
        }
        onClose?()
    }

    /// Ends the tabs wherever the panel is. Only closing or shutdown does this.
    func terminate() {
        if shown {
            close()
        } else {
            tabs.closeAll()
        }
    }

    func relayout(commsPanel: CGRect, tuiAnchorY: CGFloat, on screen: NSScreen,
                  bottomLimit: CGFloat = 0, stackedWithDock: Bool = false) {
        let s = CGFloat(model.cfg.scale)
        let win = window.coverLeft(of: commsPanel, on: screen, bottom: commsPanel.minY)
        let columnMaxX = screen.frame.minX + CGFloat(model.cfg.left) + CGFloat(model.cfg.width) * s
        let inset = PanelBackdrop.inset(model.cfg)
        let panel = TerminalGeometry.terminalPanel(commsPanel: commsPanel, visible: screen.visibleFrame, scale: s,
                                                   anchorY: tuiAnchorY, columnMaxX: columnMaxX, inset: inset,
                                                   bottomLimit: bottomLimit)
        let placement = TerminalGeometry.connectorPlacement(panelScreenRect: panel, windowFrame: win,
                                                            anchorY: tuiAnchorY, scale: s, inset: inset)
        state.scale = s
        state.anchorY = placement.barY
        state.targetY = placement.targetY
        state.stackedWithDock = stackedWithDock
        state.panelRect = placement.panel
        let viewport = TerminalGeometry.viewportRect(in: state.panelRect, rail: TerminalRailLayout.rail,
                                                     inset: inset, scale: s)
        tabs.setViewport(size: viewport.size, screenScale: screen.backingScaleFactor)
        // Every tab gets the new grid, not just the visible one: a hidden TUI reflows while it waits.
        for tab in tabs.tabs {
            tab.session.resize(viewportSize: viewport.size, screenScale: screen.backingScaleFactor)
        }
    }

    func setViewRef(_ view: TerminalKeyView?) {
        viewRef = view
        if view != nil && shown {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.shown else { return }
                self.focus()
            }
        }
    }
}
