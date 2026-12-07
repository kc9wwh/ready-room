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
}

@MainActor
final class TerminalFlyoutWindow {
    private let model: Model
    private let state: TerminalFlyoutState
    private let window: FlyoutWindow
    private let session: TerminalSession
    private var shown = false
    private var viewRef: TerminalKeyView?
    private var retainedUntilClosed: TerminalFlyoutWindow?
    var onFocusChange: ((Bool) -> Void)?
    var onClose: (() -> Void)?

    var isOpen: Bool { window.isOpen }
    var isFocused: Bool { window.panel?.isKeyWindow == true }

    init(model: Model, session: TerminalSession) {
        self.model = model
        self.state = TerminalFlyoutState()
        self.session = session
        self.window = FlyoutWindow(state: state,
                                   content: TerminalFlyoutRoot(model: model, state: state, session: session),
                                   glass: TerminalFlyoutRoot(model: model, state: state, session: session, layer: .underlay))
        session.flyout = self
        window.floatsUnfocused = false
        window.onCancel = { }
        window.onDisplaced = { [weak self] in self?.close() }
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
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        session.start(home: home)
        guard shown else { return } // Startup failure closes the flyout so the next click retries.
        let viewport = TerminalGeometry.viewportRect(in: state.panelRect, rail: CGFloat(model.cfg.railWidth),
                                                     inset: PanelBackdrop.inset(model.cfg), scale: state.scale)
        session.resize(viewportSize: viewport.size, screenScale: screen.backingScaleFactor)
        window.open(focus: true) { [weak self] in
            self?.onFocusChange?(true)
            self?.focus()
        }
    }

    func focus() {
        guard let view = viewRef else { return }
        window.panel?.makeFirstResponder(view)
    }

    /// Shrinks the panel back into the sidebar without ending the session: the shell keeps running,
    /// so the next TUI tap continues it.
    func minimize() {
        guard shown, window.isOpen else { return }
        shown = false
        retainedUntilClosed = self
        window.close { [weak self] in self?.retainedUntilClosed = nil }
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
    }
}
