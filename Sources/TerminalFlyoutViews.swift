import SwiftUI

/// The terminal flyout's SwiftUI content: a right-rail LCARS frame with a right-facing connector.
struct TerminalFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var state: TerminalFlyoutState
    let session: TerminalSession
    var kind: QuickTerminalKind = .tui
    var layer = GlassLayer.content

    var body: some View {
        GeometryReader { g in
            let s = state.scale
            let r = state.panelRect
            let inset = PanelBackdrop.inset(model.cfg)
            let rail = CGFloat(model.cfg.railWidth)
            let viewport = TerminalGeometry.viewportRect(in: r, rail: rail, inset: inset, scale: s)
            let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: TerminalMetrics.connector / s)
            ZStack(alignment: .topLeading) {
                Color.clear
                ZStack(alignment: .topLeading) {
                    TerminalPanelFrame(model: model, onClose: { session.close() }, arm: arm,
                                       contentShown: state.phase == .open, pinned: state.pinned,
                                       title: kind.title, railCode: kind.railCode,
                                       onTogglePin: { state.pinned.toggle() }) {
                        EmptyView()
                    }
                    .flyoutScaled(size: r.size, scale: s)
                    if layer != .underlay {
                        TerminalView(session: session, bracketedPaste: session.screen.bracketedPaste,
                                     overGlass: model.cfg.glass.on) { session.close() }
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
}

/// Left-growing counterpart to FlyoutGrow: the terminal's connector starts at rect.maxX, not rect.minX.
struct TerminalGrow: ViewModifier {
    let phase: FlyoutPhase
    let rect: CGRect
    let windowSize: CGSize
    let anchorY: CGFloat
    let scale: CGFloat

    private var revealPhase: TerminalRevealPhase {
        switch phase {
        case .closed: return .closed
        case .bar: return .bar
        case .open: return .open
        }
    }

    func body(content: Content) -> some View {
        let geometry = TerminalGeometry.leftGrow(panelRect: rect, windowSize: windowSize, anchorY: anchorY,
                                                 scale: scale, margin: Reveal.margin * scale, phase: revealPhase)
        content
            .mask(alignment: .topLeading) {
                Rectangle()
                    .frame(width: geometry.mask.width, height: geometry.mask.height)
                    .offset(x: geometry.mask.minX - geometry.contentOrigin.x,
                            y: geometry.mask.minY - geometry.contentOrigin.y)
            }
            .offset(x: geometry.contentOrigin.x, y: geometry.contentOrigin.y)
    }
}

/// The terminal panel's LCARS frame: one composited shell (top bar with `CLOSE ✕`, right `TUI`/`ZSH` rail,
/// sleek 20pt bottom bar, concave inner corners, and connector arm) casting a single unified shadow over the
/// terminal display and its glass backdrop.
struct TerminalPanelFrame<Content: View>: View {
    @ObservedObject var model: Model
    var onClose: (() -> Void)? = nil
    var arm: TodoArm? = nil
    var contentShown = true
    var pinned = false
    /// The launcher's name in the top bar and its code on the bottom rail.
    var title = "TERMINAL"
    var railCode = "ZSH"
    var onTogglePin: (() -> Void)? = nil
    @ViewBuilder let content: Content

    @Environment(\.glassLayer) private var layer

    var body: some View {
        let t = model.theme
        let inset = PanelBackdrop.inset(model.cfg)
        let rail = CGFloat(model.cfg.railWidth)
        let insets = TerminalMetrics.contentInsets(rail: rail)
        let topHex = t.hexValue("railCore")
        let logHex = t.hexValue("railAtmos")
        if layer == .underlay {
            Color.clear.background { backdrop }
        } else {
            ZStack(alignment: .topLeading) {
                if !model.cfg.glass.on {
                    // No glass: keep a dark backing so terminal text stays readable.
                    Color.black
                        .padding(.top, TerminalMetrics.frameBarHeight)
                        .padding(.bottom, TerminalMetrics.frameBarHeight)
                        .padding(.leading, LCARSMetrics.capRadius)
                        .padding(.trailing, rail)
                        .opacity(contentShown ? 1 : 0)
                        .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
                        .allowsHitTesting(false)
                }

                content
                    .padding(.top, insets.top)
                    .padding(.bottom, insets.bottom)
                    .padding(.leading, insets.left)
                    .padding(.trailing, insets.right)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .opacity(contentShown ? 1 : 0)
                    .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)

                shell(t: t, rail: rail, inset: inset, topHex: topHex, logHex: logHex)
                    .compositingGroup().modifier(Raised())
            }
            .padding(inset)
            .background { backdrop }
            .background { bodyShape.fill(clickCatcher).padding(.leading, LCARSMetrics.capRadius) }
            .foregroundColor(t("text"))
        }
    }

    private func shell(t: Theme, rail: CGFloat, inset: CGFloat, topHex: String, logHex: String) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                topBar(t: t, topHex: topHex)
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .overlay(alignment: .topTrailing) {
                        if !t.outline { innerCorner(top: true, hex: topHex) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if !t.outline { innerCorner(top: false, hex: logHex) }
                    }
                bottomBar(t: t, logHex: logHex)
            }
            VStack(spacing: TerminalMetrics.sectionSpacing) {
                Text(title)
                    .font(lfont(13, 600)).tracking(0.8).lineLimit(1)
                    .padding(.leading, 8).padding(.bottom, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .surface(t, topHex, UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                                               bottomTrailingRadius: 0, topTrailingRadius: LCARSMetrics.elbow))
                Text(railCode)
                    .font(lfont(13, 600)).tracking(0.8).lineLimit(1)
                    .padding(.leading, 8).padding(.top, 4)
                    .frame(maxWidth: .infinity, minHeight: TerminalMetrics.bottomRailHeight,
                           maxHeight: TerminalMetrics.bottomRailHeight, alignment: .topLeading)
                    .surface(t, logHex, UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                                               bottomTrailingRadius: LCARSMetrics.elbow, topTrailingRadius: 0))
            }
            .frame(width: rail)
            .allowsHitTesting(false)
        }
        .background(alignment: .topTrailing) {
            if let arm {
                // Bridges from the COMMS side panel into the right rail with a 4pt overlap to prevent seams.
                Color.clear
                    .frame(width: arm.length + 4 + inset, height: FlyoutWindow.barHeight)
                    .surface(t, topHex)
                    .offset(x: arm.length + inset, y: arm.y - inset - FlyoutWindow.barHeight / 2)
                    .allowsHitTesting(false)
            }
        }
    }

    private func topBar(t: Theme, topHex: String) -> some View {
        HStack(spacing: 4) {
            Button(action: { onClose?() }) {
                Text("CLOSE ✕")
                    .font(lfont(13, 600)).tracking(1).lineLimit(1).fixedSize()
                    .padding(.leading, 12).padding(.trailing, 8)
                    .frame(maxHeight: .infinity)
                    .surface(t, t.hexValue("cap"), endCap)
                    .contentShape(endCap)
            }
            .buttonStyle(PressDim())
            .help("Close (⌘W)")

            if let onTogglePin {
                Button(action: onTogglePin) {
                    Text("PIN").font(lfont(13, 600)).tracking(1).padding(.horizontal, 8)
                        .frame(maxHeight: .infinity)
                        .surface(t, t.hexValue(pinned ? "pillNow" : "pill"), solid: pinned)
                }
                .buttonStyle(PressDim())
                .help(pinned ? "Pinned: floats above other apps. Click to unpin" : "Pin: keep floating above other apps")
            }

            Text(title)
                .font(lfont(13, 600)).tracking(1).lineLimit(1)
                .padding(.trailing, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .surface(t, topHex)
        }
        .frame(height: TerminalMetrics.frameBarHeight)
    }

    private func bottomBar(t: Theme, logHex: String) -> some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: TerminalMetrics.frameBarHeight)
            .surface(t, logHex, endCap)
            .allowsHitTesting(false)
    }

    private func innerCorner(top: Bool, hex: String) -> some View {
        InnerCorner(top: top).fill(Color(hex: hex))
            .frame(width: TerminalMetrics.innerCorner, height: TerminalMetrics.innerCorner)
            .scaleEffect(x: -1, y: 1)
            .allowsHitTesting(false)
    }

    private var endCap: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: LCARSMetrics.capRadius, bottomLeadingRadius: LCARSMetrics.capRadius,
                               bottomTrailingRadius: 0, topTrailingRadius: 0)
    }

    private var bodyShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                               bottomTrailingRadius: LCARSMetrics.elbow, topTrailingRadius: LCARSMetrics.elbow)
    }

    private var backdrop: some View {
        let capInset = model.cfg.glass.on ? LCARSMetrics.capRadius : 0
        return PanelBackdrop(cfg: model.cfg, elbow: LCARSMetrics.elbow,
                             cap: model.cfg.glass.on ? 0 : LCARSMetrics.capRadius,
                             legacyRadius: 40, railOnRight: true)
            .padding(.leading, capInset)
    }
}
