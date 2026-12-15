import AppKit
import SwiftUI
import WebKit

/// What the Slack pane's SwiftUI content reads: the shared flyout animation and its frame in the window.
@MainActor
final class SlackDockState: ObservableObject, FlyoutAnimating {
    @Published var phase = FlyoutPhase.closed
    @Published var focused = false
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1
    /// The TUI's bottom in this window's top-down coordinates; nil when only Slack is open.
    @Published var upperPaneBottom: CGFloat?
}

/// Slack's page inside the shared R2 pop-out frame: one 40 right rail, one-path elbows, a CLOSE cap,
/// a nonblank status bar, the QUICK bridge, and one composited shadow. The WebView is content only;
/// the glass underlay never gets a second copy of the page.
struct SlackDockRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var slack: SlackModel
    @ObservedObject var state: SlackDockState
    var layer = GlassLayer.content

    var body: some View {
        GeometryReader { g in
            let s = state.scale
            let r = state.panelRect
            let t = model.theme
            let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: SlackDockMetrics.connector / s)
            let rails = [
                TodoRailPanel(code: "01", label: "SLACK", hex: t.hexValue("pillNow"),
                              slot: TodoRailSlot(fixed: 96)),
                TodoRailPanel(label: "QUICK", hex: t.hexValue("pillNow")),
            ]
            let distance = state.upperPaneBottom.map { r.minY - $0 }
            let spine = SlackDockGeometry.spineLength(distanceToPaneAbove: distance, scale: s)
            let status = SlackDockGeometry.status(unread: slack.unread, activity: slack.activity, todos: slack.todos)
            let footer = [LBarSegment(status, role: "pillNow")]
            ZStack(alignment: .topLeading) {
                Color.clear
                TodoPanelFrame(theme: t, cfg: model.cfg, title: "SLACK · FLEET WORKSPACE",
                               arm: arm, armTrailing: true, railTrailing: true,
                               contentShown: state.phase == .open, contentHalo: false,
                               footerSegments: footer, railPanels: rails,
                               armHex: t.hexValue("pillNow"), spine: spine / s, spineHex: t.hexValue("pillNow"),
                               close: { slack.closeDock() }) {
                    if layer != .underlay, slack.dockOpen, let page = slack.pageForDock {
                        SlackWebRepresentable(page: page)
                    }
                }
                .flyoutScaled(size: r.size, scale: s)
                .frame(width: r.width, height: r.height, alignment: .topLeading)
                .modifier(TerminalGrow(phase: state.phase, rect: r, windowSize: g.size,
                                       anchorY: state.anchorY, scale: s, topExtension: spine))
            }
            .animation(.easeInOut(duration: 0.25), value: state.panelRect)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }
}

/// Re-hosts the one Slack page in the frame, without reloading it or putting a second page in the glass.
private struct SlackWebRepresentable: NSViewRepresentable {
    let page: WKWebView

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ container: NSView, context: Context) {
        guard page.superview !== container else { return }
        page.removeFromSuperview()
        container.addSubview(page)
        page.frame = container.bounds
        page.autoresizingMask = [.width, .height]
    }
}

/// The Slack pane's window: the shared big flyout window and grow animation, but nonexclusive so the
/// TUI can stay open above it. SlackModel owns it and moves the page back to the probe after closing.
@MainActor
final class SlackDockWindow {
    private let model: Model
    private let slack: SlackModel
    private let state = SlackDockState()
    private let window: FlyoutWindow

    init(model: Model, slack: SlackModel) {
        self.model = model
        self.slack = slack
        window = FlyoutWindow(state: state,
                              content: SlackDockRoot(model: model, slack: slack, state: state),
                              glass: SlackDockRoot(model: model, slack: slack, state: state, layer: .underlay))
        window.exclusive = false
        window.onCancel = { [weak slack] in slack?.closeDock() }
    }

    var isOpen: Bool { window.isOpen }

    func open(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen, above: CGRect? = nil) {
        layout(frame: frame, anchorY: anchorY, commsPanel: commsPanel, on: screen, above: above)
        window.open(focus: true)
    }

    func relayout(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen, above: CGRect? = nil) {
        guard window.isOpen else { return }
        layout(frame: frame, anchorY: anchorY, commsPanel: commsPanel, on: screen, above: above)
    }

    func close(closed: @escaping () -> Void) {
        window.close(closed: closed)
    }

    private func layout(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen, above: CGRect?) {
        let win = window.coverLeft(of: commsPanel, on: screen, bottom: commsPanel.minY)
        state.scale = CGFloat(model.cfg.scale)
        state.anchorY = win.maxY - anchorY
        state.upperPaneBottom = above.map { win.maxY - $0.minY }
        state.panelRect = CGRect(x: frame.minX - win.minX, y: win.maxY - frame.maxY,
                                 width: frame.width, height: frame.height)
    }
}

/// The real Slack frame and left-growing mask for offline renders; no page or network is loaded.
@MainActor
struct SlackDockOfflineScene: View {
    static var size: CGSize {
        CGSize(width: SlackDockMetrics.desiredWidth + SlackDockMetrics.connector + 2 * Reveal.margin,
               height: SlackDockMetrics.desiredHeight + TerminalMetrics.defaultSize.height
                   + SlackDockMetrics.gap + 2 * Reveal.margin)
    }

    let model: Model
    var layer = GlassLayer.content
    private let state: SlackDockState

    init(model: Model, layer: GlassLayer = .content) {
        self.model = model
        self.layer = layer
        state = SlackDockState()
        state.phase = .open
        state.scale = 1
        state.panelRect = CGRect(x: Reveal.margin,
                                 y: Reveal.margin + TerminalMetrics.defaultSize.height + SlackDockMetrics.gap,
                                 width: SlackDockMetrics.desiredWidth, height: SlackDockMetrics.desiredHeight)
        state.anchorY = state.panelRect.minY + TerminalRailLayout.bridgeY(frameHeight: state.panelRect.height)
    }

    var body: some View {
        SlackDockRoot(model: model, slack: model.slack, state: state, layer: layer)
            .frame(width: Self.size.width, height: Self.size.height)
            .background { if layer == .underlay { TerminalRenderWallpaper() } }
    }
}
