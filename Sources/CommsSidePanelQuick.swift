import SwiftUI

// The QUICK section's TUI and SLACK pills: toggles for the two panes stacked beside the side panel
// (TUI above, Slack on the bottom). Each pill's color says where its pane stands — open, running
// minimized, or nothing running. An open pane's bridge leaves its pill. The pane's tabs hold every
// shell, so QUICK needs no other launchers.

struct QuickAccessButtons: View {
    let theme: Theme
    var status: QuickTerminalStatus = .idle
    var tabCount = 0
    var slackStatus: QuickTerminalStatus = .idle
    var onQuickTerminal: () -> Void = {}
    var onSlack: () -> Void = {}
    @Environment(\.glassLayer) private var glassLayer

    static let height: CGFloat = 26

    var body: some View {
        HStack(spacing: 0) {
            LGroup(theme: theme, items: [tui, slack], height: Self.height)
                .fixedSize()
                .background(alignment: .leading) { bridge }
                .background {
                    // The terminal flyout's connector arm anchors to the TUI pill's midpoint.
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

    // Typed apart: CI's compiler can't infer `48 + (cond ? 14 : 0)` as a CGFloat.
    private var tuiWidth: CGFloat { tabCount > 1 ? 62 : 48 }

    private var tui: LGroupItem {
        LGroupItem(CommsSidePanelChrome.tuiLabel(tabs: tabCount), role: CommsSidePanelChrome.quickRole(status),
                   alwaysLit: true, width: tuiWidth) { onQuickTerminal() }
    }

    private var slack: LGroupItem {
        LGroupItem("SLACK", role: CommsSidePanelChrome.quickRole(slackStatus),
                   alwaysLit: true, width: 54) { onSlack() }
    }

    /// The stub of each open pane's bridge, from the panel's left edge in under its pill. Both panes
    /// can be open stacked (TUI above Slack), so both stubs can show; the pills share one row, so the
    /// terminal's anchor midpoint serves the Slack pane's bridge too.
    @ViewBuilder
    private var bridge: some View {
        if status == .open {
            Rectangle().fill(theme("pillNow"))
                .frame(width: 20, height: LCARSSpec.bridgeHeight)
                .offset(x: -8)
        }
        if slackStatus == .open {
            Rectangle().fill(theme("pillNow"))
                .frame(width: 20, height: LCARSSpec.bridgeHeight)
                .offset(x: tuiWidth + 4 - 8)
        }
    }

    private var tooltip: String {
        if status == .open, slackStatus == .open { return "TUI and Slack panes open, stacked" }
        if slackStatus == .open { return "Slack pane open. Click SLACK to minimize" }
        switch status {
        case .open: return "TUI pane open. Click TUI to minimize"
        case .minimized: return "TUI running in the background; click TUI to restore"
        case .idle:
            return slackStatus == .minimized
                ? "Slack running in the background; click SLACK to restore"
                : "Open the TUI or Slack pane"
        }
    }
}
