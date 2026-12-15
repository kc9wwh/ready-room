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
    /// Not observed here: only DIAG redraws on telemetry ticks.
    let specs: SystemSpecsModel
    /// The ops sub-panel's model, for its OPS pill. Nil where there's no sub-panel to open.
    var daxPanel: DaxPanelModel? = nil
    var layer = GlassLayer.inline
    var onQuickTerminal: () -> Void = {}
    var onMissionLogs: () -> Void = {}
    var onOpenMissionLog: (String) -> Void = { _ in }

    var body: some View {
        let t = model.theme
        let cfg = model.cfg
        let rail = CGFloat(cfg.railWidth)
        let panelWidth = CGFloat(cfg.width)
        let showDiag = cfg.specs.enabled
        let totalSections = showDiag ? CommsSidePanelMetrics.sections : CommsSidePanelMetrics.sections - 1
        let quickIndex = showDiag ? CommsSidePanelMetrics.quickIndex : 4
        let sysIndex = showDiag ? CommsSidePanelMetrics.sysIndex : 5
        GeometryReader { geo in
            let s = state.scale
            Group {
                if layer == .underlay {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            PanelBackdrop(cfg: cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40, railOnRight: true)
                        }
                        .modifier(SidePanelReveal(section: 0, total: totalSections, revealed: state.revealed))
                } else {
                    PopoutObserver(popouts: model.popouts) {
                        CommsSidePanelStack {
                            CommsPanelHeader(theme: t, comms: comms, missions: missions, debrief: debrief,
                                             hour24: cfg.hour24, rail: rail, stardate: stardate(model.now))
                                .modifier(SidePanelReveal(section: 0, total: totalSections, revealed: state.revealed))
                            CommsVoiceSection(theme: t, comms: comms, viz: viz, onScreen: state.onScreen,
                                              rail: rail, panelWidth: panelWidth, daxPanel: daxPanel,
                                              opsFlashing: model.popouts.isFlashing(.daxOps),
                                              opsConnector: model.popouts.connector(for: .daxOps))
                                .modifier(SidePanelReveal(section: 1, total: totalSections, revealed: state.revealed))
                            CommsMissionsSection(theme: t, missions: missions, debrief: debrief, rail: rail,
                                                 missionLogsFlashing: model.popouts.isFlashing(.missionLogs),
                                                 missionLogsConnector: model.popouts.connector(for: .missionLogs),
                                                 debriefFlashing: model.popouts.isFlashing(.debrief),
                                                 debriefConnector: model.popouts.connector(for: .debrief),
                                                 onMissionLogs: onMissionLogs, onOpenMissionLog: onOpenMissionLog)
                                .modifier(SidePanelReveal(section: 2, total: totalSections, revealed: state.revealed))
                            RSection(theme: t, railWidth: rail, railHex: t.hexValue("railAtmos"), code: "LOG",
                                     railCode: CommsSidePanelChrome.railCode(10, count: comms.exchangeCount)) {
                                CommsLog(theme: t, exchanges: comms.exchanges, name: comms.config.name, hint: comms.hotkeyHint,
                                         panelMessages: opsMessages, opsFlashing: model.popouts.isFlashing(.daxOps),
                                         onOpenPanel: openOpsMessage)
                            }
                            .modifier(SidePanelReveal(section: 3, total: totalSections, revealed: state.revealed))
                            if showDiag {
                                CommsDiagSection(theme: t, specs: specs, config: cfg.specs, rail: rail)
                                    .modifier(SidePanelReveal(section: CommsSidePanelMetrics.diagIndex,
                                                              total: totalSections, revealed: state.revealed))
                            }
                            RSection(theme: t, railWidth: rail, railHex: t.hexValue("pillNow"), code: "QUICK") {
                                QuickAccessButtons(theme: t, status: state.quickTerminal,
                                                   tabCount: state.quickTerminalTabs,
                                                   flashing: model.popouts.isFlashing(.terminal),
                                                   connector: model.popouts.connector(for: .terminal),
                                                   onQuickTerminal: onQuickTerminal)
                            }
                            .modifier(SidePanelReveal(section: quickIndex, total: totalSections, revealed: state.revealed))
                            CommsSysSection(theme: t, comms: comms, stardate: stardate(model.now), rail: rail,
                                            railCode: showDiag ? "12-0001" : "11-0001")
                                .modifier(SidePanelReveal(section: sysIndex, total: totalSections, revealed: state.revealed))
                        }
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

/// The six sections top to bottom: the header's top frame, a 10-pt divider, then the main frame's sections
/// 5 pt apart. The header, VOICE, QUICK and SYS take their own heights, MISSIONS its own so long as LOG keeps
/// its minimum, and LOG whatever is left.
struct CommsSidePanelStack: Layout {
    static let spacing = LCARSSpec.panelGap
    static let divider = LCARSSpec.frameDivider
    static let logMinimum: CGFloat = 120
    static let diagLogMinimum: CGFloat = 72
    static let diagMinimum: CGFloat = 112
    static let missionsFloor: CGFloat = 192

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 6 else { return }
        let width = bounds.width
        func natural(_ i: Int) -> CGFloat { subviews[i].sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let naturals = (0..<subviews.count).map(natural)
        let hasDiag = subviews.count >= 7
        let heights = CommsSidePanelLayout.heights(
            boundsHeight: bounds.height,
            natural: naturals,
            spacing: Self.spacing,
            logMinimum: hasDiag ? Self.diagLogMinimum : Self.logMinimum,
            divider: Self.divider,
            diagMinimum: hasDiag ? Self.diagMinimum : nil,
            missionsFloor: hasDiag ? Self.missionsFloor : 0
        )
        var y = bounds.minY
        for (i, height) in heights.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: width, height: height))
            y += height + (i == 0 ? Self.divider : Self.spacing)
        }
    }
}

/// Section `section`'s reveal: a mask anchored at the right edge that widens from nothing to the whole section,
/// easing out on the way in and in on the way out, on the staggered timings in CommsSidePanelMetrics.
struct SidePanelReveal: ViewModifier {
    let section: Int
    var total: Int = CommsSidePanelMetrics.sections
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
                        : .easeIn(duration: M.closeDuration).delay(M.closeDelay(section, total: total))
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
    var opsFlashing = false
    var opsConnector: PopoutConnector? = nil

    /// The R2 side panel keeps the visualizer near the mock's 190, so the top frame and the cards fit with it.
    static let maxVizHeight: CGFloat = 200

    private var vizHeight: CGFloat {
        let kind = comms.config.visualizer
        let natural = VizSignal.panelHeight(kind)
        let aspect = VizSignal.size(of: kind, height: 1).width
        let maxW = max(120, panelWidth - rail - 18)
        return min(natural, maxW / aspect, Self.maxVizHeight)
    }

    var body: some View {
        let t = theme
        let kind = comms.config.visualizer
        let h = vizHeight
        let offline = comms.standbyNote == CommsModel.offlineNote
        RSection(theme: t, railWidth: rail, railHex: commsHex(comms.state, t), code: "VOICE", railCode: "08-2214",
                 top: true, segments: CommsSidePanelChrome.voiceBar(offline: offline)) {
            VStack(alignment: .leading, spacing: 10) {
                Group {
                    if onScreen {
                        PanelVisualizer(kind: kind, driver: viz, theme: t, height: h)
                    } else {
                        DaxVisualizer(kind: kind, frame: .still(VizMode(comms.state)), theme: t, height: h)
                    }
                }
                .frame(maxWidth: .infinity)
                CommsStrip(theme: t, comms: comms, meters: .none, opsFlashing: opsFlashing, onOPS: opsAction)
                    .fixedSize(horizontal: false, vertical: true)
                buttons(t)
            }
        }
        .background(alignment: .leading) {
            if opsConnector == .stubAndCap {
                let hex = daxPanel?.hasPendingApprovals == true ? t.hexValue("warn") : t.hexValue("railTop")
                LSegmentShape(first: true, last: false, radius: LCARSSpec.bridgeHeight / 2)
                    .fill(Color(hex: hex))
                    .frame(width: 14, height: LCARSSpec.bridgeHeight)
                    .offset(x: -4)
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

    /// TALK, MUTE, NEW MISSION and, while she's busy, END: one flush group. MUTE lights while muted.
    private func buttons(_ t: Theme) -> some View {
        let listening = comms.state == .listening
        var items = [
            // The column's TALK: SEND while listening, and a cut-in while she's busy, unless a question waits.
            LGroupItem(listening ? "SEND" : "TALK", role: listening ? "accent" : "pillNext",
                       enabled: listening || comms.canTalk, alwaysLit: true, width: 64) { comms.toggle() },
            LGroupItem("MUTE", role: "pillNow", alwaysLit: comms.muted, width: 56) { comms.muted.toggle() },
            LGroupItem("NEW MISSION", role: "railCore", alwaysLit: true, width: 98) { comms.newConversation() },
        ]
        if comms.canEnd {
            items.append(LGroupItem("END", role: "pill", alwaysLit: true, width: 48) { comms.endTurn() })
        }
        return HStack(spacing: 0) {
            LGroup(theme: t, items: items, height: 26, unlitRole: "railAgenda")
                .help(comms.muted ? "Muted: replies show as text. Click MUTE to hear them"
                                  : "NEW MISSION ends this conversation; away missions keep going")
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

