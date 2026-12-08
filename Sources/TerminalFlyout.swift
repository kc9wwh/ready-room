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
    /// Keeps the TUI above other apps when it loses focus, until it's unpinned.
    @Published var pinned = false
}

@MainActor
final class TerminalFlyoutWindow {
    private let model: Model
    private let state: TerminalFlyoutState
    private let window: FlyoutWindow
    private let session: TerminalSession
    /// What this flyout runs: the plain shell, or one of the CLI quick launches.
    let kind: QuickTerminalKind
    private var shown = false
    private var viewRef: TerminalKeyView?
    private var retainedUntilClosed: TerminalFlyoutWindow?
    private var pinWatch: AnyCancellable?
    var onFocusChange: ((Bool) -> Void)?
    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
    var onPinChange: ((Bool) -> Void)?

    var isOpen: Bool { window.isOpen }
    var isFocused: Bool { window.panel?.isKeyWindow == true }
    var isPinned: Bool { state.pinned }

    init(model: Model, session: TerminalSession, kind: QuickTerminalKind = .tui) {
        self.model = model
        self.state = TerminalFlyoutState()
        self.session = session
        self.kind = kind
        self.window = FlyoutWindow(state: state,
                                   content: TerminalFlyoutRoot(model: model, state: state, session: session, kind: kind),
                                   glass: TerminalFlyoutRoot(model: model, state: state, session: session, kind: kind,
                                                             layer: .underlay))
        session.flyout = self
        window.floatsUnfocused = state.pinned
        // @Published fires before the value is stored: use the value handed over.
        pinWatch = state.$pinned.removeDuplicates().sink { [weak self] pinned in
            guard let self else { return }
            self.window.floatsUnfocused = pinned
            self.onPinChange?(pinned)
        }
        window.onCancel = { }
        // Another flyout took the slot: shrink, never end the PTY. CLOSE ✕, ⌘W, exit or shutdown end it.
        window.onDisplaced = { [weak self] in self?.minimize() }
        window.onBecomeKey = { [weak self] in
            self?.onFocusChange?(true)
            self?.focusTerminalView()
        }
        window.onResignKey = { [weak self] in self?.onFocusChange?(false) }
        session.onClose = { [weak self] in self?.close() }
        session.onFocusRequest = { [weak self] in self?.focus() }
    }

    func open(commsPanel: CGRect, tuiAnchorY: CGFloat, on screen: NSScreen) {
        relayout(commsPanel: commsPanel, tuiAnchorY: tuiAnchorY, on: screen)
        if shown {
            focus()
            return
        }
        shown = true
        retainedUntilClosed = nil
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        session.start(home: home, argv: kind.argv)
        guard shown else { return } // Startup failure closes the flyout so the next click retries.
        let viewport = TerminalGeometry.viewportRect(in: state.panelRect, rail: CGFloat(model.cfg.railWidth),
                                                     inset: PanelBackdrop.inset(model.cfg), scale: state.scale)
        session.resize(viewportSize: viewport.size, screenScale: screen.backingScaleFactor)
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

    /// Shrinks the panel back into the sidebar without ending the session: the shell keeps running,
    /// so the next TUI tap continues it.
    func minimize() {
        guard shown, window.isOpen else { return }
        shown = false
        retainedUntilClosed = self
        window.close { [weak self] in self?.retainedUntilClosed = nil }
        onMinimize?()
    }

    func close() {
        guard shown || window.isOpen else {
            // The shell exited while the panel was minimized; the owner must still learn,
            // so the next tap starts a fresh session instead of reopening a dead one.
            onClose?()
            return
        }
        guard shown else { return }
        shown = false
        session.close()
        if window.isOpen {
            retainedUntilClosed = self
            window.close { [weak self] in self?.retainedUntilClosed = nil }
        }
        onClose?()
    }

    /// Ends the session wherever the panel is, so another launcher can start clean in its place.
    func terminate() {
        if shown {
            close()
        } else {
            // Minimized: end the shell; its exit runs close(), which reports to the owner.
            session.close()
        }
    }

    func relayout(commsPanel: CGRect, tuiAnchorY: CGFloat, on screen: NSScreen) {
        let s = CGFloat(model.cfg.scale)
        let win = window.coverLeft(of: commsPanel, on: screen)
        let columnMaxX = screen.frame.minX + CGFloat(model.cfg.left) + CGFloat(model.cfg.width) * s
        let panel = TerminalGeometry.terminalPanel(commsPanel: commsPanel, visible: screen.visibleFrame, scale: s,
                                                   anchorY: tuiAnchorY, columnMaxX: columnMaxX)
        let inset = PanelBackdrop.inset(model.cfg)
        let placement = TerminalGeometry.connectorPlacement(panelScreenRect: panel, windowFrame: win,
                                                            anchorY: tuiAnchorY, scale: s, inset: inset)
        state.scale = s
        state.anchorY = placement.barY
        state.panelRect = placement.panel
        let viewport = TerminalGeometry.viewportRect(in: state.panelRect, rail: CGFloat(model.cfg.railWidth),
                                                     inset: PanelBackdrop.inset(model.cfg), scale: s)
        session.resize(viewportSize: viewport.size, screenScale: screen.backingScaleFactor)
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
