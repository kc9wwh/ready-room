import SwiftUI

// The COMMS flyout's drawing: an LCARS panel whose rail takes the state's color, the conversation so far,
// and a strip that shows the mic level, a working sweep with what she's doing, her voice's spectrum, a tool
// waiting for your APPROVE or DENY, or what went wrong.

struct CommsFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var comms: CommsModel
    @ObservedObject var state: CommsFlyoutState
    let spectrum: SpectrumMonitor
    /// Not observed here: only the strip's small visualizer redraws as it publishes frames.
    let viz: VizDriver
    var layer = GlassLayer.content

    var body: some View {
        GeometryReader { _ in
            let s = state.scale
            let r = state.panelRect
            let arm = TodoArm.make(connector: state.connector, anchorY: state.anchorY, panelMinY: r.minY, scale: s)
            let cfg = comms.config
            ZStack(alignment: .topLeading) {
                Color.clear
                CommsPanel(model: model, comms: comms, spectrum: spectrum, arm: arm, contentShown: state.phase == .open,
                           meters: cfg.visualizerInFlyout ? .visualizer(cfg.visualizer, viz) : .bars,
                           dock: { comms.switchDisplay(to: .panel) })
                    .flyoutScaled(size: r.size, scale: s)
                    .modifier(FlyoutGrow(phase: state.phase, rect: r, anchorY: state.anchorY, scale: s,
                                         armLength: arm.length * s))
            }
            .animation(.easeInOut(duration: 0.25), value: state.panelRect)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }
}

struct CommsPanel: View {
    @ObservedObject var model: Model
    @ObservedObject var comms: CommsModel
    let spectrum: SpectrumMonitor
    var arm: TodoArm? = nil
    var contentShown = true
    /// What the strip draws while she listens and speaks: bars, or the chosen visualizer at mini size.
    var meters: StripMeters = .bars
    /// DOCK ▸ in the title bar, when set: moves her to the side panel.
    var dock: (() -> Void)? = nil

    var body: some View {
        let t = model.theme
        TodoPanelFrame(theme: t, cfg: model.cfg, title: "COMMS · \(comms.config.name)",
                       footer: comms.hotkeyHint.map { "HOLD \($0) TO TALK" } ?? "CLICK TALK TO TALK",
                       arm: arm, contentShown: contentShown, railOverride: commsHex(comms.state, t), dock: dock,
                       pinned: comms.pinned, togglePin: { comms.pinned.toggle() }, close: { comms.close() }) {
            VStack(alignment: .leading, spacing: 8) {
                CommsLog(theme: t, exchanges: comms.exchanges, name: comms.config.name, hint: comms.hotkeyHint)
                    .frame(maxHeight: .infinity)
                Rectangle().fill(t("lineDim")).frame(height: 2)
                CommsStrip(theme: t, comms: comms, spectrum: spectrum, meters: meters)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The last few exchanges, newest at the bottom.
struct CommsLog: View {
    let theme: Theme
    let exchanges: [CommsExchange]
    let name: String
    let hint: String?
    /// Exchanges that put something on the ops panel, and how to bring it back.
    var panelMessages: Set<Int> = []
    var opsFlashing = false
    var onOpenPanel: ((Int) -> Void)? = nil

    var body: some View {
        let t = theme
        if exchanges.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("NO TRANSMISSIONS").font(lfont(14)).tracking(1).foregroundColor(t("dim"))
                Text(hint.map { "HOLD \($0) OR CLICK TALK" } ?? "CLICK TALK").font(lfont(12)).tracking(0.8).foregroundColor(t("dim"))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(exchanges, id: \.id) { e in
                            VStack(alignment: .leading, spacing: 4) {
                                entry("YOU", e.you, label: t("labelHi"), text: t("labelHi"))
                                if let reply = e.dax {
                                    entry(name, reply, label: t("accent"), text: t("text"))
                                }
                                if panelMessages.contains(e.id), let onOpenPanel {
                                    HStack(spacing: 6) {
                                        LPill(theme: t, label: "OPS ▸", role: opsFlashing ? "alert" : "info") { onOpenPanel(e.id) }
                                            .help("What this message put on the ops panel")
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.leading, CommsSidePanelChrome.logWhoWidth + 8)
                                }
                            }
                            .id(e.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .defaultScrollAnchor(.bottom)
                // Links in her reply, as the cards' link pills.
                .tint(t("info"))
                // Older lines fade out under the title bar rather than being cut off.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 18)
                        Rectangle()
                    }
                }
                .onChange(of: exchanges.last.map { "\($0.id)·\($0.dax?.count ?? -1)" }) { _, _ in
                    if let last = exchanges.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
        }
    }

    private func entry(_ who: String, _ said: String, label: Color, text: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(who.uppercased()).font(lfont(12, 700)).tracking(0.96).foregroundColor(label).lineLimit(1)
                .frame(width: CommsSidePanelChrome.logWhoWidth, alignment: .leading)
            Text(LogText.attributed(said)).font(lfont(15)).foregroundColor(text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

/// What the strip draws beside its words while she listens, works and speaks.
enum StripMeters {
    /// The mic level, a working sweep and her voice's spectrum: the flyout as first built.
    case bars
    /// The chosen visualizer, small, beside the label while listening and speaking; the rest as `.bars`.
    case visualizer(DaxVisualizerKind, VizDriver)
    /// Words only, for the side panel, whose VOICE section draws the visualizer above the strip.
    case none
}

/// What's happening now, under the conversation.
struct CommsStrip: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    /// Her voice's spectrum, drawn by `.bars` while she speaks.
    var spectrum: SpectrumMonitor? = nil
    var meters: StripMeters = .bars
    var opsFlashing = false
    /// The side panel's way back to the ops sub-panel, where an approval is shown in full.
    var onOPS: (() -> Void)? = nil

    var body: some View {
        let t = theme
        let hex = commsHex(comms.state, t)
        VStack(alignment: .leading, spacing: 5) {
            switch comms.state {
            case .standby:
                if let n = comms.notice {
                    label(n, t("accent"))
                } else if let n = comms.standbyNote {
                    label(n, t("warn"))
                    if n == CommsModel.offlineNote { fix("Start it with: voicemode service start mlx-audio") }
                } else {
                    label("STANDING BY", t("dim"))
                }
            case .listening:
                let listening = label("LISTENING · RELEASE OR CLICK SEND", Color(hex: hex))
                switch meters {
                case .bars:
                    Meter(percent: Double(comms.level) * 100, color: Color(hex: hex), off: t("dim").opacity(0.28), segments: 20)
                    listening
                case .visualizer(let kind, let driver): beside(kind, driver, listening)
                case .none: listening
                }
            case .transcribing:
                if !wordsOnly { WorkingSweep(color: t("info"), off: t("dim").opacity(0.28)) }
                label("TRANSCRIBING", t("info"))
            case .working:
                if !wordsOnly { WorkingSweep(color: t("info"), off: t("dim").opacity(0.28)) }
                // What she's doing, when a tool call says: "SEARCHING SLACK… · 0:12".
                let doing = comms.activity ?? "WORKING"
                if let since = comms.workingSince {
                    TimelineView(.periodic(from: since, by: 1)) { ctx in
                        label("\(doing) · \(elapsedText(ctx.date.timeIntervalSince(since)))", t("info"))
                    }
                } else {
                    label(doing, t("info"))
                }
            case .speaking:
                let speaking = label("\(comms.config.name) SPEAKING", t("info"))
                switch meters {
                case .bars:
                    if let spectrum { SpectrumBars(spectrum: spectrum, theme: t) }
                    speaking
                case .visualizer(let kind, let driver): beside(kind, driver, speaking)
                case .none:
                    speaking
                    if let line = replyStart {
                        Text(LogText.attributed(line)).font(lfont(15)).foregroundColor(t("text")).lineLimit(1).truncationMode(.tail)
                    }
                }
            case .awaitingApproval(let r):
                HStack(spacing: 8) {
                    label("\(comms.config.name) WANTS TO USE", t("warn"))
                    if comms.approvalsWaiting > 1 { fix("+\(comms.approvalsWaiting - 1) MORE") }
                }
                Text(r.label).font(lfont(14)).foregroundColor(t("text")).lineLimit(2).truncationMode(.middle)
                    .textSelection(.enabled)
                if wordsOnly, let onOPS {
                    // The ops sub-panel shows the whole call and answers it; the side panel points there.
                    HStack(spacing: 6) {
                        LPill(theme: t, label: "EXPAND ▸", role: opsFlashing ? "alert" : "warn") { onOPS() }
                            .help("Open the ops panel: the whole call, and APPROVE or DENY")
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 2)
                } else {
                    HStack(spacing: 6) {
                        LPill(theme: t, label: "APPROVE", role: "warn", width: 84) { comms.approve() }
                        LPill(theme: t, label: "DENY", role: "pill", width: 64) { comms.deny() }
                        Spacer()
                        // In the side panel, Esc hides the panel instead.
                        if !wordsOnly { fix("ESC DENIES AND ENDS") }
                    }
                    .padding(.top, 2)
                }
            case .needsApproval(let denials):
                label("NEEDS APPROVAL", t("warn"))
                ForEach(Array(denials.prefix(3).enumerated()), id: \.offset) { _, d in
                    Text(d.label).font(lfont(13)).foregroundColor(t("text")).lineLimit(1).truncationMode(.middle)
                }
                if denials.count > 3 { fix("+\(denials.count - 3) MORE") }
                fix(DenyRules.note(for: denials, settingsPath: settingsPath, deny: DenyRules.load(workdir: comms.config.workdir)))
            case .error(let p):
                label(p.title, t("alert"))
                if let f = p.fix { fix(f) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// `.none`: no working sweep and no Esc hint, which the flyout's strip keeps.
    private var wordsOnly: Bool {
        if case .none = meters { return true }
        return false
    }

    /// The first line of her reply, while she speaks it.
    private var replyStart: String? {
        comms.exchanges.last?.dax?.split(whereSeparator: \.isNewline).first.map(String.init)
    }

    private func beside(_ kind: DaxVisualizerKind, _ driver: VizDriver, _ text: some View) -> some View {
        HStack(spacing: 10) {
            StripVisualizer(kind: kind, driver: driver, theme: theme)
            text
        }
    }

    private var settingsPath: String {
        (comms.config.workdir as NSString).abbreviatingWithTildeInPath + "/.claude/settings.json"
    }

    private func label(_ text: String, _ color: Color) -> some View {
        Text(text).font(lfont(13, 600)).tracking(1).foregroundColor(color).lineLimit(1)
    }

    private func fix(_ text: String) -> some View {
        Text(text).font(lfont(13)).foregroundColor(theme("dim")).fixedSize(horizontal: false, vertical: true)
    }
}

/// The strip's small visualizer, in a view of its own so only it redraws as the driver publishes frames.
private struct StripVisualizer: View {
    let kind: DaxVisualizerKind
    @ObservedObject var driver: VizDriver
    let theme: Theme

    var body: some View {
        DaxVisualizer(kind: kind, frame: driver.frame, theme: theme, height: VizSignal.miniHeight)
    }
}

/// A lit block sweeping back and forth along a segmented bar, while there's nothing to measure.
struct WorkingSweep: View {
    let color: Color
    let off: Color
    var segments = 20
    var period = 1.6

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { ctx in
            let p = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
            let head = (p < 0.5 ? p * 2 : (1 - p) * 2) * Double(segments - 1)
            HStack(spacing: 3) {
                ForEach(0..<segments, id: \.self) { i in
                    let d = abs(Double(i) - head)
                    RoundedRectangle(cornerRadius: 1)
                        .fill(d < 3 ? color.opacity(max(0.25, 1 - d / 3)) : off)
                }
            }
            .frame(height: 9)
        }
        .accessibilityHidden(true)
    }
}
