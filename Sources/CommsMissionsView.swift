import AppKit
import SwiftUI

// The side panel's MISSIONS section, one card per away mission with the newest at the bottom, and its SYS section,
// which closes the main frame with the bottom elbow and the stardate bar.

/// Each status's chip color.
func awayHex(_ status: AwayStatus, _ t: Theme) -> String { t.hexValue(awayRole(status)) }

struct CommsMissionsSection: View {
    let theme: Theme
    @ObservedObject var missions: MissionControl
    @ObservedObject var debrief: DebriefModel
    let rail: CGFloat
    var missionLogsFlashing = false
    var missionLogsConnector: PopoutConnector? = nil
    var debriefFlashing = false
    var debriefConnector: PopoutConnector? = nil
    var onMissionLogs: () -> Void = {}
    var onOpenMissionLog: (String) -> Void = { _ in }
    @Environment(\.glassLayer) private var glassLayer

    var body: some View {
        let t = theme
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("cap"), code: "MISSIONS",
                 railCode: CommsSidePanelChrome.railCode(9, count: missions.missions.count)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(missions.headerLabel)
                        .font(lfont(12)).tracking(0.96).foregroundColor(t("labelHi")).lineLimit(1)
                    Spacer(minLength: 4)
                    LPill(theme: t, label: "MISSION LOGS", role: missionLogsFlashing ? "alert" : "pillNext", height: 22) { onMissionLogs() }
                        .fixedSize()
                        .help("Browse past mission debriefs")
                        .background(GeometryReader { geo in
                            Color.clear.preference(
                                key: MissionLogsAnchorKey.self,
                                value: glassLayer == .underlay
                                    ? nil : geo.frame(in: .named(CommsSidePanelRoot.space)).midY)
                        })
                }
                .background(alignment: .leading) {
                    if missionLogsConnector == .stubAndCap {
                        LSegmentShape(first: true, last: false, radius: LCARSSpec.bridgeHeight / 2)
                            .fill(t("railAtmos"))
                            .frame(width: 14, height: LCARSSpec.bridgeHeight)
                            .offset(x: -4)
                    }
                }
                MissionRowsLayout(spacing: 10) {
                    ForEach(missions.missions) { m in
                        MissionCard(theme: t, mission: m, activity: missions.activity[m.id], question: missions.questions[m.id]?.first,
                                    isDebriefOpen: debrief.openID == m.id,
                                    debriefFlashing: debriefFlashing, debriefConnector: debriefConnector,
                                    missions: missions, debrief: debrief,
                                    onOpenMissionLog: onOpenMissionLog)
                            .layoutValue(key: CardRank.self, value: m.keepRank)
                    }
                }
            }
        }
    }
}

/// One away mission in three rows: its status pill, title and age (or CLEAR once finished); its description in
/// sentence case; and what it's doing, asking, or handing back.
struct MissionCard: View {
    let theme: Theme
    let mission: AwayMission
    let activity: String?
    let question: PermissionRequest?
    let isDebriefOpen: Bool
    var debriefFlashing = false
    var debriefConnector: PopoutConnector? = nil
    let missions: MissionControl
    let debrief: DebriefModel
    let onOpenMissionLog: (String) -> Void

    static let codeWidth: CGFloat = 56
    static let gap: CGFloat = 8
    static let blinkPeriod = 0.6
    static let rowHeight: CGFloat = 22

    var body: some View {
        let t = theme
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Self.gap) {
                chip(t)
                Text(mission.title.uppercased())
                    .font(lfont(14)).tracking(0.7).foregroundColor(t(titleRole)).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                corner(t)
            }
            .frame(height: 20)
            // What was asked, or once it's done, what came back.
            Text(mission.secondLine)
                .font(lfont(13)).foregroundColor(t("labelHi")).lineLimit(1).truncationMode(.tail)
                .help(mission.secondLine)
                .padding(.leading, Self.codeWidth + Self.gap)
            detail(t)
                .frame(height: Self.rowHeight)
                .padding(.leading, Self.codeWidth + Self.gap)
        }
        .contentShape(Rectangle())
        .background(alignment: .leading) { bridge(t) }
        .background(GeometryReader { g in
            Color.clear.preference(
                key: MissionCardCenters.self,
                value: g.size.height > 0 ? [mission.id: g.frame(in: .named(CommsSidePanelRoot.space)).midY] : [:]
            )
        })
        .onTapGesture { missions.acknowledge(id: mission.id) }
    }

    private var titleRole: String {
        isDebriefOpen ? "accent" : mission.status.isLive ? "text" : "labelHi"
    }

    /// The stub of the 14-pt bridge to the open debrief, from the card's left edge.
    @ViewBuilder
    private func bridge(_ t: Theme) -> some View {
        if isDebriefOpen {
            if debriefConnector == .stubAndCap {
                LSegmentShape(first: true, last: false, radius: LCARSSpec.bridgeHeight / 2)
                    .fill(t("accent"))
                    .frame(width: 14, height: LCARSSpec.bridgeHeight)
                    .offset(x: -4)
            } else {
                Rectangle().fill(t("accent"))
                    .frame(width: 10, height: LCARSSpec.bridgeHeight)
                    .offset(x: -8)
            }
        }
    }

    // MARK: Row 1

    private var blinks: Bool { mission.wantsJosh }

    private func chip(_ t: Theme) -> some View {
        let label = LPill(theme: t, label: mission.status.code, role: awayRole(mission.status),
                          height: 20, width: Self.codeWidth)
        return Group {
            if blinks {
                TimelineView(.periodic(from: .now, by: Self.blinkPeriod)) { ctx in
                    label.opacity(Int(ctx.date.timeIntervalSinceReferenceDate / Self.blinkPeriod) % 2 == 0 ? 1 : 0.35)
                }
            } else {
                label
            }
        }
    }

    /// The age while it's live, CLEAR once it's finished.
    @ViewBuilder
    private func corner(_ t: Theme) -> some View {
        if mission.status.isLive {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                Text(age(ctx.date)).font(lfont(12)).tracking(0.8).foregroundColor(t("labelHi")).fixedSize()
            }
        } else {
            LPill(theme: t, label: "CLEAR", role: "pill", lit: false) {
                missions.close(id: mission.id)
            }
            .fixedSize()
            .help("Close this card. Its folder stays.")
        }
    }

    private func age(_ now: Date) -> String {
        if mission.status == .queued { return "—" }
        return CommsSidePanelChrome.missionAge(minutes: Int(now.timeIntervalSince(mission.started) / 60))
    }

    // MARK: Row 3

    @ViewBuilder
    private func detail(_ t: Theme) -> some View {
        switch mission.status {
        case .queued:
            line("WAITING FOR A FREE BAY", t("labelHi"))
        case .running:
            HStack(spacing: 8) {
                line(activity ?? "WORKING", t("info"))
                WorkingSweep(color: t("info"), off: t("pillAllDay"), segments: 6).frame(width: 63)
            }
        case .waiting:
            waiting(t)
        case .done:
            results(t)
        case .fault:
            HStack(spacing: 6) {
                line((mission.error ?? "FAULT").uppercased(), t("alert")).help(mission.error ?? "")
                resume(t)
                debriefPill(t)
            }
        case .ended, .interrupted:
            HStack(spacing: 6) {
                line(mission.status == .ended ? "CANCELLED" : "INTERRUPTED BY A RESTART", t("labelHi"))
                resume(t)
                debriefPill(t)
            }
        }
    }

    /// "WRITE · globex.yml", then APPROVE and DENY as one group.
    private func waiting(_ t: Theme) -> some View {
        let ask = CommsSidePanelChrome.waitLine(tool: question?.toolName ?? "A tool", detail: question?.detail)
        let rule = question.flatMap { AllowRules.rule(for: $0) }
        return HStack(spacing: 6) {
            // Cut in the middle, so the end of a command shows; the whole call is in the tooltip.
            (Text(ask.detail == nil ? ask.tool : "\(ask.tool) · ") + Text(ask.detail ?? ""))
                .font(lfont(12)).tracking(0.6).foregroundColor(t("warn"))
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                .help(question?.fullDetail ?? "")
            if let rule {
                LPill(theme: t, label: "ALWAYS", role: "pillNext", height: Self.rowHeight) {
                    missions.alwaysAllow(id: mission.id)
                }
                .fixedSize()
                .help(rule)
            }
            LGroup(theme: t, items: [
                LGroupItem("APPROVE", role: "warn", alwaysLit: true) { missions.approve(id: mission.id) },
                LGroupItem("DENY", role: "railAgenda", alwaysLit: true) { missions.deny(id: mission.id) },
            ], height: Self.rowHeight)
            .fixedSize()
        }
    }

    /// The links as one group, each its label's first word, and the DEBRIEF pill pinned right. When the links
    /// don't all fit, the last ones go; a label is never cut.
    @ViewBuilder
    private func results(_ t: Theme) -> some View {
        let links = mission.result?.links ?? []
        if links.isEmpty {
            HStack(spacing: 6) {
                line("FINISHED", t("labelHi"))
                debriefPill(t)
            }
        } else {
            HStack(spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    ForEach(Array(stride(from: links.count, through: 1, by: -1)), id: \.self) { n in
                        linkGroup(t, Array(links.prefix(n)))
                    }
                }
                Spacer(minLength: 0)
                debriefPill(t)
            }
        }
    }

    private func linkGroup(_ t: Theme, _ links: [MissionLink]) -> some View {
        let labels = CommsSidePanelChrome.linkLabels(links)
        return LGroup(theme: t, items: links.indices.map { i in
            LGroupItem(labels[i], role: "info", alwaysLit: true) { open(links[i]) }
        }, height: Self.rowHeight)
        .fixedSize()
        .help(links.map { "\($0.label): \($0.target)" }.joined(separator: "\n"))
    }

    private func debriefPill(_ t: Theme) -> some View {
        let urgent = mission.flagsLeft > 0
        let flashing = debriefFlashing && (debrief.lastRequestedID == mission.id || debrief.lastRequestedID == nil)
        let role = (urgent || flashing) ? "alert" : isDebriefOpen ? "accent" : "pill"
        return LPill(theme: t, label: AwayMission.debriefLabel, role: role,
                     lit: urgent || flashing || isDebriefOpen, height: Self.rowHeight) {
            if isDebriefOpen {
                missions.acknowledge(id: mission.id)
                debrief.close()
            } else {
                debrief.open(id: mission.id)
            }
        }
        .fixedSize()
        .help(urgent ? "\(mission.flagsLeft) flag\(mission.flagsLeft == 1 ? "" : "s") to check" : "Debrief this away team")
    }

    private func resume(_ t: Theme) -> some View {
        LPill(theme: t, label: "RESUME", role: "pillNext", height: Self.rowHeight) { missions.resume(id: mission.id) }.fixedSize()
    }

    private func line(_ text: String, _ color: Color) -> some View {
        Text(text.uppercased()).font(lfont(12)).tracking(0.8).foregroundColor(color).lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A markdown file opens in the mission log reader; any other path shows in Finder, and a URL in the browser.
    private func open(_ link: MissionLink) {
        missions.acknowledge(id: mission.id)
        if let path = link.markdownPath {
            onOpenMissionLog(path)
        } else if link.target.hasPrefix("/") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: link.target)])
        } else if case .web = LinkTarget(link.target) {
            LinkOpener.open(link.target)
        }
    }
}

/// Rows stacked top to bottom. When they don't all fit, it keeps the highest-ranked rows (`CardRank`), newest
/// first within a rank, and hides the rest, so a card that wants Josh never falls off.
struct MissionRowsLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let heights = rowHeights(subviews, width: width)
        let shown = CardFit.shown(heights: heights, ranks: subviews.map { $0[CardRank.self] }, in: proposal.height ?? .infinity,
                                  spacing: spacing)
        let kept = heights.indices.filter { shown[$0] }.map { heights[$0] }
        return CGSize(width: width, height: kept.reduce(0, +) + spacing * CGFloat(max(0, kept.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = rowHeights(subviews, width: bounds.width)
        let shown = CardFit.shown(heights: heights, ranks: subviews.map { $0[CardRank.self] }, in: bounds.height, spacing: spacing)
        var y = bounds.minY
        for (i, row) in subviews.enumerated() {
            guard shown[i] else {
                row.place(at: CGPoint(x: bounds.minX, y: bounds.minY - 10_000), proposal: .zero)
                continue
            }
            row.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: heights[i]))
            y += heights[i] + spacing
        }
    }

    private func rowHeights(_ subviews: Subviews, width: CGFloat) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }
}

/// A row's `AwayMission.keepRank`, for `MissionRowsLayout`.
struct CardRank: LayoutValueKey {
    static let defaultValue = 0
}

/// The voice service and the hotkey, closing the main frame with the bottom elbow and the stardate bar.
struct CommsSysSection: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    let stardate: String
    let rail: CGFloat
    var railCode = "11-0001"

    var body: some View {
        let t = theme
        let offline = comms.standbyNote == CommsModel.offlineNote
        let lines = CommsSidePanelChrome.sysLines(offline: offline, hint: comms.hotkeyHint)
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railAgenda"), code: "SYS", railCode: railCode,
                 bottom: true, segments: CommsSidePanelChrome.bottomBar(name: comms.config.name, stardate: stardate)) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    Text(line)
                        .font(lfont(12)).tracking(0.96)
                        .foregroundColor(t(offline && i == 0 ? "warn" : "labelHi"))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
