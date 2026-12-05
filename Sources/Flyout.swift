import AppKit
import SwiftUI

// What every grow-out panel shares (TASKS and COMMS): one borderless window from the column's right edge to
// the screen's edge that stays that size, the float-while-focused level rule (COMMS may also float without
// focus), and the open sequence (the connector bar first, then the panel growing from it) with its reverse.
// Only one flyout is out at a time.
// See .claude/skills/lcars-overlay-windows/SKILL.md.

/// How far the open/close animation has got: the connector bar extends first, then the panel grows.
enum FlyoutPhase: Int { case closed, bar, open }

/// The state a flyout's SwiftUI content reads to animate, and to know whether it has the keyboard.
@MainActor protocol FlyoutAnimating: AnyObject {
    var phase: FlyoutPhase { get set }
    var focused: Bool { get set }
}

/// A borderless panel that can take keyboard focus and closes on Esc.
final class FlyoutPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

@MainActor
final class FlyoutWindow: NSObject, NSWindowDelegate {
    /// Gap between the column and a flyout's panel, bridged by the connector bar (unscaled points).
    static let connector: CGFloat = 26
    /// Height of the connector bar (unscaled points).
    static let barHeight: CGFloat = 14
    static let barDuration = 0.12
    static let growDuration = 0.3
    static let shrinkDuration = 0.22

    /// The flyout that's out now; opening another closes it.
    private static weak var current: FlyoutWindow?

    let panel: FlyoutPanel
    private let state: FlyoutAnimating
    private(set) var isOpen = false
    private var closing: DispatchWorkItem?

    /// Esc while the flyout has the keyboard.
    var onCancel: (() -> Void)? {
        get { panel.onCancel }
        set { panel.onCancel = newValue }
    }
    /// Another flyout opened: the owner should close (or hide) its own.
    var onDisplaced: (() -> Void)?
    /// Float over other apps even without the keyboard (COMMS during a turn, which never takes focus).
    var floatsUnfocused = false {
        didSet { if floatsUnfocused != oldValue { updateLevel() } }
    }
    var onResignKey: (() -> Void)?

    init<Content: View>(state: FlyoutAnimating, content: Content) {
        self.state = state
        panel = FlyoutPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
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
        // Float only while Ready Room is really the active app and the flyout has focus. macOS can refuse
        // activation, and then the flyout must stay on the desktop rather than float without the keyboard.
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateLevel() }
            }
        }
    }

    // MARK: Opening and closing

    /// Shows the window and plays the bar, then the grow; `grown` runs once the panel is out (at once if it
    /// already was). With `focus`, the flyout takes the keyboard.
    func open(focus: Bool, grown: (() -> Void)? = nil) {
        if let other = Self.current, other !== self { other.onDisplaced?() }
        Self.current = self
        closing?.cancel()
        closing = nil
        if isOpen {
            if focus && !panel.isKeyWindow { takeFocus() }
            grown?()
            return
        }
        isOpen = true
        state.phase = .closed
        panel.orderFrontRegardless()
        if focus { takeFocus() }
        withAnimation(.easeOut(duration: Self.barDuration)) { state.phase = .bar }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.barDuration) { [weak self] in
            guard let self, self.isOpen else { return }
            withAnimation(.easeOut(duration: Self.growDuration)) { self.state.phase = .open }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.growDuration) { [weak self] in
                if self?.isOpen == true { grown?() }
            }
        }
    }

    /// Shrinks the panel, retracts the bar, then takes the window away. `closed` runs after, unless the
    /// flyout opened again in the meantime.
    func close(closed: (() -> Void)? = nil) {
        guard isOpen else { return }
        isOpen = false
        if Self.current === self { Self.current = nil }
        withAnimation(.easeIn(duration: Self.shrinkDuration)) { state.phase = .bar }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            withAnimation(.easeIn(duration: Self.barDuration)) { self.state.phase = .closed }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.barDuration) { [weak self] in
                guard let self, !self.isOpen else { return }
                self.panel.orderOut(nil)
                self.updateLevel()
                closed?()
            }
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.shrinkDuration, execute: work)
    }

    func takeFocus() {
        NSApp.activate()
        panel.makeKey()
    }

    /// Sizes the window from `columnMaxX` to the right edge of the screen's usable area, top to bottom, and
    /// returns that frame. Panels are placed inside it; the window itself never animates.
    @discardableResult
    func cover(from columnMaxX: CGFloat, on screen: NSScreen) -> CGRect {
        let vis = screen.visibleFrame
        let win = CGRect(x: columnMaxX, y: vis.minY, width: max(0, vis.maxX - columnMaxX), height: vis.height)
        panel.setFrame(win, display: true)
        return win
    }

    // MARK: Float while focused

    func windowDidBecomeKey(_ notification: Notification) { updateLevel() }

    func windowDidResignKey(_ notification: Notification) {
        updateLevel()
        onResignKey?()
    }

    /// The level rule shared by every grow-out window: floating only while focused, else on the desktop.
    /// A window that may float without the keyboard passes `focused || floatsUnfocused`.
    static func overlayLevel(focused: Bool) -> NSWindow.Level {
        focused ? .floating : desktopOverlayLevel
    }

    /// In front while it has the keyboard, or while its owner asks to float without it; otherwise back onto
    /// the desktop, still open, until clicked again.
    private func updateLevel() {
        let focused = NSApp.isActive && panel.isKeyWindow
        state.focused = focused
        let level = Self.overlayLevel(focused: focused || floatsUnfocused)
        // While it shrinks away it stays where it is, so the animation isn't hidden behind other windows.
        if !isOpen && panel.isVisible && level != .floating { return }
        if panel.level != level {
            panel.level = level
            if isOpen && level == .floating { panel.orderFrontRegardless() }
        }
    }
}

/// Paints a flyout panel in with one mask: first the arm from the column (bar phase), then the panel, from
/// the bar's height to its own. The mask is a shadow's width larger all round, so the open panel's shadow is
/// never cut. Apply it to content laid out at the panel's size; it also moves the content to `rect`.
struct FlyoutGrow: ViewModifier {
    let phase: FlyoutPhase
    /// The panel, in the flyout window's coordinates (top-left origin), scaled.
    let rect: CGRect
    /// The middle of the connector bar, flyout window coordinates.
    let anchorY: CGFloat
    let scale: CGFloat

    func body(content: Content) -> some View {
        let open = phase == .open
        let barH = FlyoutWindow.barHeight * scale
        let m = Reveal.margin * scale
        let arm = rect.minX
        content
            .mask(alignment: .topLeading) {
                Rectangle()
                    .frame(width: phase == .closed ? 0 : (open ? arm + rect.width + m : arm),
                           height: open ? rect.height + 2 * m : barH + 2 * m)
                    .offset(x: -arm, y: open ? -m : anchorY - barH / 2 - m - rect.minY)
            }
            .offset(x: rect.minX, y: rect.minY)
    }
}

extension View {
    /// Lays scale-1 content out at a scaled panel size, then scales it to fit.
    func flyoutScaled(size: CGSize, scale s: CGFloat) -> some View {
        frame(width: size.width / s, height: size.height / s)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}
