import SwiftUI

/// Theme role for the debrief display's rail and state badge.
func debriefHex(_ state: DebriefState, _ t: Theme) -> String {
    switch state {
    case .standby: return t.hexValue("railCore")
    case .listening: return t.hexValue("accent")
    case .transcribing, .working: return t.hexValue("pillNext")
    case .speaking: return t.hexValue("info")
    case .error: return t.hexValue("alert")
    }
}

struct DebriefDisplayRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var comms: CommsModel
    @ObservedObject var debrief: DebriefModel
    @ObservedObject var state: CommsSidePanelState
    @ObservedObject var sidePanelState: CommsSidePanelState
    let missions: MissionControl
    let viz: VizDriver
    var layer = GlassLayer.inline

    var body: some View {
        let t = model.theme
        let cfg = model.cfg
        GeometryReader { geo in
            let s = state.scale
            let totalW = geo.size.width / s
            let totalH = geo.size.height / s
            let activeID = debrief.openID ?? debrief.displayedID

            if let m = missions.missions.first(where: { $0.id == activeID }) {
                if state.slotManaged {
                    let margin = Reveal.margin
                    let connLen: CGFloat = {
                        switch state.connector {
                        case .full(let len): return len / max(s, 0.01)
                        case .stubAndCap: return TodoArm.detachedCapLength
                        }
                    }()
                    let rightPad: CGFloat = state.connector == .stubAndCap ? margin : 0
                    let panelW = max(0, totalW - margin - connLen - rightPad)
                    let panelH = max(0, totalH - 2 * margin)
                    let anchor = state.connectorAnchorY ?? panelH / 2
                    DebriefPanel(theme: t, cfg: cfg, mission: m, debrief: debrief, missions: missions,
                                 viz: viz, kind: comms.config.visualizer, state: state,
                                 panelWidth: panelW, connector: connLen,
                                 connectorStyle: state.connector, anchorY: anchor)
                        .frame(width: panelW + connLen, height: panelH, alignment: .topLeading)
                        .offset(x: margin, y: margin)
                        .frame(width: totalW, height: totalH, alignment: .topLeading)
                        .scaleEffect(s, anchor: .topLeading)
                } else {
                    let connector = min(DebriefMetrics.connector, totalW)
                    let panelW = max(0, totalW - connector)
                    DebriefPanel(theme: t, cfg: cfg, mission: m, debrief: debrief, missions: missions,
                                 viz: viz, kind: comms.config.visualizer, state: state,
                                 panelWidth: panelW, connector: connector,
                                 connectorStyle: .full(length: connector * s),
                                 anchorY: sidePanelState.missionCardCenters[m.id])
                        .frame(width: totalW, height: totalH, alignment: .topLeading)
                        .scaleEffect(s, anchor: .topLeading)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }
}

/// The TEAM and LOG blocks placed by DebriefStackLayout, the frame drawn around them by DebriefShell, and the
/// whole grown out of the bridge by DebriefReveal.
private struct DebriefPanel: View {
    let theme: Theme
    let cfg: AppConfig
    let mission: AwayMission
    @ObservedObject var debrief: DebriefModel
    let missions: MissionControl
    let viz: VizDriver
    let kind: DaxVisualizerKind
    @ObservedObject var state: CommsSidePanelState
    let panelWidth: CGFloat
    let connector: CGFloat
    var connectorStyle: PopoutConnector = .full(length: LCARSSpec.bridgeGap)
    let anchorY: CGFloat?
    @Environment(\.glassLayer) private var layer

    var body: some View {
        let t = theme
        let inset = PanelBackdrop.inset(cfg)
        let hidden = layer == .underlay
        let leader = mission.leader?.name
        let first = (mission.leader?.firstName ?? "LEADER").uppercased()
        let text = DebriefShellText(missionID: mission.id,
                                    topBar: DebriefChrome.topBar(id: mission.id, leader: leader),
                                    bottomBar: DebriefChrome.bottomBar(id: mission.id, leader: leader),
                                    logCode: DebriefChrome.logCode(lines: mission.debrief.count))

        DebriefStackLayout(panelWidth: panelWidth, inset: inset, anchorY: anchorY) {
            DebriefTeamContent(theme: t, mission: mission, debrief: debrief, missions: missions,
                               viz: viz, kind: kind, state: state)
                .opacity(hidden ? 0 : 1)
                .anchorPreference(key: DebriefBlocksKey.self, value: .bounds) { DebriefBlocks(team: $0) }
            DebriefLogContent(theme: t, lines: mission.debrief, liveReply: debrief.liveReply, leaderFirst: first)
                .opacity(hidden ? 0 : 1)
                .anchorPreference(key: DebriefBlocksKey.self, value: .bounds) { DebriefBlocks(log: $0) }
        }
        .backgroundPreferenceValue(DebriefBlocksKey.self) { blocks in
            GeometryReader { proxy in
                if let team = blocks.team, let log = blocks.log {
                    DebriefShell(theme: t, cfg: cfg, team: proxy[team], log: proxy[log], anchorY: anchorY,
                                 windowRight: panelWidth + connector, inset: inset,
                                 teamHex: debriefHex(debrief.state, t), text: text,
                                 connectorStyle: connectorStyle, hidden: hidden) {
                        debrief.close()
                    }
                }
            }
        }
        .modifier(DebriefReveal(phase: state.phase, panelWidth: panelWidth, connector: connector,
                                anchorY: anchorY, detachedCap: connectorStyle == .stubAndCap))
    }
}

/// Where the TEAM and LOG blocks landed, for the shell drawn behind them.
private struct DebriefBlocks {
    var team: Anchor<CGRect>? = nil
    var log: Anchor<CGRect>? = nil
}

private struct DebriefBlocksKey: PreferenceKey {
    static let defaultValue = DebriefBlocks()

    static func reduce(value: inout DebriefBlocks, nextValue: () -> DebriefBlocks) {
        let next = nextValue()
        value.team = next.team ?? value.team
        value.log = next.log ?? value.log
    }
}

/// Stacks TEAM over LOG, 5 apart like rail panels, sized and placed by DebriefFrame.place so the card's bridge
/// meets the TEAM panel.
private struct DebriefStackLayout: Layout {
    let panelWidth: CGFloat
    let inset: CGFloat
    let anchorY: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else {
            for v in subviews { v.place(at: .zero, proposal: .zero) }
            return
        }
        let w = max(0, panelWidth - 2 * inset)
        let teamH = subviews[0].sizeThatFits(ProposedViewSize(width: w, height: nil)).height
        let logWanted = subviews[1].sizeThatFits(ProposedViewSize(width: w, height: nil)).height
        let p = DebriefFrame.place(teamHeight: teamH, logWanted: logWanted, anchorY: anchorY,
                                   bounds: bounds.height, inset: inset)
        let origin = CGPoint(x: bounds.minX + inset, y: bounds.minY + p.top + inset)
        subviews[0].place(at: origin, proposal: ProposedViewSize(width: w, height: teamH))
        subviews[1].place(at: CGPoint(x: origin.x, y: origin.y + teamH + LCARSSpec.panelGap),
                          proposal: ProposedViewSize(width: w, height: p.logHeight))
    }
}

/// Extends the bridge from the side panel, then grows the display out of it (and reverses on close). The
/// bridge meets the card's center, so the bar step is drawn there.
private struct DebriefReveal: ViewModifier {
    let phase: FlyoutPhase
    let panelWidth: CGFloat
    let connector: CGFloat
    let anchorY: CGFloat?
    var detachedCap = false

    func body(content: Content) -> some View {
        let m = Reveal.margin
        let barH = LCARSSpec.bridgeHeight
        let totalW = panelWidth + connector
        content.mask(alignment: .topLeading) {
            GeometryReader { g in
                let h = g.size.height
                let barY = anchorY ?? h / 2
                let open = phase == .open
                let rightPad = detachedCap ? m : 0
                Rectangle()
                    .frame(width: phase == .closed ? 0 : (open ? totalW + m + rightPad : connector + rightPad),
                           height: open ? h + 2 * m : barH + 2 * m)
                    .offset(x: phase == .closed ? totalW : (open ? -m : panelWidth),
                            y: open ? -m : barY - barH / 2 - m)
            }
        }
    }
}
