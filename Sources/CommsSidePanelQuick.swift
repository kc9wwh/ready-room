import SwiftUI

// The QUICK section's six built-in pills: TERM, SLACK and TXT toggle the panes stacked beside the side
// panel (the TUI above, the dock pane on the screen bottom — Slack and Messages share that slot), while
// CODE, WEB and FILES launch external apps. Each pane pill's color says where its pane stands — open,
// running minimized, or nothing running. An open pane's bridge leaves its pill. One row whenever the
// panel is wide enough for it (CommsSidePanelChrome.quickRowFits); narrow panels stack the launchers
// under the panes. Configured apps get their own wrapping rows below, with running/stopped colors only.
// The terminal's tab count is not drawn for now: the built-in row holds no room for it beside six pills
// (the state still mirrors it, in CommsSidePanelState).

struct QuickAccessButtons: View {
    let theme: Theme
    var status: QuickTerminalStatus = .idle
    var slackStatus: QuickTerminalStatus = .idle
    var txtStatus: QuickTerminalStatus = .idle
    var t3Status: T3CodeQuickState = .notRunning
    /// Whether the default browser is running: the WEB pill lights while it is.
    var webRunning = false
    /// Configured apps and their running states, keyed by bundle ID.
    var apps: [QuickAppConfig] = []
    var appRunning: [String: Bool] = [:]
    /// Available geometry for wrapping the custom app rows.
    var panelWidth: CGFloat = 360
    var railWidth: CGFloat = 72
    /// The panel is too narrow for the one row: the launchers move to a second row under the panes.
    var compact = false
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
        VStack(alignment: .leading, spacing: CommsSidePanelChrome.quickGap) {
            paneRow
            if compact { launcherRow }
            customAppRows
        }
    }

    /// The panes' row, carrying the bridge, the dock arms' anchor and the row's tooltip. In the compact
    /// layout TXT joins it, so the bridge still reaches the open dock's pill.
    private var paneRow: some View {
        HStack(spacing: 0) {
            LGroup(theme: theme, items: compact ? [terminal, slack, txt] : allItems, height: Self.height)
                .fixedSize()
                .background(alignment: .leading) { bridge }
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
        .padding(.leading, paneInset)
    }

    private var launcherRow: some View {
        HStack(spacing: 0) {
            LGroup(theme: theme, items: [t3Code, web, files], height: Self.height)
                .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.leading, launcherInset)
    }

    private var allItems: [LGroupItem] { [terminal, slack, t3Code, web, files, txt] }

    private var builtInPaneRowWidth: CGFloat {
        compact ? CommsSidePanelChrome.quickCompactPaneRowWidth : CommsSidePanelChrome.quickRowWidth
    }

    private var paneInset: CGFloat {
        CommsSidePanelChrome.quickRowInset(rowWidth: builtInPaneRowWidth, panelWidth: panelWidth,
                                            railWidth: railWidth)
    }

    private var launcherInset: CGFloat {
        CommsSidePanelChrome.quickRowInset(rowWidth: CommsSidePanelChrome.quickCompactLauncherRowWidth,
                                            panelWidth: panelWidth, railWidth: railWidth)
    }

    /// Additional launchers stay below the built-ins so TXT's fixed bridge offset remains valid.
    @ViewBuilder
    private var customAppRows: some View {
        let rows = CommsSidePanelChrome.quickAppRows(apps, panelWidth: panelWidth, railWidth: railWidth)
        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
            HStack(spacing: 0) {
                LGroup(theme: theme, items: row.map(quickApp), height: Self.height)
                    .fixedSize()
                Spacer(minLength: 0)
            }
            .padding(.leading, CommsSidePanelChrome.quickAppRowInset(count: row.count, panelWidth: panelWidth,
                                                                     railWidth: railWidth))
            .help("Launch or front an app; click its pill while the app is in front to minimize it")
        }
    }

    private func quickApp(_ app: QuickAppConfig) -> LGroupItem {
        LGroupItem(app.label, role: CommsSidePanelChrome.quickAppRole(running: appRunning[app.bundleID] == true),
                   alwaysLit: true, width: CommsSidePanelChrome.quickCustomAppWidth) { onQuickApp(app.bundleID) }
    }

    private var terminal: LGroupItem {
        LGroupItem("TERM", role: CommsSidePanelChrome.quickRole(status), alwaysLit: true,
                   width: CommsSidePanelChrome.quickTermWidth) { onQuickTerminal() }
    }

    private var slack: LGroupItem {
        LGroupItem("SLACK", role: CommsSidePanelChrome.quickRole(slackStatus), alwaysLit: true,
                   width: CommsSidePanelChrome.quickSlackWidth) { onSlack() }
    }

    private var t3Code: LGroupItem {
        LGroupItem("CODE", role: CommsSidePanelChrome.t3CodeRole(t3Status), alwaysLit: true,
                   width: CommsSidePanelChrome.quickCodeWidth,
                   pulse: CommsSidePanelChrome.t3CodePulses(t3Status)) { onT3Code() }
    }

    private var web: LGroupItem {
        LGroupItem("WEB", role: CommsSidePanelChrome.webRole(running: webRunning), alwaysLit: true,
                   width: CommsSidePanelChrome.quickWebWidth) { onWeb() }
    }

    private var files: LGroupItem {
        LGroupItem("FILES", role: CommsSidePanelChrome.filesRole, alwaysLit: true,
                   width: CommsSidePanelChrome.quickFilesWidth) { onFiles() }
    }

    private var txt: LGroupItem {
        LGroupItem("TXT", role: CommsSidePanelChrome.quickRole(txtStatus), alwaysLit: true,
                   width: CommsSidePanelChrome.quickTxtWidth) { onTxt() }
    }

    /// The stub of the open pane(s)' bridge, from the panel's left edge in under the QUICK pills.
    /// When a dock is open, the bridge runs continuously across the glass, behind the pills, and 8pt
    /// into the dock's pill — SLACK near the row's start, TXT at its far end (or, compact, beside it).
    /// The row's centered inset extends the stub leftward so it still starts at the panel's edge.
    @ViewBuilder
    private var bridge: some View {
        if let width = CommsSidePanelChrome.quickBridgeWidth(tui: status, slack: slackStatus, txt: txtStatus,
                                                             tuiWidth: CommsSidePanelChrome.quickTermWidth,
                                                             txtOffset: txtOffset) {
            Rectangle().fill(theme("pillNow"))
                .frame(width: width + paneInset, height: LCARSSpec.bridgeHeight)
                .offset(x: -8 - paneInset)
        }
    }

    /// TXT's left edge in the current layout: the one row's far end, or beside SLACK when compact.
    private var txtOffset: CGFloat {
        guard compact else { return CommsSidePanelChrome.quickTxtOffset }
        return CommsSidePanelChrome.quickTermWidth + CommsSidePanelChrome.quickGap
            + CommsSidePanelChrome.quickSlackWidth + CommsSidePanelChrome.quickGap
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
