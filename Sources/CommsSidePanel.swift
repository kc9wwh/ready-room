import AppKit
import SwiftUI

// COMMS's dedicated right-side panel: one transparent borderless window at the screen's right edge, hosting
// whatever content it's given. The sections inside clip in and out with masks driven by `state.revealed`; the
// window frame never animates. It's separate from FlyoutWindow and never joins `FlyoutWindow.current`, but shares
// its panel setup (`makeFlyoutPanel`) and level rule (`OverlayLevel`). It never takes the keyboard when it shows,
// so its owner sets `floatsUnfocused` to float it over the app in front (`CommsSidePanelFloat` says when).
// See .claude/skills/lcars-overlay-windows/SKILL.md.

/// What the panel's SwiftUI content reads: whether the sections are revealed, whether it has the keyboard, scale.
@MainActor
final class CommsSidePanelState: ObservableObject {
    /// Drives every section's reveal mask.
    @Published var revealed = false
    /// Drives two-phase pop-out grow animation (bar out, then panel expand) for the debrief display.
    @Published var phase: FlyoutPhase = .closed
    @Published var focused = false
    @Published var scale: CGFloat = 1
    /// The window is ordered in, its close included. Off, VOICE stops observing the visualizer driver.
    @Published var onScreen = false
    /// Unscaled vertical midpoints of mission cards inside the side panel, keyed by mission id.
    @Published var missionCardCenters: [String: CGFloat] = [:]
    /// Vertical midpoint of the TUI button in the side panel's top-down coordinate space.
    @Published var tuiAnchorY: CGFloat? = nil
    /// Vertical midpoint of the MISSION LOGS button, for its pop-out.
    @Published var missionLogsAnchorY: CGFloat? = nil
    /// Vertical midpoint of the VOICE section, where the Dax ops sub-panel's connector meets the side panel.
    @Published var opsAnchorY: CGFloat? = nil
    /// Where the TUI pane stands, for its QUICK pill.
    @Published var quickTerminal: QuickTerminalStatus = .idle
    /// How many shell tabs the TUI holds. Not drawn on the pill for now — the one-row QUICK section
    /// holds no room for it beside six pills — but kept in step so the pill can show it again.
    @Published var quickTerminalTabs = 0
    /// Where the Slack pane stands, for its QUICK pill: open, loaded minimized, or never opened.
    @Published var quickSlack: QuickTerminalStatus = .idle
    /// Whether Slack has unreads or mentions, so its QUICK pill blinks while the pane is not open.
    @Published var quickSlackUnread = false
    /// Where the Messages (TXT) pane stands, for its QUICK pill, on the same terms as Slack's.
    @Published var quickTxt: QuickTerminalStatus = .idle
    /// Whether Messages has unread conversations, so its QUICK pill blinks while the pane is not open.
    @Published var quickTxtUnread = false
    /// Whether the default browser is running, for the WEB pill (BrowserStatusMonitor).
    @Published var quickWebRunning = false
    /// T3 Code's running/attention state, for its QUICK pill.
    @Published var quickT3Code: T3CodeQuickState = .notRunning
    /// Configured apps' running states, keyed by bundle ID (QuickAppStatusMonitor).
    @Published var quickAppRunning: [String: Bool] = [:]
}

@MainActor
final class CommsSidePanelWindow: NSObject, NSWindowDelegate {
    /// Made once `self` exists, as the panel's delegate: set at the end of `init`, never nil after.
    private(set) var panel: FlyoutPanel!
    private let underlay: GlassUnderlayPanel?
    private let state: CommsSidePanelState
    private let frameBuilder: (CGRect, CGRect, CGFloat) -> CGRect
    private var opening: DispatchWorkItem?
    private var ordering: DispatchWorkItem?
    /// Where the window was last framed.
    private var placed: CommsSidePanelPlacement?

    /// Esc while the panel has the keyboard.
    var onCancel: (() -> Void)? {
        get { panel.onCancel }
        set { panel.onCancel = newValue }
    }
    /// Two-phase bar-then-panel grow animation (used by the debrief pop-out).
    var growPhases = false
    /// Called after the close animation finishes and the window is ordered out.
    var onHidden: (() -> Void)?
    /// Float over other apps even without the keyboard (it never takes focus when it shows).
    var floatsUnfocused = false {
        didSet { if floatsUnfocused != oldValue { updateLevel() } }
    }

    convenience init<Content: View>(state: CommsSidePanelState, content: Content,
                                    width: CGFloat = CommsSidePanelMetrics.width,
                                    frame: @escaping (CGRect, CGFloat) -> CGRect = CommsSidePanelMetrics.frame) {
        self.init(state: state, content: content, glass: Optional<EmptyView>.none, width: width,
                  frame: { _, visible, scale in frame(visible, scale) })
    }

    init<Content: View, Glass: View>(state: CommsSidePanelState, content: Content, glass: Glass?,
                                     width: CGFloat = CommsSidePanelMetrics.width,
                                     frame: @escaping (CGRect, CGRect, CGFloat) -> CGRect) {
        self.state = state
        self.frameBuilder = frame
        self.underlay = glass.map { makeGlassUnderlay(content: $0) }
        super.init()
        // Float while Ready Room is really the active app and the panel has focus (or while its owner asks).
        panel = makeFlyoutPanel(width: width, content: content, delegate: self) { [weak self] in
            self?.updateLevel()
        }
    }

    /// Places the panel on `screen` and reveals it. Never takes the keyboard: only a click does. Safe to call again
    /// and again: only a first show orders it front, a new screen or scale re-frames it in place, and the same
    /// place does nothing, so a repeat never lifts it over a window clicked since.
    func show(on screen: NSScreen, scale: CGFloat) {
        // Shown again during the close delay: keep the window, and the masks reverse from where they are.
        ordering?.cancel()
        ordering = nil
        let wasRevealed = state.revealed
        if CommsSidePanelOpening.shouldCancel(wasRevealed: wasRevealed) {
            opening?.cancel()
            opening = nil
        }
        let next = CommsSidePanelPlacement(frame: frameBuilder(screen.frame, screen.visibleFrame, scale), scale: scale)
        if growPhases, !panel.isVisible {
            state.phase = .closed
        }
        if !state.revealed {
            state.revealed = true
        }
        switch CommsSidePanelPlacement.step(visible: panel.isVisible, last: placed, next: next) {
        case .orderIn:
            place(next)
            state.onScreen = true
            let focused = NSApp.isActive && panel.isKeyWindow
            let decision = OverlayLevel.decide(focused: focused, floats: floatsUnfocused, shown: true,
                                               visible: true, current: OverlayLevel(panel.level))
            if panel.level != decision.level.windowLevel { panel.level = decision.level.windowLevel }
            panel.orderFrontRegardless()
            showUnderlay()
            updateLevel()
        case .reframe:
            place(next)
            updateLevel()
        case .keep:
            updateLevel()
        }
        if growPhases, !wasRevealed {
            if state.phase == .closed {
                withAnimation(.easeOut(duration: FlyoutWindow.barDuration)) { state.phase = .bar }
                let work = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.state.revealed else { return }
                        self.opening = nil
                        withAnimation(.easeOut(duration: FlyoutWindow.growDuration)) { self.state.phase = .open }
                    }
                }
                opening = work
                DispatchQueue.main.asyncAfter(deadline: .now() + FlyoutWindow.barDuration, execute: work)
            } else if state.phase != .open {
                withAnimation(.easeOut(duration: FlyoutWindow.growDuration)) { state.phase = .open }
            }
        }
    }

    private func place(_ placement: CommsSidePanelPlacement) {
        placed = placement
        state.scale = placement.scale
        panel.setFrame(placement.frame, display: true)
        underlay?.setFrame(placement.frame, display: true)
    }

    /// Clips the sections out, then orders the window out once the last one is gone (unless shown again).
    func hide() {
        guard panel.isVisible || state.revealed || (growPhases && state.phase != .closed) else { return }
        state.revealed = false
        opening?.cancel()
        opening = nil
        ordering?.cancel()
        if growPhases {
            withAnimation(.easeIn(duration: FlyoutWindow.shrinkDuration)) { state.phase = .bar }
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.state.revealed else { return }
                    withAnimation(.easeIn(duration: FlyoutWindow.barDuration)) { self.state.phase = .closed }
                    let finish = DispatchWorkItem { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, !self.state.revealed else { return }
                            self.orderOutNow()
                        }
                    }
                    self.ordering = finish
                    DispatchQueue.main.asyncAfter(deadline: .now() + FlyoutWindow.barDuration, execute: finish)
                }
            }
            ordering = work
            DispatchQueue.main.asyncAfter(deadline: .now() + FlyoutWindow.shrinkDuration, execute: work)
        } else {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.state.revealed else { return }
                    self.orderOutNow()
                }
            }
            ordering = work
            DispatchQueue.main.asyncAfter(deadline: .now() + CommsSidePanelMetrics.closeTotal, execute: work)
        }
    }

    private func orderOutNow() {
        if let underlay {
            panel.removeChildWindow(underlay)
            underlay.orderOut(nil)
        }
        panel.orderOut(nil)
        state.onScreen = false
        ordering = nil
        updateLevel()
        onHidden?()
    }

    // MARK: Float while focused

    func windowDidBecomeKey(_ notification: Notification) { updateLevel() }
    func windowDidResignKey(_ notification: Notification) { updateLevel() }

    /// In front while it has the keyboard, or while its owner asks to float without it; otherwise on the desktop.
    /// It holds its level while it clips away. Starting to float while it's out lifts it over the app in front
    /// once; a repeat `show` never does (`OverlayLevel.decide`).
    private func updateLevel() {
        let focused = NSApp.isActive && panel.isKeyWindow
        state.focused = focused
        let next = OverlayLevel.decide(focused: focused, floats: floatsUnfocused, shown: state.revealed && panel.isVisible,
                                       visible: panel.isVisible, current: OverlayLevel(panel.level))
        if panel.level != next.level.windowLevel { panel.level = next.level.windowLevel }
        if next.raise { panel.orderFrontRegardless() }
        if panel.isVisible { showUnderlay() }
    }

    private func showUnderlay() {
        guard let underlay else { return }
        underlay.level = panel.level
        if underlay.parent == nil { panel.addChildWindow(underlay, ordered: .below) }
        underlay.order(.below, relativeTo: panel.windowNumber)
    }
}
