import AppKit
import Combine
import SwiftUI

/// Published state for the Mini-Elbow hover card window.
@MainActor
final class DaxPanelHoverState: ObservableObject {
    @Published var item: DaxHoverItem?
    @Published var cardSize: CGSize = .zero
    @Published var maxWidth: CGFloat = DaxHoverCardMetrics.maxWidth
    @Published var scale: CGFloat = 1
}

/// Drives the Mini-Elbow hover card: owns the pure state machine and timers, the floating child panel, and
/// AppKit hover tracking that works while another app has keyboard focus.
@MainActor
final class DaxPanelHoverController: NSObject {
    let state = DaxPanelHoverState()
    var canShow: (() -> Bool)?
    private let model: Model
    private var machine = DaxHoverStateMachine()
    private var showWork: DispatchWorkItem?
    private var hideWork: DispatchWorkItem?
    private var window: DaxHoverPanel?
    private weak var hostPanel: NSWindow?
    private var panelContent: CGRect = .zero
    private var scale: CGFloat = 1
    private var anchorRow: CGRect = .zero
    private var isShown = false
    private var eventMonitor: Any?
    private var scrollObserver: NSObjectProtocol?

    init(model: Model) {
        self.model = model
        super.init()
    }

    /// Attaches to the ops panel window and starts watching for dismissal events.
    func attach(to panel: NSWindow) {
        hostPanel = panel
        installMonitors()
    }

    func shutdown() {
        dismiss()
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
            self.scrollObserver = nil
        }
        if let window {
            window.parent?.removeChildWindow(window)
            window.orderOut(nil)
        }
        window = nil
    }

    /// The ops panel's OPS content column in screen coordinates (bottom-left origin), and the current scale.
    func updateLayout(panelContent: CGRect, scale: CGFloat) {
        self.panelContent = panelContent
        self.scale = scale
    }

    func pointerEntered(item: DaxHoverItem, rowFrame: CGRect?) {
        guard canShow?() ?? true else {
            dismiss()
            return
        }
        anchorRow = rowFrame ?? fallbackRowFrame()
        let transition = machine.enter(item)
        handle(transition, animatedHide: false)
    }

    func pointerExited(item: DaxHoverItem) {
        let transition = machine.exit(item)
        handle(transition, animatedHide: false)
    }

    func pointerLeftPanel() {
        dismiss()
    }

    /// Immediate dismissal for scroll, click, close, payload swap, panel move, or loss of floating level.
    func dismiss() {
        cancelTimers()
        _ = machine.dismiss()
        hideNow()
    }

    // MARK: State machine plumbing

    private func handle(_ transition: DaxHoverTransition, animatedHide: Bool) {
        switch transition.action {
        case .scheduleShow(let delay):
            cancelTimers()
            if case .showing(let item) = transition.phase {
                let work = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { self?.showTimerFired(for: item) }
                }
                showWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
        case .scheduleHide(let delay):
            cancelTimers()
            if case .hiding(let item) = transition.phase {
                let work = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { self?.hideTimerFired(for: item) }
                }
                hideWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
        case .cancelTimers:
            cancelTimers()
        case .none:
            break
        }

        switch transition.phase {
        case .visible(let item):
            present(item)
        case .hidden:
            if animatedHide {
                hideAnimated()
            } else {
                hideNow()
            }
        case .showing, .hiding:
            break
        }
    }

    private func showTimerFired(for item: DaxHoverItem) {
        showWork = nil
        handle(machine.showTimerFired(for: item), animatedHide: false)
    }

    private func hideTimerFired(for item: DaxHoverItem) {
        hideWork = nil
        handle(machine.hideTimerFired(for: item), animatedHide: true)
    }

    private func cancelTimers() {
        showWork?.cancel()
        showWork = nil
        hideWork?.cancel()
        hideWork = nil
    }

    private func installMonitors() {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.scrollWheel, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.dismiss() }
            return event
        }
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSScrollView.willStartLiveScrollNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
    }

    // MARK: Geometry and presentation

    private func contentColumn() -> CGRect {
        if panelContent.width > 0 { return panelContent }
        guard let hostPanel else { return .zero }
        return DaxHoverCardGeometry.panelContentColumn(
            windowFrame: hostPanel.frame, railWidth: CGFloat(model.cfg.railWidth),
            backdropInset: PanelBackdrop.inset(model.cfg), scale: scale)
    }

    private func fallbackRowFrame() -> CGRect {
        guard let hostPanel else { return .zero }
        let content = contentColumn()
        return CGRect(x: content.minX, y: hostPanel.frame.midY,
                      width: max(40, content.width), height: 20 * scale)
    }

    private func ensureWindow() {
        guard window == nil else { return }
        let panel = DaxHoverPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.level = hostPanel?.level ?? .floating
        panel.contentView = NSHostingView(rootView: DaxPanelHoverRoot(model: model, state: state))
        window = panel
    }

    private func present(_ item: DaxHoverItem) {
        guard canShow?() ?? true, let hostPanel, hostPanel.isVisible else {
            hideNow()
            return
        }
        let s = max(scale, 0.0001)
        let content = contentColumn()
        let maxCardW = min(DaxHoverCardMetrics.maxWidth,
                           max(DaxHoverCardMetrics.minWidth, content.width / s))
        let layout = DaxPanelTextMeasure.hoverLayout(for: item, maxWidth: maxCardW)
        let measureHost = NSHostingView(rootView: DaxPanelHoverCardView(theme: model.theme, item: item,
                                                                        maxWidth: maxCardW))
        let natural = measureHost.fittingSize
        let cardW = natural.width > 0 ? max(layout.size.width, ceil(natural.width)) : layout.size.width
        let cardH = natural.height >= DaxHoverCardMetrics.bar + 20 ? ceil(natural.height) : layout.size.height
        let size = CGSize(width: cardW, height: cardH)
        let cardSize = CGSize(width: size.width * s, height: size.height * s)
        let visible = hostPanel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? hostPanel.frame
        let cardRect = DaxHoverCardGeometry.frame(anchorRow: anchorRow, panelContent: content,
                                                  cardSize: cardSize, visible: visible, scale: s)
        let room = DaxHoverCardMetrics.shadowRoom * s
        let windowFrame = cardRect.insetBy(dx: -room, dy: -room)
        ensureWindow()
        guard let win = window else { return }
        state.scale = s
        state.maxWidth = maxCardW
        state.cardSize = size
        if state.item != item { state.item = item }
        win.level = hostPanel.level
        win.setFrame(windowFrame, display: true)
        if win.parent == nil {
            hostPanel.addChildWindow(win, ordered: .above)
        }
        if !isShown {
            isShown = true
            win.alphaValue = 0
            win.order(.above, relativeTo: hostPanel.windowNumber)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.1
                win.animator().alphaValue = 1
            }
        } else if win.alphaValue < 1 {
            win.alphaValue = 1
        }
    }

    private func hideNow() {
        isShown = false
        state.item = nil
        guard let win = window else { return }
        win.alphaValue = 0
        win.orderOut(nil)
    }

    private func hideAnimated() {
        guard isShown, let win = window else {
            hideNow()
            return
        }
        isShown = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            win.animator().alphaValue = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self, weak win] in
            MainActor.assumeIsolated {
                guard let self, let win, !self.isShown else { return }
                win.orderOut(nil)
                if self.machine.visibleItem == nil { self.state.item = nil }
            }
        }
    }
}

private final class DaxHoverPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The whole screen-space root inside the hover child panel. Content is drawn at unscaled size and scaled
/// to match the ops panel, with `shadowRoom` padding so `Raised` isn't clipped.
struct DaxPanelHoverRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var state: DaxPanelHoverState

    var body: some View {
        let t = model.theme
        let s = state.scale
        let room = DaxHoverCardMetrics.shadowRoom
        ZStack(alignment: .topLeading) {
            Color.clear
            if let item = state.item {
                DaxPanelHoverCardView(theme: t, item: item, maxWidth: state.maxWidth)
                    .padding(room)
                    .scaleEffect(s, anchor: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
    }
}

/// Tracks enters/exits on one overflowing row. It never hit-tests, so clicks and scrolling pass through to
/// the row underneath; `.activeAlways` keeps hover tracking alive while another app has keyboard focus.
struct DaxHoverTracker: NSViewRepresentable {
    let item: DaxHoverItem
    let controller: DaxPanelHoverController

    func makeNSView(context: Context) -> HoverTrackingNSView {
        let view = HoverTrackingNSView()
        view.item = item
        view.controller = controller
        return view
    }

    func updateNSView(_ nsView: HoverTrackingNSView, context: Context) {
        if nsView.item != item {
            nsView.replaceItem(item, controller: controller)
        } else {
            nsView.controller = controller
        }
    }

    static func dismantleNSView(_ nsView: HoverTrackingNSView, coordinator: ()) {
        nsView.tearDown()
    }
}

@MainActor
final class HoverTrackingNSView: NSView {
    weak var controller: DaxPanelHoverController?
    var item: DaxHoverItem?
    private var tracking: NSTrackingArea?
    private var inside = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        inside = true
        announceEnter()
    }

    override func mouseExited(with event: NSEvent) {
        inside = false
        announceExit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil, inside {
            inside = false
            announceExit()
        }
    }

    func tearDown() {
        if inside {
            inside = false
            announceExit()
        }
    }

    func replaceItem(_ newItem: DaxHoverItem, controller: DaxPanelHoverController) {
        if inside {
            inside = false
            announceExit()
        }
        item = newItem
        self.controller = controller
    }

    private func announceEnter() {
        guard let item, let controller else { return }
        let screenRect: CGRect? = window.map { win in
            win.convertToScreen(convert(bounds, to: nil))
        }
        controller.pointerEntered(item: item, rowFrame: screenRect)
    }

    private func announceExit() {
        guard let item, let controller else { return }
        controller.pointerExited(item: item)
    }
}

/// Panel-wide tracking area that dismisses the card when the pointer leaves the ops panel entirely.
struct DaxPanelExitTracker: NSViewRepresentable {
    let controller: DaxPanelHoverController

    func makeNSView(context: Context) -> PanelExitTrackingNSView {
        let view = PanelExitTrackingNSView()
        view.controller = controller
        return view
    }

    func updateNSView(_ nsView: PanelExitTrackingNSView, context: Context) {
        nsView.controller = controller
    }
}

@MainActor
final class PanelExitTrackingNSView: NSView {
    weak var controller: DaxPanelHoverController?
    private var tracking: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseExited(with event: NSEvent) {
        controller?.pointerLeftPanel()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { controller?.pointerLeftPanel() }
    }
}
