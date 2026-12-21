import AppKit
import SwiftUI

// What every grow-out panel shares (TASKS and COMMS): one borderless window from the column's right edge to
// the screen's edge that stays that size, the float-while-focused level rule (COMMS may also float without
// focus), and the open sequence (the connector bar first, then the panel growing from it) with its reverse.
// Only one flyout is out at a time. The panel setup (`makeFlyoutPanel`) and the level rule (`OverlayLevel`) are
// shared with the COMMS side panel.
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

/// The window every grow-out surface is drawn in: a transparent, borderless `FlyoutPanel` with no shadow, on the
/// desktop level until its owner's level rule says otherwise, on every Space, hosting `content` so the first click
/// lands. `onActiveChange` runs whenever Ready Room becomes or stops being the active app, so the owner can
/// re-check its level: macOS can refuse activation, and then a window must stay on the desktop rather than float
/// without the keyboard.
@MainActor
func makeFlyoutPanel<Content: View>(width: CGFloat, content: Content, delegate: NSWindowDelegate,
                                    onActiveChange: @escaping @MainActor () -> Void) -> FlyoutPanel {
    let panel = FlyoutPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 400),
                            styleMask: [.borderless], backing: .buffered, defer: true)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.level = OverlayLevel.desktop.windowLevel
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
    panel.delegate = delegate
    panel.contentView = FirstClickHostingView(rootView: content)
    for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { onActiveChange() }
        }
    }
    return panel
}

/// Holds a flyout's glass, behind it: never takes focus, so macOS draws its glass the same unfocused way as the
/// column's (see `GlassLayer`). Clicks pass through to whatever is below.
final class GlassUnderlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
func makeGlassUnderlay<Content: View>(content: Content) -> GlassUnderlayPanel {
    let panel = GlassUnderlayPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.level = OverlayLevel.desktop.windowLevel
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
    panel.contentView = NSHostingView(rootView: content)
    return panel
}

extension OverlayLevel {
    var windowLevel: NSWindow.Level {
        switch self {
        case .desktop: return desktopOverlayLevel
        case .floating: return .floating
        }
    }

    init(_ level: NSWindow.Level) { self = level == .floating ? .floating : .desktop }
}

@MainActor
final class FlyoutWindow: NSObject, NSWindowDelegate {
    /// Gap between the column and a flyout's panel, bridged by the connector bar (unscaled points).
    static let connector = LCARSSpec.bridgeGap
    /// Height of the connector bar (unscaled points).
    static let barHeight = LCARSSpec.bridgeHeight
    static let barDuration = 0.12
    static let growDuration = 0.3
    static let shrinkDuration = 0.22

    /// The flyout that's out now; opening another closes it.
    private static weak var current: FlyoutWindow?

    /// Made once `self` exists, as the panel's delegate: set at the end of `init`, never nil after.
    private(set) var panel: FlyoutPanel!
    /// The flyout's glass, drawn in a window behind `panel` that never takes focus.
    private let underlay: GlassUnderlayPanel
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
    /// Ordinary flyouts replace the current one. Stacked panes (Slack under the TUI) opt out, so opening
    /// one neither closes the other nor becomes the pane later exclusive flyouts displace.
    var exclusive = true
    /// Float over other apps even without the keyboard (COMMS during a turn, which never takes focus).
    var floatsUnfocused = false {
        didSet { if floatsUnfocused != oldValue { updateLevel() } }
    }
    /// An open/save dialog presented by this pane holds its focus: it keeps floating without the keyboard.
    var presentingModal = false {
        didSet { if presentingModal != oldValue { updateLevel() } }
    }
    /// Whether Ready Room is active and the flyout holds focus (including while presenting a modal panel).
    var isFocused: Bool { state.focused }
    /// Focus gained or lost (`isFocused` changed): the owner re-checks its side panels.
    var onFocusChange: ((Bool) -> Void)?
    var onResignKey: (() -> Void)?
    var onBecomeKey: (() -> Void)?

    /// `glass` is the same view tree as `content`, drawn as `GlassLayer.underlay`.
    init<Content: View, Glass: View>(state: FlyoutAnimating, content: Content, glass: Glass) {
        self.state = state
        underlay = makeGlassUnderlay(content: glass)
        super.init()
        // Float only while Ready Room is really the active app and the flyout has focus.
        panel = makeFlyoutPanel(width: 400, content: content, delegate: self) { [weak self] in self?.updateLevel() }
    }

    // MARK: Opening and closing

    /// Shows the window and plays the bar, then the grow; `grown` runs once the panel is out (at once if it
    /// already was). With `focus`, the flyout takes the keyboard.
    func open(focus: Bool, grown: (() -> Void)? = nil) {
        if FlyoutSlot.displacesCurrent(exclusive: exclusive) {
            if let other = Self.current, other !== self { other.onDisplaced?() }
            Self.current = self
        }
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
        showUnderlay()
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
                self.panel.removeChildWindow(self.underlay)
                self.underlay.orderOut(nil)
                self.panel.orderOut(nil)
                self.updateLevel()
                closed?()
            }
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.shrinkDuration, execute: work)
    }

    func takeFocus() {
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Sizes the window from `columnMaxX` to the right edge of the screen's usable area, top to bottom, and
    /// returns that frame. Panels are placed inside it; the window itself never animates.
    @discardableResult
    func cover(from columnMaxX: CGFloat, on screen: NSScreen) -> CGRect {
        let vis = screen.visibleFrame
        let win = CGRect(x: columnMaxX, y: vis.minY, width: max(0, vis.maxX - columnMaxX), height: vis.height)
        panel.setFrame(win, display: true)
        underlay.setFrame(win, display: true)
        return win
    }

    /// Sizes the window from the screen's left edge to the COMMS panel's left edge, top to bottom.
    /// `bottom` includes a bottom-aligned pane's margin below the visible frame (Slack's bottom bar).
    @discardableResult
    func coverLeft(of commsPanel: CGRect, on screen: NSScreen, bottom: CGFloat? = nil) -> CGRect {
        let win = TerminalGeometry.coverLeftFrame(commsPanel: commsPanel, visible: screen.visibleFrame, bottom: bottom)
        panel.setFrame(win, display: true)
        underlay.setFrame(win, display: true)
        return win
    }

    // MARK: Float while focused

    func windowDidBecomeKey(_ notification: Notification) {
        updateLevel()
        onBecomeKey?()
    }

    func windowDidResignKey(_ notification: Notification) {
        updateLevel()
        onResignKey?()
    }

    /// In front while it has the keyboard, or while its owner asks to float without it; otherwise back onto
    /// the desktop, still open, until clicked again. It holds its level while it shrinks away, and orders front
    /// when it starts floating while open (`OverlayLevel.decide`).
    private func updateLevel() {
        let focused = OverlayLevel.isFocused(appActive: NSApp.isActive, isKeyWindow: panel.isKeyWindow,
                                             presentingModal: presentingModal)
        let wasFocused = state.focused
        state.focused = focused
        if focused != wasFocused { onFocusChange?(focused) }
        let next = OverlayLevel.decide(focused: focused, floats: floatsUnfocused, shown: isOpen, visible: panel.isVisible,
                                       current: OverlayLevel(panel.level))
        if panel.level != next.level.windowLevel { panel.level = next.level.windowLevel }
        if next.raise { panel.orderFrontRegardless() }
        if panel.isVisible { showUnderlay() }
    }

    /// Keeps the glass window on the flyout's level, directly behind it; as a child window it then moves with it.
    private func showUnderlay() {
        underlay.level = panel.level
        if underlay.parent == nil { panel.addChildWindow(underlay, ordered: .below) }
        underlay.order(.below, relativeTo: panel.windowNumber)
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
    /// The arm reaches back to the left (a panel right of its column) unless this is false.
    var armOnLeft = true
    /// The arm's length, when it isn't the panel's own left edge.
    var armLength: CGFloat? = nil

    func body(content: Content) -> some View {
        let open = phase == .open
        let barH = FlyoutWindow.barHeight * scale
        let m = Reveal.margin * scale
        let arm = armLength ?? rect.minX
        let width: CGFloat
        let x: CGFloat
        if open {
            width = arm + rect.width + m
            x = armOnLeft ? -arm : -m
        } else if phase == .closed {
            width = 0
            x = armOnLeft ? -arm : rect.width
        } else {
            width = arm
            x = armOnLeft ? -arm : rect.width
        }
        return content
            .mask(alignment: .topLeading) {
                Rectangle()
                    .frame(width: width, height: open ? rect.height + 2 * m : barH + 2 * m)
                    .offset(x: x, y: open ? -m : anchorY - barH / 2 - m - rect.minY)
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
