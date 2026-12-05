import AppKit
import SwiftUI

// COMMS's dedicated right-side panel: one transparent borderless window at the screen's right edge, hosting
// whatever content it's given. The sections inside clip in and out with masks driven by `state.revealed`; the
// window frame never animates. It's separate from FlyoutWindow and never joins `FlyoutWindow.current`.
// See .claude/skills/lcars-overlay-windows/SKILL.md.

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

    /// Esc while the panel has the keyboard.
    var onCancel: (() -> Void)? {
        get { panel.onCancel }
        set { panel.onCancel = newValue }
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
        // Float only while Ready Room is really the active app and the panel has focus.
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateLevel() }
            }
        }
    }

    /// Places the panel on `screen` and reveals it. Never takes the keyboard: only a click does.
    func show(on screen: NSScreen, scale: CGFloat) {
        ordering?.cancel()
        ordering = nil
        state.scale = scale
        panel.setFrame(CommsSidePanelMetrics.frame(in: screen.visibleFrame, scale: scale), display: true)
        panel.orderFrontRegardless()
        state.revealed = true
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
            }
        }
        ordering = work
        DispatchQueue.main.asyncAfter(deadline: .now() + CommsSidePanelMetrics.closeTotal, execute: work)
    }

    // MARK: Float while focused

    func windowDidBecomeKey(_ notification: Notification) { updateLevel() }
    func windowDidResignKey(_ notification: Notification) { updateLevel() }

    private func updateLevel() {
        let focused = NSApp.isActive && panel.isKeyWindow
        panel.level = FlyoutWindow.overlayLevel(focused: focused)
        state.focused = focused
    }
}
