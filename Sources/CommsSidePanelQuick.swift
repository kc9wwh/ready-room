import SwiftUI

// The QUICK section's TERMINAL, SLACK and T3 CODE pills. The first two toggle panes stacked beside the
// side panel (Terminal above, Slack on the bottom); T3 CODE launches the external app. Each pane pill's
// color says where its pane stands — open, running minimized, or nothing running. An open pane's bridge
// leaves its pill. The Terminal's tabs hold every shell, so QUICK needs no other shell launchers.

struct QuickAccessButtons: View {
    let theme: Theme
    var status: QuickTerminalStatus = .idle
    var tabCount = 0
    var slackStatus: QuickTerminalStatus = .idle
    var t3Status: T3CodeQuickState = .notRunning
    var onQuickTerminal: () -> Void = {}
    var onSlack: () -> Void = {}
    var onT3Code: () -> Void = {}
    @Environment(\.glassLayer) private var glassLayer

    static let height: CGFloat = 26

    var body: some View {
        HStack(spacing: 0) {
            LGroup(theme: theme, items: [terminal, slack, t3Code], height: Self.height)
                .fixedSize()
                .background(alignment: .leading) { bridge }
                .background {
                    // The terminal flyout's connector arm anchors to the TERMINAL pill's midpoint.
                    GeometryReader { geo in
                        Color.clear.preference(key: TUIAnchorKey.self,
                                               value: glassLayer == .underlay
                                                   ? nil : geo.frame(in: .named(CommsSidePanelRoot.space)).midY)
                    }
                }
                .help(tooltip)
            Spacer(minLength: 0)
        }
    }

    // Typed apart: CI's compiler can't infer `78 + (cond ? 12 : 0)` as a CGFloat.
    private var terminalWidth: CGFloat { tabCount > 1 ? 90 : 78 }

    private var terminal: LGroupItem {
        LGroupItem(CommsSidePanelChrome.terminalLabel(tabs: tabCount), role: CommsSidePanelChrome.quickRole(status),
                   alwaysLit: true, width: terminalWidth) { onQuickTerminal() }
    }

    private var slack: LGroupItem {
        LGroupItem("SLACK", role: CommsSidePanelChrome.quickRole(slackStatus),
                   alwaysLit: true, width: 54) { onSlack() }
    }

    private var t3Code: LGroupItem {
        LGroupItem("T3 CODE", role: CommsSidePanelChrome.t3CodeRole(t3Status), alwaysLit: true, width: 78,
                   pulse: CommsSidePanelChrome.t3CodePulses(t3Status)) { onT3Code() }
    }

    /// The stub of the open pane(s)' bridge, from the panel's left edge in under the QUICK pills.
    /// When Slack is open (alone or stacked), the bridge runs continuously across the glass before the
    /// Terminal pill, behind it, across the gap, and into SLACK.
    @ViewBuilder
    private var bridge: some View {
        if let width = CommsSidePanelChrome.quickBridgeWidth(tui: status, slack: slackStatus, tuiWidth: terminalWidth) {
            Rectangle().fill(theme("pillNow"))
                .frame(width: width, height: LCARSSpec.bridgeHeight)
                .offset(x: -8)
        }
    }

    private var tooltip: String {
        if status == .open, slackStatus == .open { return "Terminal and Slack panes open, stacked" }
        if slackStatus == .open { return "Slack pane open. Click SLACK to minimize" }
        switch status {
        case .open: return "Terminal pane open. Click TERMINAL to minimize"
        case .minimized: return "Terminal running in the background; click TERMINAL to restore"
        case .idle:
            return slackStatus == .minimized
                ? "Slack running in the background; click SLACK to restore"
                : "Open the Terminal or Slack pane, or launch T3 Code"
        }
    }
}
