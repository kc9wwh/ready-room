import SwiftUI

// What the COMMS side panel draws: six RSections down the right edge of the screen (header, VOICE, MISSIONS,
// LOG, QUICK and SYS), each painting in from its right edge when the panel is revealed. Drawn the way the column is:
// on the desktop, with no backdrop, text with Halo. CommsSidePanelWindow hosts it.

/// Unscaled vertical midpoints of mission cards in the side panel, keyed by mission id.
struct MissionCardCenters: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Vertical midpoint of the TUI button in the side panel's top-down coordinate space.
struct TUIAnchorKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

/// Vertical midpoint of the MISSION LOGS button, for its pop-out's connector bar.
struct MissionLogsAnchorKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

/// Vertical midpoint of the VOICE section in the side panel's top-down coordinate space.
struct OpsAnchorKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

struct CommsSidePanelRoot: View {
    static let space = "commsSidePanel"

    @ObservedObject var model: Model
    @ObservedObject var comms: CommsModel
    @ObservedObject var state: CommsSidePanelState
    /// Not observed here: only VOICE's visualizer redraws as it publishes frames.
    let viz: VizDriver
    /// Observed by MISSIONS, which is all that draws it.
    let missions: MissionControl
    let debrief: DebriefModel
    /// The ops sub-panel's model, for its OPS pill. Nil where there's no sub-panel to open.
    var daxPanel: DaxPanelModel? = nil
    var layer = GlassLayer.inline
    var onQuickTerminal: (QuickTerminalKind) -> Void = { _ in }
    var onMissionLogs: () -> Void = {}

    var body: some View {
        let t = model.theme
        let cfg = model.cfg
        let rail = CGFloat(cfg.railWidth)
        let panelWidth = CGFloat(cfg.width)
        GeometryReader { geo in
            let s = state.scale
            Group {
                if layer == .underlay {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            PanelBackdrop(cfg: cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40, railOnRight: true)
                        }
                        .modifier(SidePanelReveal(section: 0, revealed: state.revealed))
                } else {
                    CommsSidePanelStack {
                        CommsPanelHeader(theme: t, comms: comms, hour24: cfg.hour24, rail: rail)
                            .modifier(SidePanelReveal(section: 0, revealed: state.revealed))
                        CommsVoiceSection(theme: t, comms: comms, viz: viz, onScreen: state.onScreen,
                                          rail: rail, panelWidth: panelWidth, daxPanel: daxPanel)
                            .modifier(SidePanelReveal(section: 1, revealed: state.revealed))
                        CommsMissionsSection(theme: t, missions: missions, debrief: debrief, rail: rail,
                                             onMissionLogs: onMissionLogs)
                            .modifier(SidePanelReveal(section: 2, revealed: state.revealed))
                        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railAtmos"), code: "LOG") {
                            CommsLog(theme: t, exchanges: comms.exchanges, name: comms.config.name, hint: comms.hotkeyHint,
                                     panelMessages: opsMessages, onOpenPanel: openOpsMessage)
                        }
                        .modifier(SidePanelReveal(section: CommsSidePanelMetrics.quickIndex - 1, revealed: state.revealed))
                        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railAtmos"), code: "QUICK") {
                            QuickAccessButtons(theme: t, statuses: state.quickTerminals,
                                               onQuickTerminal: onQuickTerminal)
                        }
                        .modifier(SidePanelReveal(section: CommsSidePanelMetrics.quickIndex, revealed: state.revealed))
                        CommsSysSection(theme: t, comms: comms, stardate: "STARDATE \(stardate(model.now))", rail: rail)
                            .modifier(SidePanelReveal(section: CommsSidePanelMetrics.sysIndex, revealed: state.revealed))
                    }
                    .foregroundColor(t("text"))
                    .padding(PanelBackdrop.inset(cfg))
                    .background {
                        PanelBackdrop(cfg: cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40, railOnRight: true)
                    }
                    .coordinateSpace(name: Self.space)
                    .onPreferenceChange(MissionCardCenters.self) { state.missionCardCenters = $0 }
                    .onPreferenceChange(TUIAnchorKey.self) { state.tuiAnchorY = $0 }
                    .onPreferenceChange(MissionLogsAnchorKey.self) { state.missionLogsAnchorY = $0 }
                    .onPreferenceChange(OpsAnchorKey.self) { state.opsAnchorY = $0 }
                }
            }
            .frame(width: geo.size.width / s, height: geo.size.height / s)
            .scaleEffect(s, anchor: .topLeading)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }

    /// Exchanges that put something on the ops panel, and how their pills bring it back.
    private var opsMessages: Set<Int> { Set((daxPanel?.byMessage ?? [:]).keys) }

    private var openOpsMessage: ((Int) -> Void)? {
        guard let daxPanel else { return nil }
        return { daxPanel.open(messageID: $0) }
    }
}

/// The six sections top to bottom, 4 pt apart: the header, VOICE, QUICK and SYS at their own heights,
/// MISSIONS at its own height so long as LOG keeps its minimum, and LOG whatever is left.
struct CommsSidePanelStack: Layout {
    static let spacing: CGFloat = 4
    static let logMinimum: CGFloat = 120

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == CommsSidePanelMetrics.sections else { return }
        let width = bounds.width
        func natural(_ i: Int) -> CGFloat { subviews[i].sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let naturals = (0..<subviews.count).map(natural)
        let heights = CommsSidePanelLayout.heights(boundsHeight: bounds.height,
                                                   natural: naturals,
                                                   spacing: Self.spacing,
                                                   logMinimum: Self.logMinimum)
        var y = bounds.minY
        for (i, height) in heights.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: width, height: height))
            y += height + Self.spacing
        }
    }
}

/// Section `section`'s reveal: a mask anchored at the right edge that widens from nothing to the whole section,
/// easing out on the way in and in on the way out, on the staggered timings in CommsSidePanelMetrics.
struct SidePanelReveal: ViewModifier {
    let section: Int
    let revealed: Bool

    func body(content: Content) -> some View {
        let m = Reveal.margin
        content
            // One near-invisible backing per section, outside the text halo, so its empty parts take clicks.
            .background(clickCatcher)
            .mask {
                GeometryReader { g in
                    // Reaches past the section's top, bottom and left so the text halo isn't cropped.
                    Rectangle()
                        .frame(width: revealed ? g.size.width + m : 0, height: g.size.height + m * 2)
                        .frame(width: g.size.width, height: g.size.height, alignment: .trailing)
                }
                // Only the mask animates, so nothing else that changes alongside `revealed` takes its curve.
                .animation(curve, value: revealed)
            }
    }

    /// Picked by where it's going: easing out while opening, easing in while closing.
    private var curve: Animation {
        typealias M = CommsSidePanelMetrics
        return revealed ? .easeOut(duration: M.openDuration).delay(M.openDelay(section))
                        : .easeIn(duration: M.closeDuration).delay(M.closeDelay(section))
    }
}

/// Her name, her state, the hotkey and how long the channel has been open, under a title bar whose left end
/// hides the panel or pops her back out to the flyout.
struct CommsPanelHeader: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    let hour24: Bool
    let rail: CGFloat

    var body: some View {
        let t = theme
        let name = comms.config.name
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railTop"), code: "01", top: true, barText: "COMMS · \(name)",
                 barCaps: [RSectionCap(label: "HIDE ✕") { comms.hide() },
                           RSectionCap(label: "◂ POP OUT") { comms.switchDisplay(to: .flyout) }]) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 12) {
                    Text(name).font(lfont(46, 600)).tracking(3).foregroundColor(t("accent")).lineLimit(1)
                    Text(comms.state.label)
                        .font(lfont(13, 600)).tracking(1).lineLimit(1).fixedSize()
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .surface(t, commsHex(comms.state, t), Capsule(), solid: true)
                    Spacer(minLength: 0)
                    if let hint = comms.hotkeyHint {
                        Text(hint).font(lfont(13)).tracking(0.8).foregroundColor(t("dim")).fixedSize()
                    }
                }
                Text(channelLine).font(lfont(13)).tracking(0.8).foregroundColor(t("dim")).lineLimit(1)
            }
        }
    }

    private var channelLine: String {
        guard let opened = comms.channelOpened else { return "NO EXCHANGES YET" }
        let n = comms.exchangeCount
        return "SINCE \(clockText(opened, hour24)) · \(n) \(n == 1 ? "EXCHANGE" : "EXCHANGES")"
    }
}

/// The visualizer, what's happening now in words, and the TALK, MUTE, NEW MISSION and END buttons.
struct CommsVoiceSection: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    let viz: VizDriver
    /// While the window is ordered out, the visualizer is a still that doesn't observe the driver, so the flyout's
    /// frames don't redraw a hidden panel. It goes still only after the close, so the clip-out still shows it.
    let onScreen: Bool
    let rail: CGFloat
    var panelWidth: CGFloat = CommsSidePanelMetrics.width
    /// The ops sub-panel, whose EXPAND pill stands in for APPROVE / DENY here.
    var daxPanel: DaxPanelModel? = nil

    private var vizHeight: CGFloat {
        let kind = comms.config.visualizer
        let natural = VizSignal.panelHeight(kind)
        let aspect = VizSignal.size(of: kind, height: 1).width
        let maxW = max(120, panelWidth - rail - 18)
        return min(natural, maxW / aspect)
    }

    var body: some View {
        let t = theme
        let kind = comms.config.visualizer
        let h = vizHeight
        RSection(theme: t, railWidth: rail, railHex: commsHex(comms.state, t), code: "VOICE") {
            VStack(alignment: .leading, spacing: 10) {
                Group {
                    if onScreen {
                        PanelVisualizer(kind: kind, driver: viz, theme: t, height: h)
                    } else {
                        DaxVisualizer(kind: kind, frame: .still(VizMode(comms.state)), theme: t, height: h)
                    }
                }
                .frame(maxWidth: .infinity)
                CommsStrip(theme: t, comms: comms, meters: .none, onOPS: opsAction)
                    .fixedSize(horizontal: false, vertical: true)
                buttons(t)
            }
        }
        .background(GeometryReader { g in
            Color.clear.preference(key: OpsAnchorKey.self,
                                   value: g.frame(in: .named(CommsSidePanelRoot.space)).midY)
        })
    }

    /// Reopens the ops sub-panel from the approval row.
    private var opsAction: (() -> Void)? {
        guard let daxPanel else { return nil }
        return { daxPanel.reopen() }
    }

    private func buttons(_ t: Theme) -> some View {
        let listening = comms.state == .listening
        return HStack(spacing: 6) {
            // The column's TALK: SEND while listening, and a cut-in while she's busy, unless a question waits.
            TodoPill(theme: t, label: listening ? "SEND" : "TALK", hex: t.hexValue(listening ? "accent" : "pillNext"), on: true,
                     enabled: listening || comms.canTalk, width: 64) { comms.toggle() }
            TodoPill(theme: t, label: "MUTE", on: comms.muted) { comms.muted.toggle() }
                .help(comms.muted ? "Muted: replies show as text. Click to hear them" : "Mute: show replies as text, unspoken")
            TodoPill(theme: t, label: "NEW MISSION") { comms.newConversation() }
                .help("End this conversation and start a new one. Away missions keep going")
            if comms.canEnd {
                TodoPill(theme: t, label: "END", hex: t.hexValue("pill"), on: true) { comms.endTurn() }
                    .help("End this turn and keep the panel open")
            }
            Spacer(minLength: 0)
        }
    }
}

/// VOICE's visualizer, in a view of its own so only it redraws as the driver publishes frames.
private struct PanelVisualizer: View {
    let kind: DaxVisualizerKind
    @ObservedObject var driver: VizDriver
    let theme: Theme
    let height: CGFloat

    var body: some View {
        DaxVisualizer(kind: kind, frame: driver.frame, theme: theme, height: height)
    }
}

/// The QUICK section's launcher pills: the TUI terminal, Claude Code, Gemini and OpenCode. Each opens its own
/// terminal, and its style says where that session stands: highlighted while open, blue while running minimized,
/// neutral when there's none. They wrap onto another row when the panel is too narrow for the next pill.
struct QuickAccessButtons: View {
    let theme: Theme
    var statuses: [QuickTerminalKind: QuickTerminalStatus] = [:]
    var onQuickTerminal: (QuickTerminalKind) -> Void = { _ in }
    @Environment(\.glassLayer) private var glassLayer

    var body: some View {
        QuickPillFlow(spacing: 6) {
            ForEach(QuickTerminalKind.allCases, id: \.self) { kind in
                pill(kind)
            }
        }
    }

    private func pill(_ kind: QuickTerminalKind) -> some View {
        let status = statuses[kind] ?? .idle
        return TodoPill(theme: theme, label: kind.label, hex: hex(status), on: status != .idle) {
            onQuickTerminal(kind)
        }
        .help(tooltip(kind, status))
        .fixedSize()
        .background {
            if kind == .tui {
                // The terminal flyout's connector arm anchors to the TUI pill's midpoint.
                GeometryReader { geo in
                    Color.clear.preference(key: TUIAnchorKey.self,
                                           value: glassLayer == .underlay
                                               ? nil : geo.frame(in: .named(CommsSidePanelRoot.space)).midY)
                }
            }
        }
    }

    private func hex(_ status: QuickTerminalStatus) -> String {
        switch status {
        case .open: return theme.hexValue("pillNow")
        case .minimized: return theme.hexValue("pillNext")
        case .idle: return theme.hexValue("pillAllDay")
        }
    }

    private func tooltip(_ kind: QuickTerminalKind, _ status: QuickTerminalStatus) -> String {
        switch status {
        case .open: return "\(kind.tooltip). Click to minimize"
        case .minimized: return "\(kind.tooltip). Running in the background; click to restore"
        case .idle: return kind.tooltip
        }
    }
}

/// Lays pills left to right, wrapping onto a new row when the next one doesn't fit the available width.
struct QuickPillFlow: Layout {
    var spacing: CGFloat = 6
    var rowSpacing: CGFloat = 6

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, width: proposal.width ?? .infinity)
        let height = rows.reduce(0) { $0 + $1.height } + rowSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + rowSpacing
        }
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if !row.indices.isEmpty && needed > width {
                rows.append(row)
                row = Row()
                row.indices = [index]
                row.width = size.width
                row.height = size.height
            } else {
                row.indices.append(index)
                row.width = needed
                row.height = max(row.height, size.height)
            }
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

