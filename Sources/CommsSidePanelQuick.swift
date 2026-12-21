import SwiftUI

// The QUICK section's built-in pills: TERM, SLACK and TXT toggle the panes stacked beside the side
// panel (the TUI above, the dock pane on the screen bottom — Slack and Messages share that slot), while
// CODE, WEB and FILES launch external apps. Each pane pill's color says where its pane stands — open,
// running minimized, or nothing running. An open pane's bridge leaves its pill. All pills share one
// width and wrap into balanced rows based on the COMMS bar width: at least four per row, up to six as
// the panel widens. Configured apps follow the built-ins with running/stopped colors only. The terminal's
// tab count is not drawn for now (the state still mirrors it, in CommsSidePanelState).

struct QuickAccessButtons: View {
    let theme: Theme
    var status: QuickTerminalStatus = .idle
    var slackStatus: QuickTerminalStatus = .idle
    var txtStatus: QuickTerminalStatus = .idle
    /// Unread states for the dock pane pills: blink warn while the pane is not open.
    var slackUnread = false
    var txtUnread = false
    var t3Status: T3CodeQuickState = .notRunning
    /// Whether the default browser is running: the WEB pill lights while it is.
    var webRunning = false
    /// Configured apps and their running states, keyed by bundle ID.
    var apps: [QuickAppConfig] = []
    var appRunning: [String: Bool] = [:]
    /// Available geometry for sizing and wrapping the pill grid.
    var panelWidth: CGFloat = 360
    var railWidth: CGFloat = 72
    /// While the side panel window is ordered out, stop the pulse timeline so hidden pills don't redraw.
    var onScreen = true
    var onQuickTerminal: () -> Void = {}
    var onSlack: () -> Void = {}
    var onTxt: () -> Void = {}
    var onT3Code: () -> Void = {}
    var onWeb: () -> Void = {}
    var onFiles: () -> Void = {}
    var onQuickApp: (String) -> Void = { _ in }
    @Environment(\.glassLayer) private var glassLayer

    static let height: CGFloat = 26

    var body: some View {
        let rows = CommsSidePanelChrome.quickRows(allItems, panelWidth: panelWidth, railWidth: railWidth)
        VStack(alignment: .leading, spacing: CommsSidePanelChrome.quickGap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index == 0 {
                    paneRow(row)
                } else {
                    launcherRow(row)
                }
            }
        }
    }

    /// The first row always starts with TERM, SLACK and TXT, carrying the bridge, the dock arms'
    /// anchor and the panes' tooltip. Extra launchers may share this row when the bar is wide.
    private func paneRow(_ items: [LGroupItem]) -> some View {
        let inset = rowInset(count: items.count)
        return HStack(spacing: 0) {
            LGroup(theme: theme, items: items, height: Self.height)
                .fixedSize()
                .background(alignment: .leading) { bridge(inset: inset) }
                .background {
                    // The dock panes' connector arms anchor to the QUICK row's midpoint.
                    GeometryReader { geo in
                        Color.clear.preference(key: TUIAnchorKey.self,
                                               value: glassLayer == .underlay
                                                   ? nil : geo.frame(in: .named(CommsSidePanelRoot.space)).midY)
                    }
                }
                .help(tooltip)
            Spacer(minLength: 0)
        }
        .padding(.leading, inset)
    }

    private func launcherRow(_ items: [LGroupItem]) -> some View {
        HStack(spacing: 0) {
            LGroup(theme: theme, items: items, height: Self.height)
                .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.leading, rowInset(count: items.count))
        .help("Launch or front an app; click its pill while the app is in front to minimize it")
    }

    private var pillWidth: CGFloat {
        CommsSidePanelChrome.quickPillWidth(panelWidth: panelWidth, railWidth: railWidth)
    }

    private func rowInset(count: Int) -> CGFloat {
        CommsSidePanelChrome.quickRowInset(count: count, panelWidth: panelWidth, railWidth: railWidth)
    }

    /// Built-ins keep the pane toggles together first, then the launchers, then configured apps.
    private var allItems: [LGroupItem] {
        [terminal, slack, txt, t3Code, web, files] + apps.map(quickApp)
    }

    private func item(_ label: String, role: String, pulse: Bool = false,
                      action: @escaping () -> Void) -> LGroupItem {
        LGroupItem(label, role: role, alwaysLit: true, width: pillWidth,
                   textPadding: CommsSidePanelChrome.quickPillTextPadding, pulse: pulse, action: action)
    }

    private func quickApp(_ app: QuickAppConfig) -> LGroupItem {
        item(app.label, role: CommsSidePanelChrome.quickAppRole(running: appRunning[app.bundleID] == true)) {
            onQuickApp(app.bundleID)
        }
    }

    private var terminal: LGroupItem {
        item("TERM", role: CommsSidePanelChrome.quickRole(status)) { onQuickTerminal() }
    }

    private var slack: LGroupItem {
        item("SLACK",
             role: CommsSidePanelChrome.dockRole(slackStatus, unread: slackUnread),
             pulse: onScreen && CommsSidePanelChrome.dockPulses(slackStatus, unread: slackUnread)) { onSlack() }
    }

    private var t3Code: LGroupItem {
        item("CODE", role: CommsSidePanelChrome.t3CodeRole(t3Status),
             pulse: onScreen && CommsSidePanelChrome.t3CodePulses(t3Status)) { onT3Code() }
    }

    private var web: LGroupItem {
        item("WEB", role: CommsSidePanelChrome.webRole(running: webRunning)) { onWeb() }
    }

    private var files: LGroupItem {
        item("FILES", role: CommsSidePanelChrome.filesRole) { onFiles() }
    }

    private var txt: LGroupItem {
        item("TXT",
             role: CommsSidePanelChrome.dockRole(txtStatus, unread: txtUnread),
             pulse: onScreen && CommsSidePanelChrome.dockPulses(txtStatus, unread: txtUnread)) { onTxt() }
    }

    /// The stub of the open pane(s)' bridge, from the panel's left edge in under the QUICK pills.
    /// When a dock is open, the bridge runs continuously across the glass, behind the pills, and 8pt
    /// into the dock's pill — SLACK after TERM, TXT after SLACK. The row's centered inset extends the
    /// stub leftward so it still starts at the panel's edge.
    @ViewBuilder
    private func bridge(inset: CGFloat) -> some View {
        if let width = CommsSidePanelChrome.quickBridgeWidth(tui: status, slack: slackStatus, txt: txtStatus,
                                                             tuiWidth: pillWidth,
                                                             txtOffset: txtOffset) {
            Rectangle().fill(theme("pillNow"))
                .frame(width: width + inset, height: LCARSSpec.bridgeHeight)
                .offset(x: -8 - inset)
        }
    }

    /// TXT is always the third pill in the first row (TERM, SLACK, TXT).
    private var txtOffset: CGFloat {
        2 * (pillWidth + CommsSidePanelChrome.quickGap)
    }

    private var tooltip: String {
        if status == .open, slackStatus == .open { return "Terminal and Slack panes open, stacked" }
        if slackStatus == .open { return "Slack pane open. Click SLACK to minimize" }
        if txtStatus == .open { return "Messages pane open. Click TXT to minimize" }
        switch status {
        case .open: return "Terminal pane open. Click TERM to minimize"
        case .minimized: return "Terminal running in the background; click TERM to restore"
        case .idle:
            if slackStatus == .minimized { return "Slack running in the background; click SLACK to restore" }
            if txtStatus == .minimized { return "Messages running in the background; click TXT to restore" }
            return apps.isEmpty ? "Open a pane, or launch T3 Code, the browser or Finder"
                : "Open a pane, or launch a built-in or configured app"
        }
    }
}
