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
    let missions: MissionControl
    let viz: VizDriver

    var body: some View {
        let t = model.theme
        GeometryReader { geo in
            let s = state.scale
            DebriefDisplay(theme: t, debrief: debrief, missions: missions, viz: viz,
                           kind: comms.config.visualizer, state: state)
                .foregroundColor(t("text"))
                .frame(width: geo.size.width / s, height: geo.size.height / s, alignment: .topLeading)
                .scaleEffect(s, anchor: .topLeading)
        }
        .environment(\.colorScheme, .dark)
    }
}

/// The LCARS away-team debrief display, flush against the side panel's left edge: top-aligned and as tall as
/// its content, up to the side panel's height.
struct DebriefDisplay: View {
    let theme: Theme
    @ObservedObject var debrief: DebriefModel
    @ObservedObject var missions: MissionControl
    let viz: VizDriver
    let kind: DaxVisualizerKind
    @ObservedObject var state: CommsSidePanelState

    var body: some View {
        let t = theme
        let rail = CommsSidePanelMetrics.rail
        if let m = missions.missions.first(where: { $0.id == debrief.openID }) {
            let leaderName = m.leader?.name ?? "Away Team"
            let firstName = m.leader?.firstName ?? "LEADER"
            DebriefStack {
                RSection(theme: t, railWidth: rail, railHex: debriefHex(debrief.state, t), code: m.id, top: true,
                         barText: "AWAY TEAM \(m.id) · \(leaderName.uppercased())",
                         barCaps: [RSectionCap(label: "HIDE ✕") { debrief.close() }]) {
                    topContent(m, t)
                }
                .modifier(SidePanelReveal(section: 0, revealed: state.revealed))

                RSection(theme: t, railWidth: rail, railHex: t.hexValue("railAtmos"), code: "LOG", bottom: true,
                         barText: leaderName.uppercased()) {
                    DebriefLog(theme: t, lines: m.debrief, liveReply: debrief.liveReply, leaderFirst: firstName.uppercased())
                }
                .modifier(SidePanelReveal(section: 1, revealed: state.revealed))
            }
        }
    }

    private func topContent(_ m: AwayMission, _ t: Theme) -> some View {
        HStack(alignment: .top, spacing: 14) {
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
                    .strikethrough(ticked, color: t("dim"))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
    }
}

/// Top section at its natural height, LOG below it up to the remaining height of the window.
private struct DebriefStack: Layout {
    static let spacing: CGFloat = 4
    static let minLogHeight: CGFloat = 92

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let w = bounds.width
        let topH = subviews[0].sizeThatFits(ProposedViewSize(width: w, height: nil)).height
        let availLog = max(0, bounds.height - topH - Self.spacing)
        let wantedLog = subviews[1].sizeThatFits(ProposedViewSize(width: w, height: nil)).height
        let logH = min(availLog, max(Self.minLogHeight, wantedLog))
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), proposal: ProposedViewSize(width: w, height: topH))
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + topH + Self.spacing),
                          proposal: ProposedViewSize(width: w, height: logH))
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
