import AppKit
import SwiftUI

// Dax's ops sub-panel: it pops out to the left of the COMMS side panel and shows what she'd otherwise read
// aloud - a dispatch receipt for away teams, the unified approval queue, and structured relays (telemetry,
// checklists, tagged lists, links). It never takes the keyboard; CommsController floats it while it matters.
// The frame is drawn like the side panel's, mirrored: rail on the right, elbows top-right and bottom-right.

/// Theme role for a payload's tone.
func daxPanelRole(_ tone: DaxPanelTone) -> String {
    switch tone {
    case .normal: return "text"
    case .accent: return "accent"
    case .info: return "info"
    case .warn: return "warn"
    case .alert: return "alert"
    case .dim: return "dim"
    }
}

func daxPanelHex(_ tone: DaxPanelTone, _ t: Theme) -> String { t.hexValue(daxPanelRole(tone)) }

/// A compact LCARS telemetry chip: a mission and its status, a leader, a count.
struct DaxChip: View {
    let theme: Theme
    let text: String
    let role: String

    var body: some View {
        LPill(theme: theme, label: text, role: role)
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
    var onAlwaysAllowDax: () -> Void = {}
    var onApproveMission: (String) -> Void = { _ in }
    var onDenyMission: (String) -> Void = { _ in }
    var onAlwaysAllowMission: (String) -> Void = { _ in }
    var onCancelMission: (String) -> Void = { _ in }
    var onOpenDebrief: (String) -> Void = { _ in }
    var onOpenMissionLog: (String) -> Void = { _ in }
    var layer = GlassLayer.inline

    var body: some View {
        let cfg = model.cfg
        GeometryReader { geo in
            let s = state.scale
            let totalW = geo.size.width / s
            let totalH = geo.size.height / s
            let inset = PanelBackdrop.inset(cfg)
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
                DaxPanelAnchorLayout(anchorY: anchor) {
                    DaxPanelPopout(model: model, daxPanel: daxPanel, missions: missions, state: state,
                                   onApproveDax: onApproveDax, onDenyDax: onDenyDax,
                                   onAlwaysAllowDax: onAlwaysAllowDax,
                                   onApproveMission: onApproveMission, onDenyMission: onDenyMission,
                                   onAlwaysAllowMission: onAlwaysAllowMission,
                                   onCancelMission: onCancelMission, onOpenDebrief: onOpenDebrief,
                                   onOpenMissionLog: onOpenMissionLog,
                                   panelWidth: panelW, connector: connLen,
                                   connectorStyle: state.connector, slotManaged: true,
                                   anchorY: anchor, boundsHeight: panelH, inset: inset)
                }
                .frame(width: panelW + connLen, height: panelH, alignment: .topLeading)
                .offset(x: margin, y: margin)
                .frame(width: totalW, height: totalH, alignment: .topLeading)
                .scaleEffect(s, anchor: .topLeading)
            } else {
                let connector = min(DaxPanelMetrics.connector, totalW)
                let panelW = max(0, totalW - connector)
                let anchorY = dispatchAnchor ?? sidePanelState.opsAnchorY
                DaxPanelAnchorLayout(anchorY: anchorY) {
                    DaxPanelPopout(model: model, daxPanel: daxPanel, missions: missions, state: state,
                                   onApproveDax: onApproveDax, onDenyDax: onDenyDax,
                                   onAlwaysAllowDax: onAlwaysAllowDax,
                                   onApproveMission: onApproveMission, onDenyMission: onDenyMission,
                                   onAlwaysAllowMission: onAlwaysAllowMission,
                                   onCancelMission: onCancelMission, onOpenDebrief: onOpenDebrief,
                                   onOpenMissionLog: onOpenMissionLog,
                                   panelWidth: panelW, connector: connector,
                                   anchorY: anchorY, boundsHeight: totalH, inset: inset)
                }
                .frame(width: totalW, height: totalH, alignment: .topLeading)
                .scaleEffect(s, anchor: .topLeading)
            }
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
    let onAlwaysAllowDax: () -> Void
    let onApproveMission: (String) -> Void
    let onDenyMission: (String) -> Void
    let onAlwaysAllowMission: (String) -> Void
    let onCancelMission: (String) -> Void
    let onOpenDebrief: (String) -> Void
    let onOpenMissionLog: (String) -> Void
    let panelWidth: CGFloat
    let connector: CGFloat
    var connectorStyle: PopoutConnector = .full(length: DaxPanelMetrics.connector)
    var slotManaged = false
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
        let hasTeam = !(payload?.missionIDs.isEmpty ?? true)
        let hasBody = payload.map(hasInfo) ?? false
        // The last section closes the frame with the bottom elbow and the bar.
        let footer = [LBarSegment(CommsSidePanelChrome.opsBottomBar(approvals: approvals.count,
                                                                    teams: payload?.missionIDs.count ?? 0), role: "railAtmos")]

        DaxPanelBoxLayout(panelWidth: panelWidth, connector: connector, anchorY: anchorY,
                          boundsHeight: boundsHeight, inset: inset) {
            Color.clear
                .background {
                    PanelBackdrop(cfg: cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40, railOnRight: true)
                }
                .background(RoundedRectangle(cornerRadius: LCARSMetrics.elbow).fill(clickCatcher))
            connectorArm(t, hex: headHex)
            connectorArm(t, hex: t.hexValue("railAtmos"))
            DaxPanelHeaderSection(theme: t, rail: rail, hex: headHex, kind: kind, payload: payload,
                                  approvals: approvals, missions: missions, pinned: daxPanel.pinned,
                                  footer: approvals.isEmpty && !hasTeam && !hasBody ? footer : nil,
                                  onPin: { daxPanel.pinned.toggle() }, onHide: { daxPanel.close() })
                .opacity(contentOpacity)
            if let approval = approvals.first {
                DaxPanelApprovalsSection(theme: t, rail: rail, approval: approval, count: approvals.count,
                                         footer: !hasTeam && !hasBody ? footer : nil,
                                         onApprove: { decide(approval, allow: true) },
                                         onDeny: { decide(approval, allow: false) },
                                         onAlwaysAllow: { decideAlways(approval) })
                    .opacity(contentOpacity)
            }
            if let payload, hasTeam {
                DaxPanelMissionsSection(theme: t, rail: rail, payload: payload, missions: missions,
                                        footer: hasBody ? nil : footer,
                                        onCancel: onCancelMission, onOpenDebrief: onOpenDebrief,
                                        onOpenMissionLog: onOpenMissionLog)
                    .opacity(contentOpacity)
            }
            if let payload, hasBody {
                DaxPanelBodySection(theme: t, rail: rail, payload: payload, daxPanel: daxPanel, footer: footer,
                                    onOpenDebrief: onOpenDebrief, onOpenMissionLog: onOpenMissionLog)
                    .opacity(contentOpacity)
            }
        }
        .modifier(DaxPanelGrow(phase: state.phase, connector: connector,
                               slotManaged: slotManaged, detachedCap: connectorStyle == .stubAndCap))
    }

    private var contentOpacity: Double { layer == .underlay ? 0 : 1 }

    private func connectorArm(_ t: Theme, hex: String) -> some View {
        let shape = LSegmentShape(first: false, last: connectorStyle == .stubAndCap,
                                  radius: DaxPanelMetrics.barHeight / 2)
        return Color.clear
            .surface(t, hex, shape)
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

    private func decideAlways(_ approval: PendingApprovalItem) {
        switch approval.source {
        case .dax: onAlwaysAllowDax()
        case .mission(let id, _): onAlwaysAllowMission(id)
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
    static let spacing = LCARSSpec.panelGap
    static let firstSection = 3

    let panelWidth: CGFloat
    let connector: CGFloat
    var connectorStyle: PopoutConnector = .full(length: DaxPanelMetrics.connector)
    var slotManaged = false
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
        var over = heights.reduce(0, +) + gaps - maxContentH
        if over > 0 {
            for i in heights.indices.reversed() where over > 0 {
                let cut = min(heights[i], over)
                heights[i] -= cut
                over -= cut
            }
        }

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
    var slotManaged = false
    var detachedCap = false

    func body(content: Content) -> some View {
        let m = Reveal.margin
        content.mask(alignment: .topTrailing) {
            GeometryReader { g in
                let open = phase == .open
                let bar = min(connector, g.size.width)
                let rightPad: CGFloat = slotManaged ? (detachedCap ? m : 0) : m
                let openW = g.size.width + m + (slotManaged && detachedCap ? m : 0)
                Rectangle()
                    .frame(width: phase == .closed ? 0 : (open ? openW : bar + m),
                           height: g.size.height + 2 * m)
                    .frame(width: g.size.width, height: g.size.height, alignment: .topTrailing)
                    .offset(x: rightPad, y: -m)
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
    /// The bottom bar, when this is the frame's last section.
    var footer: [LBarSegment]? = nil
    let onPin: () -> Void
    let onHide: () -> Void

    var body: some View {
        let t = theme
        RSection(theme: t, railWidth: rail, railHex: hex, code: "OPS",
                 railCode: CommsSidePanelChrome.railCode(12, count: approvals.count + (payload?.missionIDs.count ?? 0)),
                 top: true, bottom: footer != nil,
                 segments: [LBarSegment("DAX · \(kind.barTitle)", role: "railTop")], bottomSegments: footer ?? [],
                 barCaps: [RSectionCap(label: "HIDE") { onHide() },
                           RSectionCap(label: pinned ? "UNPIN" : "PIN", role: pinned ? "warn" : "pillNext") { onPin() }]) {
            VStack(alignment: .leading, spacing: 8) {
                Text(headline)
                    .font(lfont(24)).tracking(0.8).foregroundColor(t("accent"))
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
                    DaxChip(theme: t, text: chipText(id), role: "pillNext")
                }
                if let leader = leaderName {
                    DaxChip(theme: t, text: leader.uppercased(), role: "railCore")
                }
                if !approvals.isEmpty {
                    DaxChip(theme: t, text: "\(approvals.count) APPR", role: "warn")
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
    /// The bottom bar, when this is the frame's last section.
    var footer: [LBarSegment]? = nil
    let onApprove: () -> Void
    let onDeny: () -> Void
    let onAlwaysAllow: () -> Void

    var body: some View {
        let t = theme
        let q = approval.request
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("warn"), code: "APPR",
                 railCode: CommsSidePanelChrome.railCode(13, count: count),
                 bottom: footer != nil, segments: footer ?? []) {
            VStack(alignment: .leading, spacing: 8) {
                titleRow(t, q)
                detailBox(t, q)
                approvalControls(t, q)
            }
        }
    }

    /// APPROVE / DENY, ALWAYS ALLOW (when the call has a rule worth saving) and the queue count. The always-allow
    /// pill drops to its own row when it doesn't fit beside them.
    @ViewBuilder
    private func approvalControls(_ t: Theme, _ q: PermissionRequest) -> some View {
        let buttons = LGroup(theme: t, items: [
            LGroupItem("APPROVE", role: "warn", alwaysLit: true, width: 84) { onApprove() },
            LGroupItem("DENY", role: "railAgenda", alwaysLit: true, width: 64) { onDeny() },
        ], height: 22)
        let counter = count > 1 ? "1 OF \(count)" : nil
        if let rule = AllowRules.rule(for: q) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    buttons
                    alwaysPill(t, rule)
                    Spacer(minLength: 0)
                    if let counter { counterText(t, counter) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 0) {
                        buttons
                        Spacer(minLength: 0)
                        if let counter { counterText(t, counter) }
                    }
                    alwaysPill(t, rule)
                }
            }
        } else {
            HStack(spacing: 0) {
                buttons
                Spacer(minLength: 0)
                if let counter { counterText(t, counter) }
            }
        }
    }

    private func alwaysPill(_ t: Theme, _ rule: String) -> some View {
        LPill(theme: t, label: "ALWAYS ALLOW", role: "pillNext", height: 22) { onAlwaysAllow() }
            .fixedSize()
            .help(rule)
    }

    private func counterText(_ t: Theme, _ text: String) -> some View {
        Text(text).font(lfont(12)).tracking(0.96).foregroundColor(t("labelHi"))
    }

    private func titleRow(_ t: Theme, _ q: PermissionRequest) -> some View {
        HStack(spacing: 8) {
            DaxChip(theme: t, text: sourceLabel, role: "cap")
            DaxChip(theme: t, text: ToolLabel.name(q.toolName), role: "warn")
            Spacer(minLength: 0)
        }
    }

    /// The command itself, whole and on its own, then what Claude says it does.
    private func detailBox(_ t: Theme, _ q: PermissionRequest) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(detailLabel(q))
                .font(lfont(12)).tracking(0.96).foregroundColor(t("labelHi"))
            ScrollView(.vertical) {
                Text(q.commandText)
                    .font(lfont(14)).foregroundColor(t("text"))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(height: detailHeight(q))
            .scrollIndicators(.never)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(alignment: .bottom) {
                ZStack(alignment: .bottom) {
                    Rectangle().fill(Color.black.opacity(0.5))
                    Rectangle().fill(t("warn")).frame(height: 3)
                }
            }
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
    /// The bottom bar, when this is the frame's last section.
    var footer: [LBarSegment]? = nil
    let onCancel: (String) -> Void
    let onOpenDebrief: (String) -> Void
    let onOpenMissionLog: (String) -> Void

    var body: some View {
        let t = theme
        let ids = payload.missionIDs
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("pillNext"), code: "TEAM",
                 railCode: CommsSidePanelChrome.railCode(14, count: ids.count),
                 bottom: footer != nil, segments: footer ?? []) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                    if i > 0 { LRule(theme: t) }
                    if let m = missions.missions.first(where: { $0.id == id }) {
                        missionRow(m, t)
                    } else {
                        Text("\(id) · CLOSED")
                            .font(lfont(14)).tracking(0.7).foregroundColor(t("labelHi"))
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
        HStack(spacing: MissionCard.gap) {
            LPill(theme: t, label: m.status.code, role: awayRole(m.status), height: 20, width: MissionCard.codeWidth)
            Text(m.title.uppercased())
                .font(lfont(14)).tracking(0.7).foregroundColor(t(m.status.isLive ? "text" : "labelHi"))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if m.status.isLive {
                LPill(theme: t, label: "CANCEL", role: "pill", height: 22) { onCancel(m.id) }.fixedSize()
            } else {
                debriefPill(m, t)
            }
        }
    }

    private func liveLine(_ m: AwayMission, _ t: Theme) -> some View {
        HStack(spacing: 8) {
            Text((missions.activity[m.id] ?? "WORKING").uppercased())
                .font(lfont(12)).tracking(0.8).foregroundColor(t("info")).lineLimit(1)
            WorkingSweep(color: t("info"), off: t("pillAllDay"), segments: 6).frame(width: 63)
            if let leader = m.leader {
                Text(leader.firstName.uppercased())
                    .font(lfont(12)).tracking(0.96).foregroundColor(t("labelHi")).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, MissionCard.codeWidth + MissionCard.gap)
    }

    /// The links as one group, each its label's first word; the folder when there are none.
    private func finishedLine(_ m: AwayMission, _ t: Theme) -> some View {
        let links = Array((m.result?.links ?? []).prefix(3))
        let labels = CommsSidePanelChrome.linkLabels(links)
        let items = links.isEmpty
            ? [LGroupItem("FOLDER", role: "info", alwaysLit: true) { openFolder(m) }]
            : links.indices.map { i in LGroupItem(labels[i], role: "info", alwaysLit: true) { open(links[i]) } }
        return HStack(spacing: 0) {
            LGroup(theme: t, items: items, height: 22)
                .fixedSize()
                .help(links.map { "\($0.label): \($0.target)" }.joined(separator: "\n"))
            Spacer(minLength: 0)
        }
        .padding(.leading, MissionCard.codeWidth + MissionCard.gap)
    }

    private func debriefPill(_ m: AwayMission, _ t: Theme) -> some View {
        let urgent = m.flagsLeft > 0
        return LPill(theme: t, label: AwayMission.debriefLabel, role: urgent ? "alert" : "pillNext", height: 22) {
            onOpenDebrief(m.id)
        }
        .fixedSize()
        .help(urgent ? "\(m.flagsLeft) flag\(m.flagsLeft == 1 ? "" : "s") to check" : "Debrief this away team")
    }

    /// A markdown file opens in the mission log reader; any other path shows in Finder, and a URL in the browser.
    private func open(_ link: MissionLink) {
        if let path = link.markdownPath {
            onOpenMissionLog(path)
        } else if link.target.hasPrefix("/") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: link.target)])
        } else if case .web = LinkTarget(link.target) {
            LinkOpener.open(link.target)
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
    /// The frame's bottom bar: INFO is always its last section.
    var footer: [LBarSegment] = []
    let onOpenDebrief: (String) -> Void
    let onOpenMissionLog: (String) -> Void

    var body: some View {
        let t = theme
        let blocks = [!payload.fields.isEmpty, !payload.checklist.isEmpty, !payload.items.isEmpty, !payload.links.isEmpty]
        let first = blocks.firstIndex(of: true) ?? 0
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railAtmos"), code: "INFO",
                 railCode: CommsSidePanelChrome.railCode(15, count: payload.fields.count + payload.items.count),
                 bottom: true, segments: footer) {
            ScrollView(.vertical) {
                // Blocks are rows apart, split by LRules, not boxed.
                VStack(alignment: .leading, spacing: 10) {
                    if blocks[0] { fieldsGrid(t) }
                    if blocks[1] { rule(t, first < 1); checklist(t) }
                    if blocks[2] { rule(t, first < 2); taggedList(t) }
                    if blocks[3] { rule(t, first < 3); linkStrip(t) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
    }

    @ViewBuilder
    private func rule(_ t: Theme, _ shown: Bool) -> some View {
        if shown { LRule(theme: t) }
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
                .font(lfont(12)).tracking(0.96).foregroundColor(t("labelHi")).lineLimit(1)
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

    /// The LCARS indicator light from the debrief's flag rows.
    private func tick(_ t: Theme, on: Bool) -> some View {
        LIndicator(theme: t, lit: on, size: 10, style: .solid)
            .padding(.top, 2)
    }

    private func taggedList(_ t: Theme) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(payload.items) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let tag = item.tag, !tag.isEmpty {
                        LPill(theme: t, label: tag, role: daxPanelRole(item.tone), height: 20, width: 64)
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
                HStack(spacing: 0) {
                    LGroup(theme: t, items: row.map { link in
                        LGroupItem(link.label.uppercased(), role: "pillNext", alwaysLit: true) { open(link) }
                    }, height: 22)
                    .fixedSize()
                    .help(row.map(\.target).joined(separator: "\n"))
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// A URL opens in the browser; a markdown file in the mission log reader; another path in Finder;
    /// `mission:<ID>` hands off to the debrief display.
    private func open(_ link: DaxPanelLink) {
        let target = link.target
        if target.hasPrefix("mission:") {
            onOpenDebrief(String(target.dropFirst("mission:".count)))
        } else if let path = link.markdownPath {
            onOpenMissionLog(path)
        } else if target.hasPrefix("/") || target.hasPrefix("~") {
            let path = (target as NSString).expandingTildeInPath
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else if case .web = LinkTarget(target) {
            LinkOpener.open(target)
        }
    }
}
