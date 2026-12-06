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
            let connector = min(DebriefMetrics.connector, totalW)
            let panelW = max(0, totalW - connector)
            let activeID = debrief.openID ?? debrief.displayedID

            if let m = missions.missions.first(where: { $0.id == activeID }) {
                let anchorY = sidePanelState.missionCardCenters[m.id]
                DebriefAnchorLayout(anchorY: anchorY) {
                    DebriefPopout(theme: t, cfg: cfg, mission: m, debrief: debrief, missions: missions,
                                  viz: viz, kind: comms.config.visualizer, state: state,
                                  rail: CGFloat(cfg.railWidth), panelWidth: panelW, connector: connector,
                                  anchorY: anchorY, boundsHeight: totalH)
                }
                .frame(width: totalW, height: totalH, alignment: .topLeading)
                .scaleEffect(s, anchor: .topLeading)
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }
}

/// Positions the debrief pop-out vertically around `anchorY`, clipped by `DebriefGrow` from the connector bar.
private struct DebriefPopout: View {
    let theme: Theme
    let cfg: AppConfig
    let mission: AwayMission
    @ObservedObject var debrief: DebriefModel
    let missions: MissionControl
    let viz: VizDriver
    let kind: DaxVisualizerKind
    @ObservedObject var state: CommsSidePanelState
    let rail: CGFloat
    let panelWidth: CGFloat
    let connector: CGFloat
    let anchorY: CGFloat?
    let boundsHeight: CGFloat
    @Environment(\.glassLayer) private var layer

    var body: some View {
        let t = theme
        let inset = PanelBackdrop.inset(cfg)
        let topHex = debriefHex(debrief.state, t)
        let logHex = t.hexValue("railAtmos")
        let leaderName = mission.leader?.name ?? "Away Team"
        let firstName = mission.leader?.firstName ?? "LEADER"
        let sections = DebriefSections(theme: t, debrief: debrief, missions: missions, viz: viz, kind: kind, state: state)

        DebriefBoxLayout(panelWidth: panelWidth, connector: connector, anchorY: anchorY,
                         boundsHeight: boundsHeight, inset: inset) {
            Color.clear
                .background {
                    PanelBackdrop(cfg: cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40, railOnRight: true)
                }

            Color.clear
                .surface(t, topHex)
                .opacity(layer == .underlay ? 0 : 1)

            Color.clear
                .surface(t, logHex)
                .opacity(layer == .underlay ? 0 : 1)

            RSection(theme: t, railWidth: rail, railHex: topHex, code: mission.id, top: true,
                     barText: "AWAY TEAM \(mission.id) · \(leaderName.uppercased())",
                     barCaps: [RSectionCap(label: "HIDE ✕") { debrief.close() }]) {
                sections.topContent(mission)
            }
            .foregroundColor(t("text"))
            .opacity(layer == .underlay ? 0 : 1)

            RSection(theme: t, railWidth: rail, railHex: logHex, code: "LOG", bottom: true,
                     barText: leaderName.uppercased()) {
                DebriefLog(theme: t, lines: mission.debrief, liveReply: debrief.liveReply, leaderFirst: firstName.uppercased())
            }
            .foregroundColor(t("text"))
            .opacity(layer == .underlay ? 0 : 1)
        }
        .modifier(DebriefGrow(phase: state.phase, panelWidth: panelWidth, connector: connector,
                              anchorY: anchorY, boundsHeight: boundsHeight, inset: inset))
    }
}

/// Top-section and right/left column contents for `DebriefPopout` and existing previews.
struct DebriefSections {
    let theme: Theme
    @ObservedObject var debrief: DebriefModel
    let missions: MissionControl
    let viz: VizDriver
    let kind: DaxVisualizerKind
    @ObservedObject var state: CommsSidePanelState

    func topContent(_ m: AwayMission) -> some View {
        let t = theme
        return HStack(alignment: .top, spacing: 14) {
            leftColumn(t)
                .frame(width: 136)
            rightColumn(m, t)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func leftColumn(_ t: Theme) -> some View {
        let listening = debrief.state == .listening
        return VStack(alignment: .leading, spacing: 8) {
            Group {
                if state.onScreen {
                    DebriefVisualizer(kind: kind, driver: viz, theme: t, height: vizHeight)
                } else {
                    DaxVisualizer(kind: kind, frame: .still(VizMode(debrief.state)), theme: t, height: vizHeight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            Text(debrief.state.label)
                .font(lfont(13, 600)).tracking(1).lineLimit(1)
                .foregroundColor(debrief.state == .standby ? t("dim") : Color(hex: debriefHex(debrief.state, t)))

            if case .error(let msg) = debrief.state {
                Text(msg).font(lfont(12)).foregroundColor(t("alert")).fixedSize(horizontal: false, vertical: true)
            } else if let note = debrief.note {
                Text(note).font(lfont(12)).foregroundColor(t("warn")).fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                TodoPill(theme: t, label: listening ? "SEND" : "TALK",
                         hex: t.hexValue(listening ? "accent" : "pillNext"), on: true,
                         enabled: listening || debrief.canTalk) {
                    debrief.toggle()
                }
                TodoPill(theme: t, label: "HIDE", on: false) {
                    debrief.close()
                }
            }
        }
    }

    private var vizHeight: CGFloat {
        switch kind {
        case .ring, .bloom: return 82
        case .mesh: return 72
        case .scope: return 64
        }
    }

    private func rightColumn(_ m: AwayMission, _ t: Theme) -> some View {
        let assumptions = m.result?.assumptions ?? []
        let checked = Set(m.checked)
        let isChanging = missions.talking[m.id] == .changing || (m.status == .running && missions.talking[m.id] == nil)
        return VStack(alignment: .leading, spacing: 8) {
            Text(m.title.uppercased())
                .font(lfont(16, 600)).tracking(0.8).foregroundColor(t("accent"))
                .fixedSize(horizontal: false, vertical: true)

            if isChanging {
                HStack(spacing: 8) {
                    Text(missions.activity[m.id] ?? "WORKING")
                        .font(lfont(13, 600)).tracking(0.8).foregroundColor(t("info")).lineLimit(1).truncationMode(.tail)
                    WorkingSweep(color: t("info"), off: t("dim").opacity(0.28), segments: 10).frame(width: 72)
                }
            } else if m.status == .fault {
                Text((m.error ?? "FAULT").uppercased())
                    .font(lfont(13)).tracking(0.6).foregroundColor(t("alert"))
                    .fixedSize(horizontal: false, vertical: true)
            } else if m.status == .ended || m.status == .interrupted {
                Text(m.status == .ended ? "CANCELLED" : "INTERRUPTED BY A RESTART")
                    .font(lfont(13)).tracking(0.6).foregroundColor(t("dim"))
            }

            if let q = missions.questions[m.id]?.first {
                VStack(alignment: .leading, spacing: 6) {
                    Text(q.detail.map { "\(ToolLabel.name(q.toolName)) · \($0)" } ?? ToolLabel.name(q.toolName))
                        .font(lfont(13, 600)).tracking(0.4).foregroundColor(t("warn"))
                        .fixedSize(horizontal: false, vertical: true)
                        .help(q.fullDetail)
                    HStack(spacing: 6) {
                        TodoPill(theme: t, label: "APPROVE", hex: t.hexValue("warn"), on: true) { missions.approve(id: m.id) }
                        TodoPill(theme: t, label: "DENY", hex: t.hexValue("pill"), on: true) { missions.deny(id: m.id) }
                    }
                }
            }

            Text("TO CHECK")
                .font(lfont(12, 600)).tracking(1).foregroundColor(t("labelHi"))

            if assumptions.isEmpty {
                Text("NO FLAGS TO CHECK")
                    .font(lfont(13)).tracking(0.8).foregroundColor(t("dim"))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(assumptions.enumerated()), id: \.offset) { idx, flag in
                        flagRow(index: idx, text: flag, ticked: checked.contains(idx), missionID: m.id, t: t)
                    }
                }
            }
        }
    }

    private func flagRow(index: Int, text: String, ticked: Bool, missionID: String, t: Theme) -> some View {
        Button {
            missions.toggleCheck(id: missionID, index: index)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(t(ticked ? "info" : "labelHi"), lineWidth: 1.5)
                        .frame(width: 14, height: 14)
                    if ticked {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(t("info"))
                            .frame(width: 14, height: 14)
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(Color(hex: "#07080D"))
                    }
                }
                .padding(.top, 2)

                Text(text)
                    .font(lfont(15))
                    .foregroundColor(t(ticked ? "dim" : "text"))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
    }
}

/// Centers a measured `DebriefPopout` vertically around `anchorY`, clamped within the window height.
private struct DebriefAnchorLayout: Layout {
    let anchorY: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first, subviews.count == 1 else {
            for v in subviews { v.place(at: .zero, proposal: .zero) }
            return
        }
        let size = child.sizeThatFits(ProposedViewSize(width: bounds.width, height: bounds.height))
        let top = anchorY.map { DebriefMetrics.panelTop(anchorY: $0, height: size.height, in: bounds.height) } ?? 0
        child.place(at: CGPoint(x: bounds.minX, y: bounds.minY + top),
                    proposal: ProposedViewSize(width: size.width, height: size.height))
    }
}

/// Stacks the top and LOG sections, places the backdrop underneath them, and bridges the matching rail to the side panel.
private struct DebriefBoxLayout: Layout {
    static let spacing: CGFloat = 4
    static let minLogHeight: CGFloat = 92

    let panelWidth: CGFloat
    let connector: CGFloat
    let anchorY: CGFloat?
    let boundsHeight: CGFloat
    let inset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 5 else { return CGSize(width: panelWidth + connector, height: 0) }
        let maxH = proposal.height ?? boundsHeight
        let contentW = max(0, panelWidth - 2 * inset)
        let availContentH = max(0, maxH - 2 * inset)
        let topH = subviews[3].sizeThatFits(ProposedViewSize(width: contentW, height: nil)).height
        let availLog = max(0, availContentH - topH - Self.spacing)
        let wantedLog = subviews[4].sizeThatFits(ProposedViewSize(width: contentW, height: nil)).height
        let logH = min(availLog, max(Self.minLogHeight, wantedLog))
        return CGSize(width: panelWidth + connector, height: min(maxH, 2 * inset + topH + Self.spacing + logH))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 5 else {
            for v in subviews { v.place(at: .zero, proposal: .zero) }
            return
        }
        let contentW = max(0, panelWidth - 2 * inset)
        let availContentH = max(0, bounds.height - 2 * inset)
        let topH = subviews[3].sizeThatFits(ProposedViewSize(width: contentW, height: nil)).height
        let availLog = max(0, availContentH - topH - Self.spacing)
        let wantedLog = subviews[4].sizeThatFits(ProposedViewSize(width: contentW, height: nil)).height
        let logH = min(availLog, max(Self.minLogHeight, wantedLog))
        let panelHeight = bounds.height

        let placement = DebriefMetrics.connectorPlacement(
            anchorY: anchorY, topHeight: inset + topH, panelHeight: panelHeight,
            boundsHeight: boundsHeight, spacing: Self.spacing, elbow: LCARSMetrics.elbow + inset
        )
        let localBarY = placement.barY - placement.top
        let barH = DebriefMetrics.barHeight
        // Overlap into the rail so fractional scales never leave a 1px seam.
        let overlap: CGFloat = 4
        let connectorX = bounds.minX + panelWidth - inset - overlap
        let connectorW = connector + inset + overlap
        let active = placement.useTopRail ? 1 : 2
        let inactive = placement.useTopRail ? 2 : 1
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY),
                          proposal: ProposedViewSize(width: panelWidth, height: panelHeight))
        subviews[active].place(at: CGPoint(x: connectorX, y: bounds.minY + localBarY - barH / 2),
                               proposal: ProposedViewSize(width: connectorW, height: barH))
        subviews[inactive].place(at: .zero, proposal: .zero)
        subviews[3].place(at: CGPoint(x: bounds.minX + inset, y: bounds.minY + inset),
                          proposal: ProposedViewSize(width: contentW, height: topH))
        subviews[4].place(at: CGPoint(x: bounds.minX + inset, y: bounds.minY + inset + topH + Self.spacing),
                          proposal: ProposedViewSize(width: contentW, height: logH))
    }
}

/// Extends the connector bar from the side panel, then expands the debrief pop-out from it (and reverses on close).
private struct DebriefGrow: ViewModifier {
    let phase: FlyoutPhase
    let panelWidth: CGFloat
    let connector: CGFloat
    let anchorY: CGFloat?
    let boundsHeight: CGFloat
    let inset: CGFloat

    func body(content: Content) -> some View {
        let m = Reveal.margin
        let barH = DebriefMetrics.barHeight
        let totalW = panelWidth + connector
        content.mask(alignment: .topLeading) {
            GeometryReader { g in
                let h = g.size.height
                let top = anchorY.map { DebriefMetrics.panelTop(anchorY: $0, height: h, in: boundsHeight) } ?? 0
                let edgeInset = min(LCARSMetrics.elbow + inset, h / 2)
                let rawLocal = (anchorY ?? (top + h / 2)) - top
                let localBarY = min(max(rawLocal, edgeInset), h - edgeInset)
                let open = phase == .open
                Rectangle()
                    .frame(width: phase == .closed ? 0 : (open ? totalW + m : connector),
                           height: open ? h + 2 * m : barH + 2 * m)
                    .offset(x: phase == .closed ? totalW : (open ? -m : panelWidth),
                            y: open ? -m : localBarY - barH / 2 - m)
            }
        }
    }
}

private struct DebriefLog: View {
    let theme: Theme
    let lines: [DebriefLine]
    let liveReply: String
    let leaderFirst: String

    private var entries: [(id: Int, line: DebriefLine)] {
        var out = lines.enumerated().map { ($0.offset, $0.element) }
        if !liveReply.isEmpty {
            out.append((out.count, DebriefLine(speaker: .leader, text: liveReply)))
        }
        return out
    }

    var body: some View {
        let t = theme
        let items = entries
        if items.isEmpty {
            Text("NO TRANSMISSIONS · CLICK TALK OR HOLD HOTKEY")
                .font(lfont(13)).tracking(0.8).foregroundColor(t("dim"))
                .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(items, id: \.id) { item in
                            let isJosh = item.line.speaker == .josh
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(isJosh ? "YOU" : leaderFirst)
                                    .font(lfont(12, 600)).tracking(1)
                                    .foregroundColor(t(isJosh ? "dim" : "accent"))
                                    .frame(width: 60, alignment: .leading)
                                Text(LogText.attributed(item.line.text))
                                    .font(lfont(15))
                                    .foregroundColor(t(isJosh ? "labelHi" : "text"))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .id(item.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .defaultScrollAnchor(.bottom)
                .tint(t("info"))
                .onChange(of: items.last.map { "\($0.id)·\($0.line.text.count)" }) { _, _ in
                    if let last = items.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
        }
    }
}

private struct DebriefVisualizer: View {
    let kind: DaxVisualizerKind
    @ObservedObject var driver: VizDriver
    let theme: Theme
    let height: CGFloat

    var body: some View {
        DaxVisualizer(kind: kind, frame: driver.frame, theme: theme, height: height)
    }
}
