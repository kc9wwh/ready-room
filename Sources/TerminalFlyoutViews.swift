import SwiftUI

/// The terminal flyout's SwiftUI content: a right-rail LCARS frame with a right-facing connector.
struct TerminalFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var state: TerminalFlyoutState
    let session: TerminalSession
    var layer = GlassLayer.content

    var body: some View {
        GeometryReader { g in
            let s = state.scale
            let r = state.panelRect
            let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: TerminalMetrics.connector / s)
            ZStack(alignment: .topLeading) {
                Color.clear
                TerminalPanelFrame(model: model, onClose: { session.close() }, arm: arm, contentShown: state.phase == .open) {
                    TerminalView(session: session, bracketedPaste: session.screen.bracketedPaste) { session.close() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .flyoutScaled(size: r.size, scale: s)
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

/// Right-rail LCARS frame for the terminal panel.
struct TerminalPanelFrame<Content: View>: View {
    @ObservedObject var model: Model
    var onClose: (() -> Void)? = nil
    var arm: TodoArm? = nil
    var contentShown = true
    @ViewBuilder let content: Content

    @Environment(\.glassLayer) private var layer
    private let rail = TerminalMetrics.railWidth
    private let elbow: CGFloat = 28
    private let bar: CGFloat = 20

    var body: some View {
        let t = model.theme
        if layer == .underlay {
            Color.clear.background { PanelBackdrop(cfg: model.cfg, elbow: elbow, railOnRight: true) }
        } else {
            ZStack(alignment: .topLeading) {
                shell(t.hexValue("railCore")).compositingGroup().modifier(Raised())
                content
                    .padding(.leading, TerminalMetrics.contentInsets.left)
                    .padding(.trailing, TerminalMetrics.contentInsets.right)
                    .padding(.top, TerminalMetrics.contentInsets.top)
                    .padding(.bottom, TerminalMetrics.contentInsets.bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .modifier(Halo())
                    .opacity(contentShown ? 1 : 0)
                    .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
            }
            .background { PanelBackdrop(cfg: model.cfg, elbow: elbow, railOnRight: true) }
            .background(RoundedRectangle(cornerRadius: elbow).fill(clickCatcher))
            .foregroundColor(t("text"))
        }
    }

    private func shell(_ railHex: String) -> some View {
        let t = model.theme
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                topBar(railHex)
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar(railHex)
            }
            Color.clear.frame(width: rail)
        }
        .background(alignment: .trailing) {
            Color.clear.frame(width: rail)
                .surface(t, railHex, UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                                            bottomTrailingRadius: elbow, topTrailingRadius: elbow))
        }
        .background(alignment: .topTrailing) {
            if let arm {
                Color.clear
                    .frame(width: arm.length + rail / 2, height: FlyoutWindow.barHeight)
                    .surface(t, railHex)
                    .offset(x: arm.length, y: arm.y - FlyoutWindow.barHeight / 2)
            }
        }
    }

    private func topBar(_ railHex: String) -> some View {
        let t = model.theme
        return HStack(spacing: 4) {
            Color.clear.frame(width: 30).surface(t, t.hexValue("cap"), endCap)
            Text("TERMINAL")
                .font(lfont(14, 600)).tracking(1).lineLimit(1)
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .surface(t, railHex)
            Button(action: { onClose?() }) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    .frame(width: 30)
                    .frame(maxHeight: .infinity)
                    .surface(t, t.hexValue("cap"), endCap)
                    .contentShape(endCap)
            }
            .buttonStyle(PressDim())
            .help("Close (⌘W)")
        }
        .frame(height: bar)
    }

    private func bottomBar(_ railHex: String) -> some View {
        let t = model.theme
        return HStack(spacing: 4) {
            Text("zsh")
                .font(lfont(13, 600)).tracking(1).lineLimit(1)
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .surface(t, railHex)
            Color.clear.frame(width: 30).surface(t, t.hexValue("cap"), endCap)
        }
        .frame(height: bar)
    }

    private var endCap: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10, bottomTrailingRadius: 0, topTrailingRadius: 0)
    }
}
