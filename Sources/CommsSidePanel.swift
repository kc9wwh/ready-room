import AppKit
import SwiftUI

// COMMS's dedicated right-side panel: one transparent borderless window at the screen's right edge, hosting
// whatever content it's given. The sections inside clip in and out with masks driven by `state.revealed`; the
// window frame never animates. It's separate from FlyoutWindow and never joins `FlyoutWindow.current`. It never
// takes the keyboard when it shows, so it floats over the app in front while she's live (`floatsUnfocused`) and
// sits on the desktop when idle. See .claude/skills/lcars-overlay-windows/SKILL.md.

/// What the panel's SwiftUI content reads: whether the sections are revealed, whether it has the keyboard, scale.
@MainActor
final class CommsSidePanelState: ObservableObject {
    /// Drives every section's reveal mask.
    @Published var revealed = false
    @Published var focused = false
    @Published var scale: CGFloat = 1
}

@MainActor
final class CommsSidePanelWindow: NSObject, NSWindowDelegate {
    let panel: FlyoutPanel
    private let state: CommsSidePanelState
    private var ordering: DispatchWorkItem?
    /// Where the window was last framed.
    private var placed: CommsSidePanelPlacement?

    /// Esc while the panel has the keyboard.
    var onCancel: (() -> Void)? {
        get { panel.onCancel }
        set { panel.onCancel = newValue }
    }
    /// Float over other apps even without the keyboard (while she's live; it never takes focus when it shows).
    var floatsUnfocused = false {
        didSet { if floatsUnfocused != oldValue { updateLevel() } }
    }

    init<Content: View>(state: CommsSidePanelState, content: Content) {
        self.state = state
        panel = FlyoutPanel(contentRect: NSRect(x: 0, y: 0, width: CommsSidePanelMetrics.width, height: 400),
                            styleMask: [.borderless], backing: .buffered, defer: true)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = desktopOverlayLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.delegate = self
        panel.contentView = FirstClickHostingView(rootView: content)
        // Float while Ready Room is really the active app and the panel has focus (or while she's live).
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateLevel() }
            }
        }
    }

    /// Places the panel on `screen` and reveals it. Never takes the keyboard: only a click does. Safe to call again
    /// and again: only a first show orders it front, a new screen or scale re-frames it in place, and the same
    /// place does nothing, so a repeat never lifts it over a window clicked since.
    func show(on screen: NSScreen, scale: CGFloat) {
        // Shown again during the close delay: keep the window, and the masks reverse from where they are.
        ordering?.cancel()
        ordering = nil
        let next = CommsSidePanelPlacement(frame: CommsSidePanelMetrics.frame(in: screen.visibleFrame, scale: scale), scale: scale)
        switch CommsSidePanelPlacement.step(visible: panel.isVisible, last: placed, next: next) {
        case .orderIn:
            place(next)
            panel.orderFrontRegardless()
        case .reframe:
            place(next)
        case .keep:
            break
        }
        if !state.revealed {
            state.revealed = true
            // Shown again mid-close: the level held for the close goes back to what the rule says (never a raise).
            updateLevel()
        }
    }

    private func place(_ placement: CommsSidePanelPlacement) {
        placed = placement
        state.scale = placement.scale
        panel.setFrame(placement.frame, display: true)
    }

    /// Clips the sections out, then orders the window out once the last one is gone (unless shown again).
    func hide() {
        guard panel.isVisible || state.revealed else { return }
        state.revealed = false
        ordering?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.panel.orderOut(nil)
                self.ordering = nil
                self.updateLevel()
            }
        }
        ordering = work
        DispatchQueue.main.asyncAfter(deadline: .now() + CommsSidePanelMetrics.closeTotal, execute: work)
    }

    // MARK: Float while focused

    func windowDidBecomeKey(_ notification: Notification) { updateLevel() }
    func windowDidResignKey(_ notification: Notification) { updateLevel() }

    /// In front while it has the keyboard, or while its owner asks to float without it; otherwise on the desktop.
    /// Starting to float while it's out lifts it over the app in front once; a repeat `show` never does.
    private func updateLevel() {
        let focused = NSApp.isActive && panel.isKeyWindow
        state.focused = focused
        let level = FlyoutWindow.overlayLevel(focused: focused || floatsUnfocused)
        // While it clips away it stays where it is, so the close isn't hidden behind other windows.
        if !state.revealed && panel.isVisible && level != .floating { return }
        if panel.level != level {
            panel.level = level
            if state.revealed && panel.isVisible && level == .floating { panel.orderFrontRegardless() }
        }
    }
}
