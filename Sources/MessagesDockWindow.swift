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
        window.onFocusChange = { [weak self] focused in self?.onFocusChange?(focused) }
        window.onBecomeKey = { [weak self] in self?.focusPage() }
    }

    var isOpen: Bool { window.isOpen }
    var isFocused: Bool { window.isFocused }

    /// An open/save dialog is up from this pane: keep the pane floating while Finder has the keyboard.
    func beginModal() {
        window.presentingModal = true
    }

    /// The dialog closed. Restore the pane's keyboard focus while it still counts as focused, so it never
    /// drops to the desktop for a frame.
    func endModal(restoreFocus: Bool) {
        if restoreFocus && window.isOpen && NSApp.isActive {
            window.takeFocus()
            focusPage()
        }
        window.presentingModal = false
    }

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

/// Mock Messages dark interior for offline renders: the narrow single-pane layout Google Messages
/// shows at the TXT pane's width — a header, Start chat, and the conversation list.
struct MessagesOfflineMockView: View {
    private let conversations: [(String, String, String, Bool)] = [
        ("Dad", "See you at 6 then", "3 min", false),
        ("Priya Okafor", "The FR draft looks good — shipping it", "Tue", true),
        ("Fleet alerts", "4711 resolved: osquery table merged", "Mon", false),
        ("Marcus Reid", "Key rotation done on Globex", "Thu", false),
        ("Mom", "Call me when you can", "Wed", false),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: "#9AA0A6")).frame(width: 18, height: 2)
                Text("Google Messages").font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                Spacer(minLength: 0)
                Circle().fill(Color(hex: "#8AB4F8")).frame(width: 26, height: 26)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 16).fill(Color(hex: "#C2E7FF")).frame(width: 118, height: 34)
                    .overlay {
                        HStack(spacing: 6) {
                            Circle().stroke(Color(hex: "#001D35"), lineWidth: 2).frame(width: 12, height: 12)
                            Text("Start chat").font(.system(size: 13, weight: .semibold)).foregroundColor(Color(hex: "#001D35"))
                        }
                    }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
            Rectangle().fill(Color(hex: "#3C4043")).frame(height: 1)
            VStack(spacing: 0) {
                ForEach(conversations, id: \.0) { row in
                    HStack(spacing: 12) {
                        Circle().fill(Color(hex: row.3 ? "#8AB4F8" : "#5F6368")).frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(row.0).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                                Spacer(minLength: 0)
                                Text(row.2).font(.system(size: 11)).foregroundColor(Color(hex: "#9AA0A6"))
                            }
                            Text(row.1).font(.system(size: 12)).foregroundColor(Color(hex: "#9AA0A6"))
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(row.3 ? Color(hex: "#004A77").opacity(0.65) : .clear)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#202124"))
    }
}

/// The real TXT frame and left-growing mask for offline renders; no page or network is loaded.
@MainActor
struct MessagesDockOfflineScene: View {
    static var size: CGSize {
        CGSize(width: MessagesDockMetrics.desiredWidth + SlackDockMetrics.connector + 2 * Reveal.margin,
               height: MessagesDockMetrics.desiredHeight + 2 * Reveal.margin)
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
                                 width: MessagesDockMetrics.desiredWidth, height: MessagesDockMetrics.desiredHeight)
        state.anchorY = state.panelRect.minY + TerminalRailLayout.bridgeY(frameHeight: state.panelRect.height)
    }

    var body: some View {
        MessagesDockRoot(model: model, messages: messages, state: state, layer: layer,
                         offlineContent: AnyView(MessagesOfflineMockView()))
            .frame(width: Self.size.width, height: Self.size.height)
            .background { if layer == .underlay { TerminalRenderWallpaper() } }
    }
}
