import SwiftUI

// The COMMS flyout's drawing: an LCARS panel whose rail takes the state's color, the conversation so far,
// and a strip that shows the mic level, a working sweep, her voice's spectrum, a tool waiting for your
// APPROVE or DENY, or what went wrong.

struct CommsFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var comms: CommsModel
    @ObservedObject var state: CommsFlyoutState
    let spectrum: SpectrumMonitor

    var body: some View {
        GeometryReader { _ in
            let s = state.scale
            let r = state.panelRect
            // Reaches back to the flyout window's left edge, which is the COMMS row's right edge.
            let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: r.minX / s)
            ZStack(alignment: .topLeading) {
                Color.clear
                CommsPanel(model: model, comms: comms, spectrum: spectrum, arm: arm, contentShown: state.phase == .open)
                    .flyoutScaled(size: r.size, scale: s)
                    .modifier(FlyoutGrow(phase: state.phase, rect: r, anchorY: state.anchorY, scale: s))
            }
            .animation(.easeInOut(duration: 0.25), value: state.panelRect)
        }
        .environment(\.colorScheme, .dark)
    }
}

struct CommsPanel: View {
    @ObservedObject var model: Model
    @ObservedObject var comms: CommsModel
    let spectrum: SpectrumMonitor
    var arm: TodoArm? = nil
    var contentShown = true

    var body: some View {
        let t = model.theme
        TodoPanelFrame(theme: t, cfg: model.cfg, title: "COMMS · \(comms.config.name)",
                       footer: comms.hotkeyHint.map { "HOLD \($0) TO TALK" } ?? "CLICK TALK TO TALK",
                       arm: arm, contentShown: contentShown, railOverride: commsHex(comms.state, t),
                       pinned: comms.pinned, togglePin: { comms.pinned.toggle() }, close: { comms.close() }) {
            VStack(alignment: .leading, spacing: 8) {
                CommsLog(theme: t, exchanges: comms.exchanges, name: comms.config.name, hint: comms.hotkeyHint)
                    .frame(maxHeight: .infinity)
                Rectangle().fill(t("lineDim")).frame(height: 2)
                CommsStrip(theme: t, comms: comms, spectrum: spectrum)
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
                                entry("YOU", e.you, label: t("dim"), text: t("labelHi"))
                                if let reply = e.dax {
                                    entry(name, reply, label: t("accent"), text: t("text"))
                                }
                            }
                            .id(e.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .defaultScrollAnchor(.bottom)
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
            Text(who).font(lfont(12, 600)).tracking(1).foregroundColor(label)
                .frame(width: 34, alignment: .leading)
            Text(said).font(lfont(15)).foregroundColor(text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

/// What's happening now, under the conversation.
struct CommsStrip: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    let spectrum: SpectrumMonitor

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
                Meter(percent: Double(comms.level) * 100, color: Color(hex: hex), off: t("dim").opacity(0.28), segments: 20)
                label("LISTENING · RELEASE OR CLICK SEND", Color(hex: hex))
            case .transcribing:
                WorkingSweep(color: t("info"), off: t("dim").opacity(0.28))
                label("TRANSCRIBING", t("info"))
            case .working:
                WorkingSweep(color: t("info"), off: t("dim").opacity(0.28))
                if let since = comms.workingSince {
                    TimelineView(.periodic(from: since, by: 1)) { ctx in
                        label("WORKING · \(elapsedText(ctx.date.timeIntervalSince(since)))", t("info"))
                    }
                } else {
                    label("WORKING", t("info"))
                }
            case .speaking:
                SpectrumBars(spectrum: spectrum, theme: t)
                label("\(comms.config.name) SPEAKING", t("info"))
            case .awaitingApproval(let r):
                HStack(spacing: 8) {
                    label("\(comms.config.name) WANTS TO USE", t("warn"))
                    if comms.approvalsWaiting > 1 { fix("+\(comms.approvalsWaiting - 1) MORE") }
                }
                Text(r.label).font(lfont(14)).foregroundColor(t("text")).lineLimit(2).truncationMode(.middle)
                    .textSelection(.enabled)
                HStack(spacing: 6) {
                    TodoPill(theme: t, label: "APPROVE", hex: t.hexValue("warn"), on: true, width: 84) { comms.approve() }
                    TodoPill(theme: t, label: "DENY", hex: t.hexValue("pill"), on: true, width: 64) { comms.deny() }
                    Spacer()
                    fix("ESC DENIES AND ENDS")
                }
                .padding(.top, 2)
            case .needsApproval(let denials):
                label("NEEDS APPROVAL", t("warn"))
                ForEach(Array(denials.prefix(3).enumerated()), id: \.offset) { _, d in
                    Text(d.label).font(lfont(13)).foregroundColor(t("text")).lineLimit(1).truncationMode(.middle)
                }
                if denials.count > 3 { fix("+\(denials.count - 3) MORE") }
                fix("Allow it in \(settingsPath), or run it in Claude Code")
            case .error(let p):
                label(p.title, t("alert"))
                if let f = p.fix { fix(f) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
