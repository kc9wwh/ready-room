import AppKit
import SwiftUI

// Dax's ops sub-panel: it pops out to the left of the COMMS side panel and shows what she'd otherwise read
// aloud - a dispatch receipt for away teams, the unified approval queue, and structured relays (telemetry,
// checklists, tagged lists, links). It never takes the keyboard; CommsController floats it while it matters.
// The frame is drawn like the side panel's, mirrored: rail on the right, elbows top-right and bottom-right.

/// Theme role for a payload's tone.
func daxPanelHex(_ tone: DaxPanelTone, _ t: Theme) -> String {
    switch tone {
    case .normal: return t.hexValue("text")
    case .accent: return t.hexValue("accent")
    case .info: return t.hexValue("info")
    case .warn: return t.hexValue("warn")
    case .alert: return t.hexValue("alert")
    case .dim: return t.hexValue("dim")
    }
}

/// A compact LCARS telemetry chip: a mission and its status, a leader, a count.
struct DaxChip: View {
    let theme: Theme
    let text: String
    let hex: String

    var body: some View {
        Text(text)
            .font(lfont(12, 600)).tracking(0.8).lineLimit(1).fixedSize()
            .padding(.horizontal, 8).frame(height: 18)
            .surface(theme, hex, Capsule(), solid: true)
    }
}

struct DaxPanelRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var daxPanel: DaxPanelModel
    @ObservedObject var missions: MissionControl
    @ObservedObject var state: CommsSidePanelState
    @ObservedObject var sidePanelState: CommsSidePanelState
    var onApproveDax: () -> Void = {}
    var onDenyDax: () -> Void = {}
    var onApproveMission: (String) -> Void = { _ in }
    var onDenyMission: (String) -> Void = { _ in }
    var onCancelMission: (String) -> Void = { _ in }
    var onOpenDebrief: (String) -> Void = { _ in }
    var layer = GlassLayer.inline

    var body: some View {
        let cfg = model.cfg
        GeometryReader { geo in
            let s = state.scale
            let totalW = geo.size.width / s
            let totalH = geo.size.height / s
            let connector = min(DaxPanelMetrics.connector, totalW)
            let panelW = max(0, totalW - connector)
            let inset = PanelBackdrop.inset(cfg)
            let anchorY = dispatchAnchor ?? sidePanelState.opsAnchorY
            DaxPanelAnchorLayout(anchorY: anchorY) {
                DaxPanelPopout(model: model, daxPanel: daxPanel, missions: missions, state: state,
                               onApproveDax: onApproveDax, onDenyDax: onDenyDax,
                               onApproveMission: onApproveMission, onDenyMission: onDenyMission,
                               onCancelMission: onCancelMission, onOpenDebrief: onOpenDebrief,
                               panelWidth: panelW, connector: connector,
                               anchorY: anchorY, boundsHeight: totalH, inset: inset)
            }
            .frame(width: totalW, height: totalH, alignment: .topLeading)
            .scaleEffect(s, anchor: .topLeading)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }

    /// A dispatch receipt grows off its away mission's card, as the debrief display does; anything else
    /// anchors at the VOICE seam.
    private var dispatchAnchor: CGFloat? {
        guard let payload = daxPanel.payload, payload.kind == .dispatch,
              let id = payload.missionIDs.first else { return nil }
        return sidePanelState.missionCardCenters[id]
    }
}

/// The LCARS frame and its stacked sections, anchored around the VOICE seam.
private struct DaxPanelPopout: View {
    @ObservedObject var model: Model
    @ObservedObject var daxPanel: DaxPanelModel
    @ObservedObject var missions: MissionControl
    @ObservedObject var state: CommsSidePanelState
    let onApproveDax: () -> Void
    let onDenyDax: () -> Void
    let onApproveMission: (String) -> Void
    let onDenyMission: (String) -> Void
    let onCancelMission: (String) -> Void
    let onOpenDebrief: (String) -> Void
    let panelWidth: CGFloat
    let connector: CGFloat
    let anchorY: CGFloat?
    let boundsHeight: CGFloat
    let inset: CGFloat
    @Environment(\.glassLayer) private var layer

    var body: some View {
        let t = model.theme
        let cfg = model.cfg
        let rail = CGFloat(cfg.railWidth)
        let approvals = daxPanel.pendingApprovals
        let payload = daxPanel.payload
        let headHex = approvals.isEmpty ? t.hexValue("railTop") : t.hexValue("warn")
        let kind: DaxPanelKind = approvals.isEmpty ? (payload?.kind ?? .status) : .approval

        DaxPanelBoxLayout(panelWidth: panelWidth, connector: connector, anchorY: anchorY,
                          boundsHeight: boundsHeight, inset: inset) {
            Color.clear
                .background {
                    PanelBackdrop(cfg: cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40, railOnRight: true)
                }
            connectorArm(t, hex: headHex)
            connectorArm(t, hex: t.hexValue("railAtmos"))
            DaxPanelHeaderSection(theme: t, rail: rail, hex: headHex, kind: kind, payload: payload,
                                  approvals: approvals, missions: missions, pinned: daxPanel.pinned,
                                  onPin: { daxPanel.pinned.toggle() }, onHide: { daxPanel.close() })
                .opacity(contentOpacity)
            if let approval = approvals.first {
                DaxPanelApprovalsSection(theme: t, rail: rail, approval: approval, count: approvals.count,
                                         onApprove: { decide(approval, allow: true) },
                                         onDeny: { decide(approval, allow: false) })
                    .opacity(contentOpacity)
            }
            if let payload, !payload.missionIDs.isEmpty {
                DaxPanelMissionsSection(theme: t, rail: rail, payload: payload, missions: missions,
                                        onCancel: onCancelMission, onOpenDebrief: onOpenDebrief)
                    .opacity(contentOpacity)
            }
            if let payload, hasInfo(payload) {
                DaxPanelBodySection(theme: t, rail: rail, payload: payload, daxPanel: daxPanel,
                                    onOpenDebrief: onOpenDebrief)
                    .opacity(contentOpacity)
            }
        }
        .modifier(DaxPanelGrow(phase: state.phase, connector: connector))
    }

    private var contentOpacity: Double { layer == .underlay ? 0 : 1 }

    private func connectorArm(_ t: Theme, hex: String) -> some View {
        Color.clear
            .surface(t, hex)
            .opacity(contentOpacity)
    }

    private func hasInfo(_ p: DaxPanelPayload) -> Bool {
        !p.fields.isEmpty || !p.checklist.isEmpty || !p.items.isEmpty || !p.links.isEmpty
    }

    private func decide(_ approval: PendingApprovalItem, allow: Bool) {
        switch approval.source {
        case .dax:
            if allow { onApproveDax() } else { onDenyDax() }
        case .mission(let id, _):
            if allow { onApproveMission(id) } else { onDenyMission(id) }
        }
    }
}

/// Centers the compact panel vertically around `anchorY`, clamped within the window height.
private struct DaxPanelAnchorLayout: Layout {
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

/// Stacks the populated sections from the top, places the backdrop underneath, and bridges the header's rail
/// to the side panel. Subviews: backdrop, top arm, bottom arm, then the header and any of approvals, team, info.
private struct DaxPanelBoxLayout: Layout {
    static let spacing: CGFloat = 4
    static let firstSection = 3

    let panelWidth: CGFloat
    let connector: CGFloat
    let anchorY: CGFloat?
    let boundsHeight: CGFloat
    let inset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count > Self.firstSection else { return CGSize(width: panelWidth + connector, height: 0) }
        let maxH = proposal.height ?? boundsHeight
        let heights = sectionHeights(subviews)
        let sum = heights.reduce(0, +) + Self.spacing * CGFloat(max(0, heights.count - 1))
        return CGSize(width: panelWidth + connector, height: min(maxH, 2 * inset + sum))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count > Self.firstSection else {
            for v in subviews { v.place(at: .zero, proposal: .zero) }
            return
        }
        let contentW = max(0, panelWidth - 2 * inset)
        var heights = sectionHeights(subviews)
        let maxContentH = max(0, bounds.height - 2 * inset)
        let gaps = Self.spacing * CGFloat(max(0, heights.count - 1))
        let over = heights.reduce(0, +) + gaps - maxContentH
        if over > 0, let last = heights.indices.last { heights[last] = max(0, heights[last] - over) }

        let placement = DebriefMetrics.connectorPlacement(
            anchorY: anchorY, topHeight: inset + (heights.first ?? 0), panelHeight: bounds.height,
            boundsHeight: boundsHeight, spacing: Self.spacing, elbow: LCARSMetrics.elbow + inset)
        let localBarY = placement.barY - placement.top
        let barH = DaxPanelMetrics.barHeight
        // Overlap into the rail so fractional scales never leave a 1 px seam.
        let overlap: CGFloat = 4
        let connectorX = bounds.minX + panelWidth - inset - overlap
        let connectorW = connector + inset + overlap
        let active = placement.useTopRail ? 1 : 2
        let inactive = placement.useTopRail ? 2 : 1

        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY),
                          proposal: ProposedViewSize(width: panelWidth, height: bounds.height))
        subviews[active].place(at: CGPoint(x: connectorX, y: bounds.minY + localBarY - barH / 2),
                               proposal: ProposedViewSize(width: connectorW, height: barH))
        subviews[inactive].place(at: .zero, proposal: .zero)
        var y = bounds.minY + inset
        for (i, h) in heights.enumerated() {
            subviews[Self.firstSection + i].place(at: CGPoint(x: bounds.minX + inset, y: y),
                                                 proposal: ProposedViewSize(width: contentW, height: h))
            y += h + Self.spacing
        }
    }

    private func sectionHeights(_ subviews: Subviews) -> [CGFloat] {
        let width = max(0, panelWidth - 2 * inset)
        return (Self.firstSection..<subviews.count).map {
            subviews[$0].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
    }
}

/// Paints the panel in from the side panel's edge: a bar's worth first, then the whole frame (and reverses on
/// close). Padded by `Reveal.margin` so the `Raised` shadow is never clipped.
private struct DaxPanelGrow: ViewModifier {
    let phase: FlyoutPhase
    let connector: CGFloat

    func body(content: Content) -> some View {
        let m = Reveal.margin
        content.mask(alignment: .topTrailing) {
            GeometryReader { g in
                let open = phase == .open
                let bar = min(connector, g.size.width)
                Rectangle()
                    .frame(width: phase == .closed ? 0 : (open ? g.size.width + m : bar + m),
                           height: g.size.height + 2 * m)
                    .frame(width: g.size.width, height: g.size.height, alignment: .topTrailing)
                    .offset(x: m, y: -m)
            }
        }
    }
}

// MARK: - Header

/// `OPS`: the category bar with PIN and HIDE, the headline, and telemetry chips.
struct DaxPanelHeaderSection: View {
    let theme: Theme
    let rail: CGFloat
    let hex: String
    let kind: DaxPanelKind
    let payload: DaxPanelPayload?
    let approvals: [PendingApprovalItem]
    let missions: MissionControl
    let pinned: Bool
    let onPin: () -> Void
    let onHide: () -> Void

    var body: some View {
        let t = theme
        RSection(theme: t, railWidth: rail, railHex: hex, code: "OPS", top: true,
                 barText: "DAX · \(kind.barTitle)",
                 barCaps: [RSectionCap(label: pinned ? "UNPIN" : "PIN") { onPin() },
                           RSectionCap(label: "HIDE ✕") { onHide() }]) {
            VStack(alignment: .leading, spacing: 8) {
                Text(headline)
                    .font(lfont(24, 600)).tracking(0.8).foregroundColor(t("accent"))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let subtitle = payload?.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(lfont(14)).tracking(0.6).foregroundColor(t("dim"))
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                chips(t)
            }
        }
    }

    private var headline: String {
        if let title = payload?.title, !title.isEmpty { return title.uppercased() }
        if !approvals.isEmpty {
            return "\(approvals.count) TOOL \(approvals.count == 1 ? "REQUEST" : "REQUESTS")"
        }
        return "OPS PANEL"
    }

    private var missionIDs: [String] {
        var ids = payload?.missionIDs ?? []
        for a in approvals {
            if case .mission(let id, _) = a.source, !ids.contains(id) { ids.append(id) }
        }
        return Array(ids.prefix(DaxPanelPayload.maxMissions))
    }

    @ViewBuilder
    private func chips(_ t: Theme) -> some View {
        if !missionIDs.isEmpty || leaderName != nil || !approvals.isEmpty {
            HStack(spacing: 6) {
                ForEach(missionIDs, id: \.self) { id in
                    DaxChip(theme: t, text: chipText(id), hex: t.hexValue("pillNext"))
                }
                if let leader = leaderName {
                    DaxChip(theme: t, text: leader.uppercased(), hex: t.hexValue("railCore"))
                }
                if !approvals.isEmpty {
                    DaxChip(theme: t, text: "\(approvals.count) APPR", hex: t.hexValue("warn"))
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func chipText(_ id: String) -> String {
        guard let status = missions.missions.first(where: { $0.id == id })?.status.code else { return id }
        return "\(id) · \(status)"
    }

    private var leaderName: String? {
        guard let id = missionIDs.first else { return nil }
        return missions.missions.first(where: { $0.id == id })?.leader?.firstName
    }
}

// MARK: - Approvals

/// `APPR`: the first pending tool request, its source, the whole command, and APPROVE / DENY.
struct DaxPanelApprovalsSection: View {
    let theme: Theme
    let rail: CGFloat
    let approval: PendingApprovalItem
    let count: Int
    let onApprove: () -> Void
    let onDeny: () -> Void

    var body: some View {
        let t = theme
        let q = approval.request
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("warn"), code: "APPR",
                 barText: count > 1 ? "1 OF \(count)" : "TOOL REQUEST") {
            VStack(alignment: .leading, spacing: 8) {
                titleRow(t, q)
                detailBox(t, q)
                HStack(spacing: 6) {
                    TodoPill(theme: t, label: "APPROVE", hex: t.hexValue("warn"), on: true) { onApprove() }
                    TodoPill(theme: t, label: "DENY", hex: t.hexValue("pill"), on: true) { onDeny() }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func titleRow(_ t: Theme, _ q: PermissionRequest) -> some View {
        HStack(spacing: 8) {
            DaxChip(theme: t, text: sourceLabel, hex: t.hexValue("cap"))
            DaxChip(theme: t, text: ToolLabel.name(q.toolName), hex: t.hexValue("warn"))
            Spacer(minLength: 0)
        }
    }

    /// The command itself, whole and on its own, then what Claude says it does.
    private func detailBox(_ t: Theme, _ q: PermissionRequest) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(detailLabel(q))
                .font(lfont(11, 600)).tracking(1).foregroundColor(t("dim"))
            ScrollView(.vertical) {
                Text(q.commandText)
                    .font(lfont(14)).foregroundColor(t("text"))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(height: detailHeight(q))
            .scrollIndicators(.never)
            if let why = q.input["description"]?.string, !why.isEmpty {
                Text(why)
                    .font(lfont(12)).foregroundColor(t("labelHi"))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func detailLabel(_ q: PermissionRequest) -> String {
        switch q.toolName {
        case "Bash": return "COMMAND"
        case "Write", "Edit", "MultiEdit", "NotebookEdit": return "FILE"
        case "WebFetch", "WebSearch": return "URL"
        default: return "REQUEST"
        }
    }

    private var sourceLabel: String {
        switch approval.source {
        case .dax: return "DAX"
        case .mission(let id, let leader): return leader.map { "\(id) · \($0.uppercased())" } ?? id
        }
    }

    /// The whole call gets a real box: a ScrollView asked for its ideal height can collapse to nothing,
    /// and the command is the important part. Two lines at least, six at most, scrolling beyond that.
    private func detailHeight(_ q: PermissionRequest) -> CGFloat {
        let charsPerLine = 54.0
        let lines = ceil(Double(q.commandText.count) / charsPerLine)
        return min(6, max(2, lines)) * 17 + 4
    }
}

// MARK: - Away team roster

/// `TEAM`: the missions a dispatch or brief is about, live or finished.
struct DaxPanelMissionsSection: View {
    let theme: Theme
    let rail: CGFloat
    let payload: DaxPanelPayload
    let missions: MissionControl
    let onCancel: (String) -> Void
    let onOpenDebrief: (String) -> Void

    var body: some View {
        let t = theme
        let n = payload.missionIDs.count
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("pillNext"), code: "TEAM",
                 barText: "\(n) MISSION\(n == 1 ? "" : "S")") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(payload.missionIDs, id: \.self) { id in
                    if let m = missions.missions.first(where: { $0.id == id }) {
                        missionRow(m, t)
                    } else {
                        Text("\(id) · CLOSED")
                            .font(lfont(14)).tracking(0.6).foregroundColor(t("dim"))
                    }
                }
            }
        }
    }

    private func missionRow(_ m: AwayMission, _ t: Theme) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            titleRow(m, t)
            if m.status.isLive { liveLine(m, t) } else { finishedLine(m, t) }
        }
    }

    private func titleRow(_ m: AwayMission, _ t: Theme) -> some View {
        HStack(spacing: 8) {
            Text(m.status.code)
                .font(lfont(12, 600)).tracking(1).lineLimit(1)
                .frame(width: 54, height: 20)
                .surface(t, awayHex(m.status, t),
                         UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10,
                                                bottomTrailingRadius: 4, topTrailingRadius: 4),
                         solid: true)
            Text(m.title)
                .font(lfont(15)).foregroundColor(t(m.status.isLive ? "text" : "dim"))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if m.status.isLive {
                TodoPill(theme: t, label: "CANCEL", hex: t.hexValue("pill"), on: true) { onCancel(m.id) }.fixedSize()
            } else {
                debriefPill(m, t)
            }
        }
    }

    private func liveLine(_ m: AwayMission, _ t: Theme) -> some View {
        HStack(spacing: 8) {
            Text(missions.activity[m.id] ?? "WORKING")
                .font(lfont(13)).tracking(0.6).foregroundColor(t("info")).lineLimit(1)
            WorkingSweep(color: t("info"), off: t("dim").opacity(0.28), segments: 10).frame(width: 72)
            if let leader = m.leader {
                Text(leader.firstName.uppercased())
                    .font(lfont(12, 600)).tracking(0.8).foregroundColor(t("labelHi")).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, MissionCard.codeWidth + MissionCard.gap)
    }

    private func finishedLine(_ m: AwayMission, _ t: Theme) -> some View {
        HStack(spacing: 6) {
            ForEach(Array((m.result?.links ?? []).prefix(2).enumerated()), id: \.offset) { _, link in
                TodoPill(theme: t, label: "\(link.shortLabel) ↗", hex: t.hexValue("info"), on: true) { open(link) }
                    .fixedSize()
                    .help("\(link.label): \(link.target)")
            }
            if (m.result?.links ?? []).isEmpty {
                TodoPill(theme: t, label: "OPEN ↗", hex: t.hexValue("info"), on: true) { openFolder(m) }.fixedSize()
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, MissionCard.codeWidth + MissionCard.gap)
    }

    private func debriefPill(_ m: AwayMission, _ t: Theme) -> some View {
        let urgent = m.flagsLeft > 0
        return TodoPill(theme: t, label: AwayMission.debriefLabel,
                        hex: urgent ? t.hexValue("alert") : t.hexValue("pillNext"), on: true) { onOpenDebrief(m.id) }
            .fixedSize()
            .help(urgent ? "\(m.flagsLeft) flag\(m.flagsLeft == 1 ? "" : "s") to check" : "Debrief this away team")
    }

    /// A URL opens in the browser; a path shows in Finder.
    private func open(_ link: MissionLink) {
        if link.target.hasPrefix("/") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: link.target)])
        } else if let url = URL(string: link.target), let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme) {
            NSWorkspace.shared.open(url)
        }
    }

    private func openFolder(_ m: AwayMission) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: m.folder)])
    }
}

// MARK: - Structured relay

/// `INFO`: telemetry fields, an interactive checklist, tagged items and action links, scrolling as one.
struct DaxPanelBodySection: View {
    let theme: Theme
    let rail: CGFloat
    let payload: DaxPanelPayload
    @ObservedObject var daxPanel: DaxPanelModel
    let onOpenDebrief: (String) -> Void

    var body: some View {
        let t = theme
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railAtmos"), code: "INFO", bottom: true,
                 barText: "READY ROOM") {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    if !payload.fields.isEmpty { fieldsGrid(t) }
                    if !payload.checklist.isEmpty { checklist(t) }
                    if !payload.items.isEmpty { taggedList(t) }
                    if !payload.links.isEmpty { linkStrip(t) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
    }

    private func fieldsGrid(_ t: Theme) -> some View {
        let rows = stride(from: 0, to: payload.fields.count, by: 2).map { start in
            (start, min(start + 1, payload.fields.count - 1))
        }
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, pair in
                HStack(alignment: .top, spacing: 12) {
                    fieldCell(payload.fields[pair.0], t)
                    if pair.1 != pair.0 {
                        fieldCell(payload.fields[pair.1], t)
                    } else {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func fieldCell(_ f: DaxPanelField, _ t: Theme) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(f.label.uppercased())
                .font(lfont(11, 600)).tracking(1).foregroundColor(t("dim")).lineLimit(1)
            Text(f.value)
                .font(lfont(17)).foregroundColor(Color(hex: daxPanelHex(f.tone, t)))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func checklist(_ t: Theme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(payload.checklist) { item in
                Button { daxPanel.toggleCheck(id: item.id) } label: {
                    HStack(alignment: .top, spacing: 8) {
                        tick(t, on: item.checked)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.text)
                                .font(lfont(15)).foregroundColor(t(item.checked ? "dim" : "text"))
                                .fixedSize(horizontal: false, vertical: true)
                            if let detail = item.detail {
                                Text(detail).font(lfont(12)).foregroundColor(t("dim"))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressDim())
            }
        }
    }

    /// The rounded-square LCARS tick from the debrief's flag rows.
    private func tick(_ t: Theme, on: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .stroke(t(on ? "info" : "labelHi"), lineWidth: 1.5)
                .frame(width: 14, height: 14)
            if on {
                RoundedRectangle(cornerRadius: 3).fill(t("info")).frame(width: 14, height: 14)
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(Color(hex: "#07080D"))
            }
        }
        .padding(.top, 2)
    }

    private func taggedList(_ t: Theme) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(payload.items) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let tag = item.tag, !tag.isEmpty {
                        Text(tag.uppercased())
                            .font(lfont(11, 600)).tracking(0.8).lineLimit(1)
                            .padding(.horizontal, 6).frame(height: 16)
                            .surface(t, daxPanelHex(item.tone, t), RoundedRectangle(cornerRadius: 3), solid: true)
                            .fixedSize()
                    }
                    Text(item.text)
                        .font(lfont(14)).foregroundColor(t("text"))
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func linkStrip(_ t: Theme) -> some View {
        let rows = stride(from: 0, to: payload.links.count, by: 3).map { start in
            Array(payload.links[start..<min(start + 3, payload.links.count)])
        }
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, link in
                        TodoPill(theme: t, label: link.label.uppercased(), hex: t.hexValue("pillNext"), on: true) { open(link) }
                            .fixedSize()
                            .help(link.target)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// A URL opens in the browser; a path shows in Finder; `mission:<ID>` hands off to the debrief display.
    private func open(_ link: DaxPanelLink) {
        let target = link.target
        if target.hasPrefix("mission:") {
            onOpenDebrief(String(target.dropFirst("mission:".count)))
        } else if target.hasPrefix("/") || target.hasPrefix("~") {
            let path = (target as NSString).expandingTildeInPath
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else if let url = URL(string: target), let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme) {
            NSWorkspace.shared.open(url)
        }
    }
}
