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
}

/// Slack's page inside the shared R2 pop-out frame: one 40 right rail, one-path elbows, a CLOSE cap,
/// a nonblank status bar, the QUICK bridge, and one composited shadow. The WebView wraps flush inside
/// the frame (masked at the right inner elbow curves); the glass underlay never gets a second copy.
struct SlackDockRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var slack: SlackModel
    @ObservedObject var state: SlackDockState
    var layer = GlassLayer.content
    var offlineContent: AnyView? = nil

    var body: some View {
        GeometryReader { g in
            let s = state.scale
            let r = state.panelRect
            let t = model.theme
            let viewport = SlackDockGeometry.contentRect(in: r, scale: s)
            let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: SlackDockMetrics.connector)
            let rails = [
                TodoRailPanel(code: "01", label: "SLACK", hex: t.hexValue("railCore"),
                              slot: TodoRailSlot(fixed: 96)),
                TodoRailPanel(label: "QUICK", hex: t.hexValue("pillNow")),
            ]
            let status = SlackDockGeometry.status(unread: slack.unread, activity: slack.activity, todos: slack.todos)
            let footer = [LBarSegment(status, role: "pillNow")]
            let innerRadius = LCARSSpec.innerCorner * s
            ZStack(alignment: .topLeading) {
                Color.clear
                ZStack(alignment: .topLeading) {
                    TodoPanelFrame(theme: t, cfg: model.cfg, title: "SLACK · FLEET WORKSPACE",
                                   arm: arm, armTrailing: true, railTrailing: true,
                                   contentShown: state.phase == .open, contentHalo: false,
                                   footerSegments: footer, railPanels: rails,
                                   armHex: t.hexValue("pillNow"),
                                   alignCapBackdrop: true,
                                   backdropShadeHex: SlackDockMetrics.backdropHex,
                                   backdropShadeOpacity: SlackDockMetrics.backdropShade,
                                   close: { slack.closeDock() }) {
                        EmptyView()
                    }
                    .flyoutScaled(size: r.size, scale: s)
                    if layer != .underlay {
                        interior(innerRadius: innerRadius)
                            .frame(width: viewport.width, height: viewport.height)
                            .offset(x: viewport.minX - r.minX, y: viewport.minY - r.minY)
                            .opacity(state.phase == .open ? 1 : 0)
                            .animation(.easeIn(duration: 0.1).delay(state.phase == .open ? 0.2 : 0),
                                       value: state.phase == .open)
                    }
                }
                .frame(width: r.width, height: r.height, alignment: .topLeading)
                .modifier(TerminalGrow(phase: state.phase, rect: r, windowSize: g.size,
                                       anchorY: state.anchorY, scale: s))
            }
            .animation(.easeInOut(duration: 0.25), value: state.panelRect)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }

    @ViewBuilder
    private func interior(innerRadius: CGFloat) -> some View {
        if slack.dockOpen, let page = slack.pageForDock {
            SlackWebRepresentable(page: page, innerRadius: innerRadius)
        } else if let offlineContent {
            offlineContent.clipShape(SlackInteriorShape(innerRadius: innerRadius))
        }
    }
}

private struct SlackInteriorShape: Shape {
    let innerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(SlackDockGeometry.interiorMaskPath(size: rect.size, innerCorner: innerRadius))
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// Re-hosts the one Slack page in the frame, masked to the 44pt right inner elbows, without reloading it.
private struct SlackWebRepresentable: NSViewRepresentable {
    let page: WKWebView
    let innerRadius: CGFloat

    func makeNSView(context: Context) -> SlackWebContainer { SlackWebContainer() }

    func updateNSView(_ container: SlackWebContainer, context: Context) {
        container.innerRadius = innerRadius
        guard page.superview !== container else { return }
        page.removeFromSuperview()
        container.addSubview(page)
        page.frame = container.bounds
        page.autoresizingMask = [.width, .height]
    }
}

/// Hosts the Slack WKWebView and clips it with a CAShapeLayer matching the right rail's inner elbow curves.
private final class SlackWebContainer: NSView {
    private let maskLayer = CAShapeLayer()
    var innerRadius: CGFloat = LCARSSpec.innerCorner {
        didSet {
            if abs(oldValue - innerRadius) > 0.01 { updateMask() }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.mask = maskLayer
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsLayer, layer?.mask !== maskLayer { layer?.mask = maskLayer }
        updateMask()
    }

    override func layout() {
        super.layout()
        if wantsLayer, layer?.mask !== maskLayer { layer?.mask = maskLayer }
        updateMask()
    }

    private func updateMask() {
        maskLayer.frame = bounds
        maskLayer.path = SlackDockGeometry.interiorMaskPath(size: bounds.size, innerCorner: innerRadius)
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
    var onFocusChange: ((Bool) -> Void)?

    init(model: Model, slack: SlackModel) {
        self.model = model
        self.slack = slack
        window = FlyoutWindow(state: state,
                              content: SlackDockRoot(model: model, slack: slack, state: state),
                              glass: SlackDockRoot(model: model, slack: slack, state: state, layer: .underlay))
        window.exclusive = false
        window.onCancel = { [weak slack] in slack?.closeDock() }
        window.onBecomeKey = { [weak self] in
            self?.onFocusChange?(true)
            self?.focusPage()
        }
        window.onResignKey = { [weak self] in self?.onFocusChange?(false) }
    }

    var isOpen: Bool { window.isOpen }
    var isFocused: Bool { window.panel?.isKeyWindow == true }

    func open(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen) {
        layout(frame: frame, anchorY: anchorY, commsPanel: commsPanel, on: screen)
        window.open(focus: true)
        // SwiftUI re-hosts the page a beat after the panel is out: hand it the keyboard once it lands.
        DispatchQueue.main.async { [weak self] in self?.focusPage() }
    }

    func relayout(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen) {
        guard window.isOpen else { return }
        layout(frame: frame, anchorY: anchorY, commsPanel: commsPanel, on: screen)
    }

    func close(closed: @escaping () -> Void) {
        window.close(closed: closed)
    }

    private func layout(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen) {
        let win = window.coverLeft(of: commsPanel, on: screen, bottom: commsPanel.minY)
        state.scale = CGFloat(model.cfg.scale)
        state.anchorY = win.maxY - anchorY
        state.panelRect = CGRect(x: frame.minX - win.minX, y: win.maxY - frame.maxY,
                                 width: frame.width, height: frame.height)
    }

    /// The page takes the keyboard the moment the pane is out — the rule the TUI follows with its
    /// key view — so ⌘K and the page's other shortcuts work without clicking inside the pane first.
    private func focusPage() {
        guard let panel = window.panel, let page = slack.pageForDock, page.window === panel else { return }
        panel.initialFirstResponder = page
        if panel.firstResponder !== page {
            panel.makeFirstResponder(page)
        }
    }
}

/// Mock Slack dark interior for offline renders, verifying edge-to-edge wrapping and 44pt inner elbow curves.
struct SlackOfflineMockView: View {
    var body: some View {
        HStack(spacing: 0) {
            // Far-left workspace/home icon rail.
            VStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 8).fill(Color(hex: "#353942")).frame(width: 34, height: 34)
                ForEach(0..<4, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(hex: i == 0 ? "#2D333D" : "#1F242D"))
                        .frame(width: 32, height: 32)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 38)
            .padding(.horizontal, 12)
            .frame(width: 58)
            .background(Color(hex: "#12151C"))
            Rectangle().fill(Color(hex: "#252932")).frame(width: 1)
            // Channel sidebar + main conversation pane.
            VStack(spacing: 0) {
                // Top nav bar with search and ? icon shifted left of the 44pt curve.
                HStack(spacing: 10) {
                    Spacer(minLength: 100)
                    RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#2A2E38"))
                        .frame(width: 340, height: 24)
                        .overlay(alignment: .leading) {
                            Text("Search Fleet").font(.system(size: 12)).foregroundColor(Color(hex: "#9EA5BA"))
                                .padding(.leading, 10)
                        }
                    Spacer(minLength: 0)
                    Circle().stroke(Color(hex: "#8A90A6"), lineWidth: 1.5).frame(width: 20, height: 20)
                        .overlay(Text("?").font(.system(size: 11, weight: .semibold)).foregroundColor(Color(hex: "#D2D5DF")))
                }
                .padding(.trailing, 32)
                .frame(height: 40)
                .background(Color(hex: "#12151C"))
                Rectangle().fill(Color(hex: "#252932")).frame(height: 1)
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Fleet").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                        ForEach(["Unreads", "Recap", "Drafts & sent", "Saved", "#help-customers", "#general"], id: \.self) { row in
                            Text(row).font(.system(size: 13))
                                .foregroundColor(row == "Unreads" ? .white : Color(hex: "#A4AAB8"))
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 6).fill(row == "Unreads" ? Color(hex: "#2A6B8F") : .clear))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .frame(width: 210)
                    .background(Color(hex: "#161920"))
                    Rectangle().fill(Color(hex: "#252932")).frame(width: 1)
                    VStack(spacing: 10) {
                        Spacer()
                        Text("Unreads — All caught up")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Color(hex: "#D2D5DF"))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: "#1A1D21"))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#12151C"))
    }
}

/// The real Slack frame and left-growing mask for offline renders; no page or network is loaded.
@MainActor
struct SlackDockOfflineScene: View {
    static var size: CGSize {
        CGSize(width: SlackDockMetrics.desiredWidth + SlackDockMetrics.connector + 2 * Reveal.margin,
               height: SlackDockMetrics.desiredHeight + 2 * Reveal.margin)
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
        state.panelRect = CGRect(x: Reveal.margin, y: Reveal.margin,
                                 width: SlackDockMetrics.desiredWidth, height: SlackDockMetrics.desiredHeight)
        state.anchorY = state.panelRect.minY + TerminalRailLayout.bridgeY(frameHeight: state.panelRect.height)
    }

    var body: some View {
        SlackDockRoot(model: model, slack: model.slack, state: state, layer: layer,
                      offlineContent: AnyView(SlackOfflineMockView()))
            .frame(width: Self.size.width, height: Self.size.height)
            .background { if layer == .underlay { TerminalRenderWallpaper() } }
    }
}
