import SwiftUI

// What the debrief display shows inside its frame: the TEAM block (the leader's column and the mission's
// flags) and the LOG block. The frame itself is DebriefShell; the words come from DebriefChrome.

/// The TEAM block: room for the top bar, the leader's column and the mission's column, then a rule.
struct DebriefTeamContent: View {
    let theme: Theme
    let mission: AwayMission
    @ObservedObject var debrief: DebriefModel
    let missions: MissionControl
    let viz: VizDriver
    let kind: DaxVisualizerKind
    @ObservedObject var state: CommsSidePanelState

    var body: some View {
        let t = theme
        VStack(alignment: .leading, spacing: 0) {
            // The top bar is drawn by the shell; this keeps its place.
            Color.clear.frame(height: LCARSSpec.bar)
            HStack(alignment: .top, spacing: DebriefFrame.columnGap) {
                leaderColumn(t).frame(width: DebriefFrame.leftColumn)
                DebriefMissionColumn(theme: t, mission: mission, missions: missions)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 8)
            LRule(theme: t).padding(.top, 12)
        }
        .padding(.leading, DebriefFrame.contentLeading)
        .padding(.trailing, DebriefFrame.contentTrailing)
        .padding(.bottom, 8)
        .foregroundColor(t("text"))
        .modifier(Halo())
    }

    private func leaderColumn(_ t: Theme) -> some View {
        let listening = debrief.state == .listening
        let first = mission.leader?.firstName ?? "LEADER"
        return VStack(alignment: .leading, spacing: 0) {
            Group {
                if state.onScreen {
                    DebriefVisualizer(kind: kind, driver: viz, theme: t, height: vizHeight)
                } else {
                    DaxVisualizer(kind: kind, frame: .still(VizMode(debrief.state)), theme: t, height: vizHeight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            Text(debrief.state.label)
                .font(lfont(13, 700)).tracking(0.78).lineLimit(1)
                .foregroundColor(Color(hex: debriefHex(debrief.state, t)))
                .padding(.top, 6)

            DebriefClock(mission: mission, first: first)
                .font(lfont(12)).tracking(0.96).lineLimit(1)
                .foregroundColor(t("labelHi"))
                .padding(.top, 2)

            if case .error(let msg) = debrief.state {
                Text(msg).font(lfont(12)).foregroundColor(t("alert")).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            } else if let note = debrief.note {
                Text(note).font(lfont(12)).foregroundColor(t("warn")).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }

            LGroup(theme: t, items: [
                LGroupItem(listening ? "SEND" : "TALK", role: listening ? "accent" : "pillNext",
                           enabled: listening || debrief.canTalk, alwaysLit: true) { debrief.toggle() },
                LGroupItem("HIDE", role: "railAgenda") { debrief.close() },
            ], height: 24, unlitRole: "railAgenda")
            .padding(.top, 8)
        }
    }

    private var vizHeight: CGFloat {
        switch kind {
        case .ring, .bloom: return 92
        case .mesh: return 72
        case .scope: return 64
        }
    }
}

/// "PRIYA · 14:05": the leader and how long the team has been out, ticking while it still is.
private struct DebriefClock: View {
    let mission: AwayMission
    let first: String

    var body: some View {
        if mission.finished == nil && mission.status.isLive {
            TimelineView(.periodic(from: mission.started, by: 1)) { context in
                Text(DebriefChrome.clock(first: first, seconds: context.date.timeIntervalSince(mission.started)))
            }
        } else {
            let end = mission.finished ?? Date()
            Text(DebriefChrome.clock(first: first, seconds: end.timeIntervalSince(mission.started)))
        }
    }
}

/// The mission's column: its title, a summary line, its status, a waiting question, and the flags to check.
private struct DebriefMissionColumn: View {
    let theme: Theme
    let mission: AwayMission
    let missions: MissionControl

    var body: some View {
        let t = theme
        let m = mission
        let flags = m.result?.assumptions ?? []
        let summary = DebriefChrome.summaryText(summary: m.result?.summary, fallback: m.description)
        let links = DebriefChrome.linkCount(m.result?.links.count ?? 0)
        VStack(alignment: .leading, spacing: 0) {
            Text(m.title.uppercased())
                .font(lfont(21)).tracking(0.42).foregroundColor(t("accent"))
                .fixedSize(horizontal: false, vertical: true)

            if !summary.isEmpty {
                HStack(spacing: 4) {
                    Text(summary).lineLimit(1).truncationMode(.tail)
                    if let links { Text(links).lineLimit(1).fixedSize() }
                }
                .font(lfont(12)).tracking(0.96).foregroundColor(t("labelHi"))
                .padding(.top, 4)
            }

            status(t).padding(.top, 6)
            question(t)

            HStack(spacing: 10) {
                Text(DebriefChrome.toCheck(cleared: flags.count - m.flagsLeft, total: flags.count))
                    .font(lfont(12)).tracking(0.96).lineLimit(1)
                Capsule(style: .continuous).fill(t("pillAllDay")).frame(height: 4)
            }
            .padding(.top, 4)

            if flags.isEmpty {
                Text("NO FLAGS TO CHECK")
                    .font(lfont(13)).tracking(0.8).foregroundColor(t("dim"))
                    .padding(.top, 6)
            } else {
                let checked = Set(m.checked)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(flags.enumerated()), id: \.offset) { i, flag in
                        flagRow(index: i, text: flag, cleared: checked.contains(i), t: t)
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    /// Working, faulted or stopped; nothing for a finished mission.
    @ViewBuilder
    private func status(_ t: Theme) -> some View {
        let m = mission
        let isChanging = missions.talking[m.id] == .changing || (m.status == .running && missions.talking[m.id] == nil)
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
    }

    @ViewBuilder
    private func question(_ t: Theme) -> some View {
        if let q = missions.questions[mission.id]?.first {
            VStack(alignment: .leading, spacing: 6) {
                Text(q.detail.map { "\(ToolLabel.name(q.toolName)) · \($0)" } ?? ToolLabel.name(q.toolName))
                    .font(lfont(13, 600)).tracking(0.4).foregroundColor(t("warn"))
                    .fixedSize(horizontal: false, vertical: true)
                    .help(q.fullDetail)
                HStack(spacing: 6) {
                    LPill(theme: t, label: "APPROVE", role: "warn") { missions.approve(id: mission.id) }
                    LPill(theme: t, label: "DENY", role: "pill") { missions.deny(id: mission.id) }
                    if let rule = AllowRules.rule(for: q) {
                        LPill(theme: t, label: "ALWAYS", role: "pillNext") { missions.alwaysAllow(id: mission.id) }
                            .help(rule)
                    }
                }
            }
            .padding(.bottom, 6)
        }
    }

    /// An indicator light, lit once cleared, and the flag in sentence case; cleared text drops to labelHi.
    private func flagRow(index: Int, text: String, cleared: Bool, t: Theme) -> some View {
        Button {
            missions.toggleCheck(id: mission.id, index: index)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                LIndicator(theme: t, lit: cleared, size: 12)
                    .padding(.top, 5)
                Text(text)
                    .font(lfont(15)).tracking(0.15)
                    .foregroundColor(t(cleared ? "labelHi" : "text"))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
    }
}

/// The LOG block: the debrief so far, then room for the bottom bar.
struct DebriefLogContent: View {
    let theme: Theme
    let lines: [DebriefLine]
    let liveReply: String
    let leaderFirst: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DebriefLog(theme: theme, lines: lines, liveReply: liveReply, leaderFirst: leaderFirst)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 3)
                .padding(.bottom, 10)
            // The bottom bar is drawn by the shell; this keeps its place.
            Color.clear.frame(height: LCARSSpec.bar)
        }
        .padding(.leading, DebriefFrame.contentLeading)
        .padding(.trailing, DebriefFrame.contentTrailing)
        .foregroundColor(theme("text"))
        .modifier(Halo())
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
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(items, id: \.id) { item in
                            row(item.line, t).id(item.id)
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

    /// YOU in labelHi, the leader in accent, 48 wide like COMMS's log; the line itself in sentence case.
    private func row(_ line: DebriefLine, _ t: Theme) -> some View {
        let isJosh = line.speaker == .josh
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(isJosh ? "YOU" : leaderFirst)
                .font(lfont(12, 700)).tracking(0.96).lineLimit(1)
                .foregroundColor(t(isJosh ? "labelHi" : "accent"))
                .frame(width: DebriefFrame.whoWidth, alignment: .leading)
            Text(LogText.attributed(line.text))
                .font(lfont(15)).tracking(0.15)
                .foregroundColor(t(isJosh ? "labelHi" : "text"))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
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
