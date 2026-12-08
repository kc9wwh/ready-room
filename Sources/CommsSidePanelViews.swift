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
    var onTUI: () -> Void = {}
    var onClaude: () -> Void = {}
    var onGemini: () -> Void = {}
    var onOpenCode: () -> Void = {}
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
                            QuickAccessButtons(theme: t, onTUI: onTUI, onClaude: onClaude, onGemini: onGemini,
                                               onOpenCode: onOpenCode)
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

/// The QUICK section's launcher pills: the TUI terminal, Claude Code, Antigravity (GEMINI) and OpenCode. They sit on
/// one row when the panel is wide enough and wrap onto more rows when it isn't, so no label truncates.
struct QuickAccessButtons: View {
    let theme: Theme
    var onTUI: () -> Void = {}
    var onClaude: () -> Void = {}
    var onGemini: () -> Void = {}
    var onOpenCode: () -> Void = {}
    @Environment(\.glassLayer) private var glassLayer

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row { tui; launcher(.claude, onClaude); launcher("GEMINI", "Open Antigravity", onGemini); launcher(.openCode, onOpenCode) }
            VStack(alignment: .leading, spacing: 6) {
                row { tui; launcher(.claude, onClaude) }
                row { launcher("GEMINI", "Open Antigravity", onGemini); launcher(.openCode, onOpenCode) }
            }
            VStack(alignment: .leading, spacing: 6) {
                tui
                launcher(.claude, onClaude)
                launcher("GEMINI", "Open Antigravity", onGemini)
                launcher(.openCode, onOpenCode)
            }
        }
    }

    /// TUI first, reporting its midpoint for the terminal flyout's connector arm.
    private var tui: some View {
        TodoPill(theme: theme, label: QuickLaunch.shell.label, hex: theme.hexValue("pillNext"), on: true) { onTUI() }
            .help(QuickLaunch.shell.tooltip)
            .fixedSize()
            .background {
                GeometryReader { geo in
                    Color.clear.preference(key: TUIAnchorKey.self,
                                           value: glassLayer == .underlay
                                               ? nil : geo.frame(in: .named(CommsSidePanelRoot.space)).midY)
                }
            }
    }

    private func launcher(_ launch: QuickLaunch, _ action: @escaping () -> Void) -> some View {
        TodoPill(theme: theme, label: launch.label, hex: theme.hexValue("pillNext"), on: true, action: action)
            .help(launch.tooltip)
            .fixedSize()
    }

    /// GEMINI opens Antigravity, so it has no terminal launch of its own.
    private func launcher(_ label: String, _ tooltip: String, _ action: @escaping () -> Void) -> some View {
        TodoPill(theme: theme, label: label, hex: theme.hexValue("pillNext"), on: true, action: action)
            .help(tooltip)
            .fixedSize()
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 6) { content() }
            .fixedSize(horizontal: true, vertical: false)
    }
}

