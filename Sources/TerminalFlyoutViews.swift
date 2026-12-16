import SwiftUI

/// The terminal pane's SwiftUI content: an R2 frame on a 40 right rail whose panels are the shell tabs,
/// a right-facing bridge to the QUICK pill, and the active tab's terminal inside.
struct TerminalFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var state: TerminalFlyoutState
    @ObservedObject var tabs: TerminalTabsModel
    var layer = GlassLayer.content

    var body: some View {
        GeometryReader { g in
            let s = state.scale
            let r = state.panelRect
            let inset = PanelBackdrop.inset(model.cfg)
            let viewport = TerminalGeometry.viewportRect(in: r, rail: TerminalRailLayout.rail, inset: inset, scale: s)
            let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: TerminalMetrics.connector,
                              targetY: state.targetY.map { ($0 - r.minY) / s },
                              stacked: state.stackedWithSlack)
            ZStack(alignment: .topLeading) {
                Color.clear
                ZStack(alignment: .topLeading) {
                    TerminalPanelFrame(model: model, tabs: tabs, onClose: { tabs.closePane() }, arm: arm,
                                       contentShown: state.phase == .open, pinned: state.pinned,
                                       onTogglePin: { state.pinned.toggle() }) {
                        EmptyView()
                    }
                    .flyoutScaled(size: r.size, scale: s)
                    if layer != .underlay, let active = tabs.activeTab {
                        TerminalView(session: active.session, bracketedPaste: active.session.screen.bracketedPaste,
                                     overGlass: model.cfg.glass.on, onClose: { tabs.closeActive() },
                                     onNewTab: { tabs.openTab() },
                                     onSelectTab: { tabs.select(numbered: $0) },
                                     onCycleTab: { tabs.cycle($0) })
                            .id(active.id)
                            .frame(width: viewport.width, height: viewport.height)
                            .offset(x: viewport.minX - r.minX, y: viewport.minY - r.minY)
                            .opacity(state.phase == .open ? 1 : 0)
                            .animation(.easeIn(duration: 0.1).delay(state.phase == .open ? 0.2 : 0),
                                       value: state.phase == .open)
                    }
                }
                .frame(width: r.width, height: r.height, alignment: .topLeading)
                .modifier(TerminalGrow(phase: state.phase, rect: r, windowSize: g.size,
                                       anchorY: state.anchorY, scale: s, targetY: state.targetY))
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
    /// Where the QUICK pill's midpoint sits in the window, when displaced below `anchorY`.
    var targetY: CGFloat? = nil

    private var revealPhase: TerminalRevealPhase {
        switch phase {
        case .closed: return .closed
        case .bar: return .bar
        case .open: return .open
        }
    }

    func body(content: Content) -> some View {
        let geometry = TerminalGeometry.leftGrow(panelRect: rect, windowSize: windowSize, anchorY: anchorY,
                                                 scale: scale, margin: Reveal.margin * scale, phase: revealPhase,
                                                 targetY: targetY)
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
