import AppKit
import SwiftUI

// The side panel's MISSIONS section, one card per away mission with the newest at the bottom, and its SYS section,
// which closes the panel with the bottom elbow and the stardate bar.

/// Each status's chip color.
func awayHex(_ status: AwayStatus, _ t: Theme) -> String {
    switch status {
    case .running: return t.hexValue("pillNext")
    case .waiting: return t.hexValue("warn")
    case .done, .ended: return t.hexValue("dim")
    case .fault: return t.hexValue("alert")
    case .queued, .interrupted: return t.hexValue("labelHi")
    }
}

struct CommsMissionsSection: View {
    let theme: Theme
    @ObservedObject var missions: MissionControl
    @ObservedObject var debrief: DebriefModel
    let rail: CGFloat
    var onMissionLogs: () -> Void = {}
    @Environment(\.glassLayer) private var glassLayer

    var body: some View {
        let t = theme
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railCore"), code: "MISSIONS") {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(missions.headerLabel)
                        .font(lfont(12, 600)).tracking(1).foregroundColor(t("labelHi")).lineLimit(1)
                    Spacer(minLength: 4)
                    TodoPill(theme: t, label: "MISSION LOGS", hex: t.hexValue("pillNext"), on: true) { onMissionLogs() }
                        .fixedSize()
                        .help("Browse past mission debriefs")
                        .background(GeometryReader { geo in
                            Color.clear.preference(
                                key: MissionLogsAnchorKey.self,
                                value: glassLayer == .underlay
                                    ? nil : geo.frame(in: .named(CommsSidePanelRoot.space)).midY)
                        })
                }
                MissionRowsLayout(spacing: 8) {
                    ForEach(missions.missions) { m in
                        MissionCard(theme: t, mission: m, activity: missions.activity[m.id], question: missions.questions[m.id]?.first,
                                    isDebriefOpen: debrief.openID == m.id, missions: missions, debrief: debrief)
                            .layoutValue(key: CardRank.self, value: m.keepRank)
                    }
                }
            }
        }
    }
}

/// One away mission in three rows: its chip, title and age (or × once finished); its description; and what it's
/// doing, asking, or handing back.
struct MissionCard: View {
    let theme: Theme
    let mission: AwayMission
    let activity: String?
    let question: PermissionRequest?
    let isDebriefOpen: Bool
    let missions: MissionControl
    let debrief: DebriefModel

    static let codeWidth: CGFloat = 54
    static let gap: CGFloat = 8
    static let blinkPeriod = 0.6

    var body: some View {
        let t = theme
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Self.gap) {
                chip(t)
                Text(mission.title)
                    .font(lfont(15)).foregroundColor(t(mission.status.isLive ? "text" : "dim")).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                corner(t)
            }
            // What was asked, or once it's done, what came back.
            Text(mission.secondLine)
                .font(lfont(13)).foregroundColor(t(mission.status == .done ? "labelHi" : "dim")).lineLimit(1).truncationMode(.tail)
                .help(mission.secondLine)
                .padding(.leading, Self.codeWidth + Self.gap)
            detail(t)
                .padding(.leading, Self.codeWidth + Self.gap)
        }
        .contentShape(Rectangle())
        .background(GeometryReader { g in
            Color.clear.preference(
                key: MissionCardCenters.self,
                value: g.size.height > 0 ? [mission.id: g.frame(in: .named(CommsSidePanelRoot.space)).midY] : [:]
            )
        })
        .onTapGesture { missions.acknowledge(id: mission.id) }
    }

    // MARK: Row 1

    private var blinks: Bool { mission.wantsJosh }

    private func chip(_ t: Theme) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10, bottomTrailingRadius: 4, topTrailingRadius: 4)
        let label = Text(mission.status.code)
            .font(lfont(12, 600)).tracking(1).lineLimit(1)
            .frame(width: Self.codeWidth, height: 20)
            .surface(t, awayHex(mission.status, t), shape, solid: true)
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

    /// The age while it's live, × once it's finished.
    @ViewBuilder
    private func corner(_ t: Theme) -> some View {
        if mission.status.isLive {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                Text(age(ctx.date)).font(lfont(13)).tracking(0.8).foregroundColor(t("dim")).fixedSize()
            }
        } else {
            Button {
                missions.close(id: mission.id)
            } label: {
                Text("×").font(lfont(17, 600)).foregroundColor(t("dim")).frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(PressDim())
            .help("Close this card. Its folder stays.")
        }
    }

    private func age(_ now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(mission.started) / 60))
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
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
                WorkingSweep(color: t("info"), off: t("dim").opacity(0.28), segments: 8).frame(width: 64)
            }
        case .waiting:
            HStack(spacing: 6) {
                // In its own case and cut in the middle, so the end of a path shows; the whole call is in the tooltip.
                Text(question.map { q in q.detail.map { "\(ToolLabel.name(q.toolName)) · \($0)" } ?? ToolLabel.name(q.toolName) } ?? "A TOOL")
                    .font(lfont(13)).tracking(0.4).foregroundColor(t("warn"))
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    .help(question?.fullDetail ?? "")
                TodoPill(theme: t, label: "APPROVE", hex: t.hexValue("warn"), on: true) { missions.approve(id: mission.id) }.fixedSize()
                TodoPill(theme: t, label: "DENY", hex: t.hexValue("pill"), on: true) { missions.deny(id: mission.id) }.fixedSize()
            }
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
                line(mission.status == .ended ? "CANCELLED" : "INTERRUPTED BY A RESTART", t("dim"))
                resume(t)
                debriefPill(t)
            }
        }
    }

    /// Link pills, each its label's first word, and the DEBRIEF pill. When they don't fit, the arrows go; a label is
    /// never cut.
    @ViewBuilder
    private func results(_ t: Theme) -> some View {
        let links = mission.result?.links ?? []
        if links.isEmpty {
            HStack(spacing: 6) {
                line("FINISHED", t("dim"))
                debriefPill(t)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                resultRow(t, links: links, arrows: true)
                resultRow(t, links: links, arrows: false)
            }
        }
    }

    private func resultRow(_ t: Theme, links: [MissionLink], arrows: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                TodoPill(theme: t, label: arrows ? "\(link.shortLabel) ↗" : link.shortLabel, hex: t.hexValue("info"), on: true) { open(link) }
                    .fixedSize()
                    .help("\(link.label): \(link.target)")
            }
            debriefPill(t)
            Spacer(minLength: 0)
        }
    }

    private func debriefPill(_ t: Theme) -> some View {
        let urgent = mission.flagsLeft > 0
        return TodoPill(theme: t, label: AwayMission.debriefLabel,
                        hex: urgent ? t.hexValue("alert") : (isDebriefOpen ? t.hexValue("pill") : nil),
                        on: urgent || isDebriefOpen) {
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
        TodoPill(theme: t, label: "RESUME", hex: t.hexValue("pillNext"), on: true) { missions.resume(id: mission.id) }.fixedSize()
    }

    private func line(_ text: String, _ color: Color) -> some View {
        Text(text).font(lfont(13)).tracking(0.8).foregroundColor(color).lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A URL opens in the browser; a path shows in Finder.
    private func open(_ link: MissionLink) {
        missions.acknowledge(id: mission.id)
        if link.target.hasPrefix("/") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: link.target)])
        } else if let url = URL(string: link.target), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            NSWorkspace.shared.open(url)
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

/// mlx-audio online or offline, closing the panel with the bottom elbow and the stardate bar.
struct CommsSysSection: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    let stardate: String
    let rail: CGFloat

    var body: some View {
        let t = theme
        let offline = comms.standbyNote == CommsModel.offlineNote
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railAgenda"), code: "SYS", bottom: true, barText: stardate) {
            Text(offline ? "MLX-AUDIO OFFLINE · voicemode service start mlx-audio" : "MLX-AUDIO ONLINE")
                .font(lfont(13)).tracking(1).foregroundColor(t(offline ? "warn" : "dim"))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
