import AppKit
import SwiftUI
import WebKit

/// What the TXT pane's SwiftUI content reads: the shared flyout animation and its frame in the window.
@MainActor
final class MessagesDockState: ObservableObject, FlyoutAnimating {
    @Published var phase = FlyoutPhase.closed
    @Published var focused = false
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1
}

/// Google Messages inside the shared R2 pop-out frame: one 40 right rail, one-path elbows, a CLOSE
/// cap, a nonblank status bar, the QUICK bridge, and one composited shadow — the same shell as the
/// Slack pane, with the TXT rail label and a CONNECTING/READY bar. The WebView wraps flush inside
/// the frame (masked at the right inner elbow curves); the glass underlay never gets a second copy.
struct MessagesDockRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var messages: MessagesModel
    @ObservedObject var state: MessagesDockState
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
                TodoRailPanel(code: "01", label: "TXT", hex: t.hexValue("railCore"),
                              slot: TodoRailSlot(fixed: 96)),
                TodoRailPanel(label: "QUICK", hex: t.hexValue("pillNow")),
            ]
            let status = MessagesPane.status(loaded: messages.loaded)
            let footer = [LBarSegment(status, role: "pillNow")]
            let innerRadius = LCARSSpec.innerCorner * s
            ZStack(alignment: .topLeading) {
                Color.clear
                ZStack(alignment: .topLeading) {
                    TodoPanelFrame(theme: t, cfg: model.cfg, title: "TXT · GOOGLE MESSAGES",
                                   arm: arm, armTrailing: true, railTrailing: true,
                                   contentShown: state.phase == .open, contentHalo: false,
                                   footerSegments: footer, railPanels: rails,
                                   armHex: t.hexValue("pillNow"),
                                   alignCapBackdrop: true,
                                   backdropShadeHex: SlackDockMetrics.backdropHex,
                                   backdropShadeOpacity: SlackDockMetrics.backdropShade,
                                   close: { messages.closeDock() }) {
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

    /// The page stays hosted once made — closing orders the window away with it — so reopening never
    /// reloads. Until the first open there's no page: the offline mock stands in for renders.
    @ViewBuilder
    private func interior(innerRadius: CGFloat) -> some View {
        if let page = messages.pageForDock {
            WebPaneRepresentable(page: page, innerRadius: innerRadius)
        } else if let offlineContent {
            offlineContent.clipShape(WebInteriorShape(innerRadius: innerRadius))
        }
    }
}

/// The TXT pane's window: the shared big flyout window and grow animation, but nonexclusive so the
/// TUI can stay open above it. MessagesModel owns it; the page lives in it for good once made.
@MainActor
final class MessagesDockWindow {
    private let model: Model
    private let messages: MessagesModel
    private let state = MessagesDockState()
    private let window: FlyoutWindow
    var onFocusChange: ((Bool) -> Void)?

    init(model: Model, messages: MessagesModel) {
        self.model = model
        self.messages = messages
        window = FlyoutWindow(state: state,
                              content: MessagesDockRoot(model: model, messages: messages, state: state),
                              glass: MessagesDockRoot(model: model, messages: messages, state: state, layer: .underlay))
        window.exclusive = false
        window.onCancel = { [weak messages] in messages?.closeDock() }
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

    /// The page takes the keyboard the moment the pane is out — the rule the TUI follows with its key
    /// view — so typing works without clicking inside the pane first.
    private func focusPage() {
        guard let panel = window.panel, let page = messages.pageForDock, page.window === panel else { return }
        panel.initialFirstResponder = page
        if panel.firstResponder !== page {
            panel.makeFirstResponder(page)
        }
    }
}

/// Mock Messages dark interior for offline renders: a conversation list beside one open thread.
struct MessagesOfflineMockView: View {
    private let conversations: [(String, String, Bool)] = [
        ("Dad", "See you at 6 then", false),
        ("Priya Okafor", "The FR draft looks good — shipping it", true),
        ("Fleet alerts", "4711 resolved: osquery table merged", false),
        ("Marcus Reid", "Key rotation done on Globex", false),
        ("Mom", "Call me when you can", false),
    ]

    var body: some View {
        HStack(spacing: 0) {
            // Conversation list.
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("Messages").font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                    Spacer(minLength: 0)
                    Circle().stroke(Color(hex: "#9AA0A6"), lineWidth: 1.5).frame(width: 18, height: 18)
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                ForEach(conversations, id: \.0) { row in
                    HStack(spacing: 10) {
                        Circle().fill(Color(hex: row.2 ? "#8AB4F8" : "#5F6368")).frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.0).font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                            Text(row.1).font(.system(size: 12)).foregroundColor(Color(hex: "#9AA0A6"))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(row.2 ? Color(hex: "#004A77") : .clear)
                        .padding(.horizontal, 8))
                }
                Spacer(minLength: 0)
            }
            .frame(width: 300)
            .background(Color(hex: "#202124"))
            Rectangle().fill(Color(hex: "#3C4043")).frame(width: 1)
            // The open thread.
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Circle().fill(Color(hex: "#8AB4F8")).frame(width: 30, height: 30)
                    Text("Priya Okafor").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(Color(hex: "#202124"))
                Rectangle().fill(Color(hex: "#3C4043")).frame(height: 1)
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    bubble("The FR draft looks good — shipping it", out: false)
                    bubble("Perfect. I'll watch the merge queue.", out: true)
                    bubble("It's in. Thanks!", out: false)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 18).fill(Color(hex: "#303134")).frame(height: 36)
                        .overlay(Text("Text message").font(.system(size: 13)).foregroundColor(Color(hex: "#9AA0A6")),
                                 alignment: .leading)
                        .padding(.leading, 6)
                    Circle().fill(Color(hex: "#8AB4F8")).frame(width: 30, height: 30)
                }
                .padding(10)
                .background(Color(hex: "#202124"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#202124"))
    }

    private func bubble(_ text: String, out: Bool) -> some View {
        HStack {
            if out { Spacer(minLength: 60) }
            Text(text).font(.system(size: 13)).foregroundColor(.white)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: out ? "#0B57D0" : "#3C4043")))
            if !out { Spacer(minLength: 60) }
        }
    }
}

/// The real TXT frame and left-growing mask for offline renders; no page or network is loaded.
@MainActor
struct MessagesDockOfflineScene: View {
    static var size: CGSize {
        CGSize(width: SlackDockMetrics.desiredWidth + SlackDockMetrics.connector + 2 * Reveal.margin,
               height: SlackDockMetrics.desiredHeight + 2 * Reveal.margin)
    }

    let model: Model
    let messages: MessagesModel
    var layer = GlassLayer.content
    private let state: MessagesDockState

    init(model: Model, messages: MessagesModel, layer: GlassLayer = .content) {
        self.model = model
        self.messages = messages
        self.layer = layer
        state = MessagesDockState()
        state.phase = .open
        state.scale = 1
        state.panelRect = CGRect(x: Reveal.margin, y: Reveal.margin,
                                 width: SlackDockMetrics.desiredWidth, height: SlackDockMetrics.desiredHeight)
        state.anchorY = state.panelRect.minY + TerminalRailLayout.bridgeY(frameHeight: state.panelRect.height)
    }

    var body: some View {
        MessagesDockRoot(model: model, messages: messages, state: state, layer: layer,
                         offlineContent: AnyView(MessagesOfflineMockView()))
            .frame(width: Self.size.width, height: Self.size.height)
            .background { if layer == .underlay { TerminalRenderWallpaper() } }
    }
}
