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

/// The terminal panel's frame, built the way the debrief display is: shared `RSection` bars and rail,
/// LCARS elbows and glass backdrop, with the black display mounted flush between the top bar and the
/// bottom section.
struct TerminalPanelFrame<Content: View>: View {
    @ObservedObject var model: Model
    var onClose: (() -> Void)? = nil
    var arm: TodoArm? = nil
    var contentShown = true
    @ViewBuilder let content: Content

    @Environment(\.glassLayer) private var layer

    var body: some View {
        let t = model.theme
        let rail = CGFloat(model.cfg.railWidth)
        let topHex = t.hexValue("railCore")
        let logHex = t.hexValue("railAtmos")
        if layer == .underlay {
            Color.clear.background { backdrop }
        } else {
            ZStack(alignment: .topLeading) {
                Color.clear.background { backdrop }
                // Atmosphere behind the sections, as in the debrief display, cut to the frame's outline so
                // nothing square shows past the rail elbows or the bars' end caps.
                Color.clear.surface(t, logHex)
                    .clipShape(outline)
                // The display: black flush from the top bar down to the bottom section, clear to the rail.
                Color.black
                    .padding(.top, TerminalMetrics.frameBarHeight)
                    .padding(.bottom, TerminalMetrics.sectionSpacing + TerminalMetrics.bottomSectionHeight)
                    .padding(.trailing, rail)
                    .opacity(contentShown ? 1 : 0)
                    .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
                VStack(spacing: TerminalMetrics.sectionSpacing) {
                    RSection(theme: t, railWidth: rail, railHex: topHex, code: "TUI", top: true,
                             barText: "TERMINAL",
                             barCaps: [RSectionCap(label: "HIDE ✕") { onClose?() }]) {
                        content
                            .opacity(contentShown ? 1 : 0)
                            .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
                    }
                    .frame(maxHeight: .infinity)
                    RSection(theme: t, railWidth: rail, railHex: logHex, code: "ZSH", bottom: true) {
                        Color.clear
                    }
                    .frame(height: TerminalMetrics.bottomSectionHeight)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .background(alignment: .topTrailing) {
                if let arm {
                    // The bar joining the panel to COMMS, drawn as an arm of the rail.
                    Color.clear
                        .frame(width: arm.length + rail / 2, height: FlyoutWindow.barHeight)
                        .surface(t, topHex)
                        .offset(x: arm.length, y: arm.y - FlyoutWindow.barHeight / 2)
                }
            }
            .background(Rectangle().fill(clickCatcher))
            .foregroundColor(t("text"))
        }
    }

    private var backdrop: some View {
        PanelBackdrop(cfg: model.cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40, railOnRight: true)
    }

    /// The frame's outline: end-cap radii on the left, rail elbows on the right.
    private var outline: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: LCARSMetrics.capRadius, bottomLeadingRadius: LCARSMetrics.capRadius,
                               bottomTrailingRadius: LCARSMetrics.elbow, topTrailingRadius: LCARSMetrics.elbow)
    }
}
