import AppKit
import Combine
import SwiftUI

// The COMMS section. Like TASKS, the panel only leaves a gap; the TALK button and the status line are drawn
// in a small click-taking window laid over it, so the rest of the panel stays click-through. The flyout
// (CommsFlyout.swift) grows out of the TALK button.

enum CommsMetrics {
    static let height: CGFloat = 24
    static let talkWidth: CGFloat = 64
    /// Where the connector bar leaves the TALK pill, from the slot's left edge.
    static let barStart: CGFloat = 30
    /// Scale-1 size of the flyout panel.
    static let panelSize = CGSize(width: 380, height: 320)
}

/// Reports where the COMMS section left room for its button.
struct CommsSlotFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

/// The empty, correctly sized gap in the panel.
struct CommsSlot: View {
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: CommsMetrics.height)
            .background(GeometryReader { g in
                Color.clear.preference(key: CommsSlotFrame.self, value: g.frame(in: .named(RootView.space)))
            })
    }
}

/// Theme role for each state: the TALK connector and the flyout's rail take it, so a glance says what she's doing.
func commsRole(_ state: CommsState) -> String {
    switch state {
    case .standby: return "railCore"
    case .listening: return "accent"
    case .transcribing, .working: return "pillNext"
    case .speaking: return "info"
    case .awaitingApproval, .needsApproval: return "warn"
    case .error: return "alert"
    }
}

func commsHex(_ state: CommsState, _ t: Theme) -> String { t.hexValue(commsRole(state)) }

/// The TALK button, then a status line that shows or hides the conversation.
struct CommsRow: View {
    @ObservedObject var model: Model
    @ObservedObject var comms: CommsModel
    @ObservedObject var flyout: CommsFlyoutState
    @ObservedObject var missions: MissionControl

    static let lightPeriod = 0.6

    var body: some View {
        let t = model.theme
        // In panel mode she's on the right edge: no connector, and the status line always shows.
        let panelMode = comms.isPanelMode
        PopoutObserver(popouts: model.popouts) {
            let flashing = model.popouts.isFlashing(.comms)
            let stub = model.popouts.connector(for: .comms) == .stubAndCap
            let barOut = !panelMode && flyout.phase != .closed
            HStack(spacing: 8) {
                talkButton(t, flashing: flashing)
                Button { comms.togglePanel() } label: {
                    HStack(spacing: 6) {
                        status(t).frame(maxWidth: .infinity, alignment: .leading)
                        if let hint = comms.hotkeyHint {
                            Text(hint).font(lfont(12)).tracking(0.8).foregroundColor(t("dim")).fixedSize()
                        }
                    }
                    // Hidden under the connector while the flyout is out, but still takes the click that puts it away.
                    .opacity(barOut && !stub ? 0 : 1)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressDim())
                .help(panelMode ? "Show/Hide \(comms.config.name.capitalized)'s panel"
                                : comms.isOpen ? "Hide the conversation" : "Show the conversation")
                if showsLight { missionLight(t) }
            }
            .frame(height: CommsMetrics.height)
            .modifier(Halo())
            // Outside the text shadow, so it's shaded exactly like the flyout's half.
            .background(alignment: .topLeading) {
                if !panelMode { connector(t, out: barOut, stub: stub) }
            }
            .background(clickCatcher)
        }
    }

    /// A card wants Josh and he can't see it: the side panel is put away, or Dax lives in the flyout.
    private var showsLight: Bool {
        missions.needsAttention && (!comms.isPanelMode || !comms.isOpen)
    }

    private func missionLight(_ t: Theme) -> some View {
        Button { comms.onOpenMissions?() } label: {
            TimelineView(.periodic(from: .now, by: Self.lightPeriod)) { ctx in
                Circle().fill(t("warn"))
                    .frame(width: 10, height: 10)
                    .opacity(Int(ctx.date.timeIntervalSinceReferenceDate / Self.lightPeriod) % 2 == 0 ? 1 : 0.35)
            }
            .frame(width: 18, height: CommsMetrics.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .help("An away mission needs you. Show the cards")
    }

    private func talkButton(_ t: Theme, flashing: Bool) -> some View {
        let listening = comms.state == .listening
        // While she's busy, TALK cuts her off and listens; only a question waiting for APPROVE or DENY blocks it.
        let blocked = !listening && !comms.canTalk
        let role = flashing ? "alert" : listening ? "accent" : blocked ? "pill" : "pillNext"
        let name = comms.config.name.capitalized
        return LPill(theme: t, label: listening ? "SEND" : "TALK", role: role, lit: true,
                     height: 21, width: CommsMetrics.talkWidth, enabled: !blocked) {
            comms.toggle()
        }
        .help(listening ? "Send" : comms.state.isBusy ? "Cut in: stop \(name) and talk" : "Talk to \(name)")
    }

    @ViewBuilder
    private func status(_ t: Theme) -> some View {
        let name = comms.config.name
        switch comms.state {
        case .standby:
            if let n = comms.notice {
                line(n, t("accent"))
            } else if let n = comms.standbyNote {
                line(n, t("warn"))
            } else {
                line("\(name) STANDING BY", t("dim"))
            }
        case .listening: line("LISTENING", t("accent"))
        case .transcribing: line("TRANSCRIBING", t("info"))
        case .working:
            let doing = comms.activity ?? "WORKING"
            if let since = comms.workingSince {
                TimelineView(.periodic(from: since, by: 1)) { ctx in
                    line("\(doing) \(elapsedText(ctx.date.timeIntervalSince(since)))", t("info"))
                }
            } else {
                line(doing, t("info"))
            }
        case .speaking: line("\(name) SPEAKING", t("info"))
        case .awaitingApproval: line("AWAITING APPROVAL", t("warn"))
        case .needsApproval: line("NEEDS APPROVAL", t("warn"))
        case .error(let p): line(p.title, t("alert"))
        }
    }

    private func line(_ text: String, _ color: Color) -> some View {
        Text(text).font(lfont(14)).tracking(0.8).foregroundColor(color).lineLimit(1).truncationMode(.tail)
    }

    /// The bar to the flyout, from inside the TALK pill (which sits on top of it) to the slot's right edge,
    /// or a 14-pt rounded stub at the right edge when shifted/detached in an outer lane.
    private func connector(_ t: Theme, out: Bool, stub: Bool) -> some View {
        GeometryReader { g in
            let start = CommsMetrics.barStart
            if out {
                if stub {
                    LSegmentShape(first: false, last: true, radius: FlyoutWindow.barHeight / 2)
                        .fill(Color(hex: commsHex(comms.state, t)))
                        .frame(width: 14, height: FlyoutWindow.barHeight)
                        .modifier(Raised())
                        .offset(x: max(0, g.size.width - 14),
                                y: (CommsMetrics.height - FlyoutWindow.barHeight) / 2)
                } else {
                    Rectangle().fill(Color(hex: commsHex(comms.state, t)))
                        .frame(width: max(0, g.size.width - start + 4), height: FlyoutWindow.barHeight)
                        .modifier(Raised())
                        .offset(x: start, y: (CommsMetrics.height - FlyoutWindow.barHeight) / 2)
                }
            }
        }
    }
}

/// "0:07", "1:42", "12:05".
func elapsedText(_ seconds: TimeInterval) -> String {
    let s = max(0, Int(seconds))
    return "\(s / 60):\(String(format: "%02d", s % 60))"
}

/// The row at the panel's `layout.scale`, sized to the slot, with room for shadows except on the right.
struct ScaledCommsRow: View {
    @ObservedObject var model: Model
    let comms: CommsModel
    let flyout: CommsFlyoutState
    let missions: MissionControl

    var body: some View {
        let s = CGFloat(model.cfg.scale)
        let w = model.commsSlotFrame?.width ?? 0
        let pad = TodoMetrics.shadowRoom
        CommsRow(model: model, comms: comms, flyout: flyout, missions: missions)
            .frame(width: w, height: CommsMetrics.height)
            .padding(.leading, pad).padding(.vertical, pad)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: (w + pad) * s, height: (CommsMetrics.height + pad * 2) * s, alignment: .topLeading)
    }
}

/// Keeps the COMMS row's window over the gap in the panel, and tells the flyout where the TALK button is.
@MainActor
final class CommsSlotWindow {
    private let model: Model
    private let panel: NSPanel
    private var watch: AnyCancellable?
    weak var host: NSWindow?
    /// Called after the row moves, so the flyout and the side panel can follow. CommsController owns it.
    var onMove: (() -> Void)?

    init(model: Model, comms: CommsModel, flyout: CommsFlyoutState, missions: MissionControl) {
        self.model = model
        panel = makeDesktopOverlayPanel(size: CGSize(width: 300, height: CommsMetrics.height),
                                        content: ScaledCommsRow(model: model, comms: comms, flyout: flyout, missions: missions))
        // @Published fires before the value is stored, so use the value handed over, on the next turn.
        watch = model.$commsSlotFrame.removeDuplicates().sink { [weak self] frame in
            DispatchQueue.main.async { self?.place(frame) }
        }
    }

    func place() { place(model.commsSlotFrame) }

    private func place(_ slot: CGRect?) {
        guard let host, let slot, model.showComms else {
            panel.orderOut(nil)
            onMove?()
            return
        }
        let s = CGFloat(model.cfg.scale)
        let h = host.frame
        let pad = TodoMetrics.shadowRoom * s
        // Panel coordinates run top-down; screen coordinates run bottom-up.
        panel.setFrame(NSRect(x: h.minX + slot.minX * s - pad, y: h.maxY - (slot.minY + CommsMetrics.height) * s - pad,
                              width: slot.width * s + pad, height: CommsMetrics.height * s + pad * 2), display: true)
        panel.orderFrontRegardless()
        onMove?()
    }

    /// The row on screen (the window less its shadow room), or nil while COMMS is hidden.
    var frame: CGRect? {
        guard panel.isVisible else { return nil }
        let pad = TodoMetrics.shadowRoom * CGFloat(model.cfg.scale)
        let f = panel.frame
        return CGRect(x: f.minX + pad, y: f.minY + pad, width: f.width - pad, height: f.height - pad * 2)
    }
}
