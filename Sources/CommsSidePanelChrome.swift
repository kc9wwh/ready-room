import CoreGraphics
import Foundation

// The COMMS side panel's words, codes and bar segments, kept out of the views so they can be tested
// without SwiftUI. The look they feed is in docs/design/lcars-r2.md.

/// Each away mission status's pill color.
func awayRole(_ status: AwayStatus) -> String {
    switch status {
    case .running: return "pillNext"
    case .waiting: return "warn"
    case .done, .ended: return "dim"
    case .fault: return "alert"
    case .queued, .interrupted: return "labelHi"
    }
}

enum CommsSidePanelChrome {
    /// The COMMS log's who-labels; the debrief's log uses the same width.
    static let logWhoWidth: CGFloat = 48
    /// The shortest a rail panel gets beside an elbow, so its code and label fit.
    static let railPanelMinimum: CGFloat = 44

    /// A rail panel's code: the section's number, then a four-digit count. "09-0005".
    static func railCode(_ section: Int, count: Int) -> String {
        String(format: "%02d-%04d", section, min(9999, max(0, count)))
    }

    /// The top frame's code: when the channel opened, as "0814".
    static func headerCode(opened: Date?, calendar: Calendar = .current) -> String {
        guard let opened else { return "0000" }
        return ColumnChrome.clockDigits(opened, calendar: calendar)
    }

    static func awayTeamsLine(teams: Int, debriefsOpen: Int) -> String {
        "\(teams) AWAY \(teams == 1 ? "TEAM" : "TEAMS") · \(debriefsOpen) \(debriefsOpen == 1 ? "DEBRIEF" : "DEBRIEFS") OPEN"
    }

    // MARK: Bars, from the elbow outward

    /// The top frame's bottom bar, after its HIDE and POP OUT buttons.
    static func headerBar(name: String) -> [LBarSegment] {
        [LBarSegment("COMMS · \(name.uppercased())", role: "railTop")]
    }

    /// The main frame's top bar: the voice service's state at the elbow, then two short blocks.
    static func voiceBar(offline: Bool) -> [LBarSegment] {
        [LBarSegment("VOICE · MLX \(offline ? "OFFLINE" : "ONLINE")", role: "railCore"),
         LBarSegment("", role: "railAgenda", width: 36),
         LBarSegment("", role: "accent", width: 20)]
    }

    /// The main frame's bottom bar: the stardate at the elbow, then her module.
    static func bottomBar(name: String, stardate: String) -> [LBarSegment] {
        [LBarSegment("STARDATE \(stardate)", role: "railAgenda"),
         LBarSegment("\(name.uppercased()) · COMMS", role: "railAtmos", width: 92)]
    }

    /// A right rail's bar as drawn left to right: the segments reversed, the one at the elbow last and
    /// in the elbow's color.
    static func rightRailBar(_ segments: [LBarSegment], elbowHex: String) -> [LBarSegment] {
        LCARSFrameBar.resolve(segments, elbowHex: elbowHex).reversed()
    }

    /// An RSection's least height, so an elbow's 66 and a rail panel both fit.
    static func sectionMinHeight(topElbow: Bool, bottomElbow: Bool) -> CGFloat {
        let elbows = CGFloat((topElbow ? 1 : 0) + (bottomElbow ? 1 : 0))
        guard elbows > 0 else { return 0 }
        return elbows * LCARSElbow.height + railPanelMinimum
    }

    // MARK: Mission cards

    /// A live card's age: "12M", "1H 15M".
    static func missionAge(minutes: Int) -> String {
        let m = max(0, minutes)
        return m < 60 ? "\(m)M" : "\(m / 60)H \(m % 60)M"
    }

    /// A waiting card's ask: the tool in capitals, and the file a path points at or the command whole.
    static func waitLine(tool: String, detail: String?) -> (tool: String, detail: String?) {
        let name = ToolLabel.name(tool)
        guard let detail, !detail.isEmpty else { return (name, nil) }
        let isPath = !detail.contains(" ") && detail.contains("/")
        return (name, isPath ? (detail as NSString).lastPathComponent : detail)
    }

    /// A finished card's link pills: each label's first word, no arrows.
    static func linkLabels(_ links: [MissionLink]) -> [String] { links.map(\.shortLabel) }

    // MARK: QUICK and SYS

    /// The Terminal pill's color: open, running minimized, or nothing running.
    static func quickRole(_ status: QuickTerminalStatus) -> String {
        switch status {
        case .open: return "pillNow"
        case .minimized: return "pillNext"
        case .idle: return "pillAllDay"
        }
    }

    /// The FILES pill is always lit like a running app: Finder is always running.
    static let filesRole = "pillNext"

    /// The WEB pill lights like a running app when the default browser is up, dark when it isn't.
    static func webRole(running: Bool) -> String { quickAppRole(running: running) }

    /// A custom app has no app-specific attention states: running is lit, stopped is dark.
    static func quickAppRole(running: Bool) -> String { running ? "pillNext" : "pillAllDay" }

    /// The T3 CODE pill's color: running, approval needed, fault, or a fresh completion.
    static func t3CodeRole(_ state: T3CodeQuickState) -> String {
        switch state {
        case .notRunning: return "pillAllDay"
        case .running: return "pillNext"
        case .approval: return "accent"
        case .fault: return "alert"
        case .done: return "ok"
        }
    }

    /// The QUICK row's fixed pill widths, in order (TERM, SLACK, CODE, WEB, FILES, TXT), and the gap
    /// between them: they hug their labels with a few points of slack and never grow with state, so
    /// the row keeps its place. The fit test below agrees with what the view draws.
    static let quickTermWidth: CGFloat = 46
    static let quickSlackWidth: CGFloat = 54
    static let quickCodeWidth: CGFloat = 46
    static let quickWebWidth: CGFloat = 40
    static let quickFilesWidth: CGFloat = 46
    static let quickTxtWidth: CGFloat = 36
    static let quickGap: CGFloat = 4

    /// The one-row QUICK section's width: six pills plus five gaps.
    static var quickRowWidth: CGFloat {
        quickTermWidth + quickSlackWidth + quickCodeWidth + quickWebWidth + quickFilesWidth + quickTxtWidth
            + 5 * quickGap
    }

    /// TXT's left edge in the one-row section: the five pills before it plus their gaps.
    static var quickTxtOffset: CGFloat {
        quickTermWidth + quickGap + quickSlackWidth + quickGap + quickCodeWidth + quickGap
            + quickWebWidth + quickGap + quickFilesWidth + quickGap
    }

    /// The width available to QUICK content: the panel minus its rail and the section's 8pt leading
    /// and 24pt trailing insets.
    static func quickContentWidth(panelWidth: CGFloat, railWidth: CGFloat) -> CGFloat {
        max(0, panelWidth - railWidth - 8 - LCARSSpec.contentInset)
    }

    /// Whether the six QUICK pills fit one row at a panel's width, against the row's fixed width.
    /// Narrower panels fall back to two rows of three (QuickAccessButtons.compact).
    static func quickRowFits(panelWidth: CGFloat, railWidth: CGFloat) -> Bool {
        quickContentWidth(panelWidth: panelWidth, railWidth: railWidth) >= quickRowWidth
    }

    /// The two built-in rows when the panel is compact: the panes' row and the launchers' row.
    static var quickCompactPaneRowWidth: CGFloat {
        quickTermWidth + quickGap + quickSlackWidth + quickGap + quickTxtWidth
    }
    static var quickCompactLauncherRowWidth: CGFloat {
        quickCodeWidth + quickGap + quickWebWidth + quickGap + quickFilesWidth
    }

    /// Leading inset that centers a fixed-width QUICK row in the content width.
    static func quickRowInset(rowWidth: CGFloat, panelWidth: CGFloat, railWidth: CGFloat) -> CGFloat {
        max(0, (quickContentWidth(panelWidth: panelWidth, railWidth: railWidth) - rowWidth) / 2)
    }

    /// Custom apps use their own fixed-width rows, leaving the built-in row and its TXT bridge untouched.
    static let quickCustomAppWidth: CGFloat = 80

    /// Packs custom apps into rows that fit the same content width as the built-in QUICK row.
    static func quickAppRows(_ apps: [QuickAppConfig], panelWidth: CGFloat,
                             railWidth: CGFloat) -> [[QuickAppConfig]] {
        guard !apps.isEmpty else { return [] }
        let available = quickContentWidth(panelWidth: panelWidth, railWidth: railWidth)
        let perRow = max(1, Int((available + quickGap) / (quickCustomAppWidth + quickGap)))
        return stride(from: 0, to: apps.count, by: perRow).map { start in
            Array(apps[start..<min(start + perRow, apps.count)])
        }
    }

    /// Leading inset that centers a custom app row in the QUICK content width. Shorter rows get a
    /// larger inset, so every row is centered beneath the built-in pills.
    static func quickAppRowInset(count: Int, panelWidth: CGFloat, railWidth: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        let rowWidth = CGFloat(count) * quickCustomAppWidth + CGFloat(count - 1) * quickGap
        return quickRowInset(rowWidth: rowWidth, panelWidth: panelWidth, railWidth: railWidth)
    }

    /// Approvals and faults blink like the JOIN pill; running and completed stay steady.
    static func t3CodePulses(_ state: T3CodeQuickState) -> Bool {
        state == .approval || state == .fault
    }

    /// Width of the horizontal QUICK bridge stub leaving the side panel's left edge toward the panes.
    /// The stub spans the 8pt of glass before the row, runs behind the pills, and reaches 8pt into the
    /// pill of the open dock: SLACK (`tuiWidth + 20`) or, at the row's far end, TXT (`txtOffset + 16`,
    /// `txtOffset` being TXT's left edge). The TUI alone gets the short stub (`20`). Slack and TXT share
    /// the dock slot and are never open together; both win over the TUI's stub.
    static func quickBridgeWidth(tui: QuickTerminalStatus, slack: QuickTerminalStatus, txt: QuickTerminalStatus,
                                 tuiWidth: CGFloat, txtOffset: CGFloat) -> CGFloat? {
        if slack == .open { return tuiWidth + 20 }
        if txt == .open { return txtOffset + 16 }
        if tui == .open { return 20 }
        return nil
    }

    static func sysLines(offline: Bool, hint: String?) -> [String] {
        if offline { return ["MLX-AUDIO OFFLINE", "voicemode service start mlx-audio"] }
        return ["MLX-AUDIO ONLINE", hint.map { "HOLD \($0) TO TALK" } ?? "CLICK TALK TO TALK"]
    }

    // MARK: Header Slack readout

    /// Whether a Slack page is a sign-in wall rather than the client. Sign-in titles win first (the
    /// title can change before the URL catches up), then the URL path decides the client, so a sign-in
    /// URL whose return_to names /client still reads as a wall.
    static func slackNeedsSignIn(url: String, title: String) -> Bool {
        let u = url.lowercased(), t = title.lowercased()
        if t.contains("find your workspace") || t.contains("sign in to slack") || t.hasPrefix("sign in") {
            return true
        }
        if let parsed = URL(string: url), parsed.path.hasPrefix("/client") { return false }
        return u.contains("signin") || u.contains("/login") || u.contains("get-started")
    }

    /// Where a link clicked in the Slack page goes: `.stay` loads it in the page, `.external`
    /// hands it to the system (the default browser, or the app for a `mailto:`-style scheme),
    /// `.ignore` drops it. While the sign-in wall is up, pop-ups are auth flows (Google, Okta)
    /// and stay in the page so they complete; once in the client, only slack.com hosts stay.
    enum SlackLinkDestination: Equatable {
        case stay
        case external(URL)
        case ignore
    }

    static func slackLinkDestination(url: URL?, needsSignIn: Bool) -> SlackLinkDestination {
        guard let url, let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return .ignore }
        if ["about", "blob", "data", "file", "javascript"].contains(scheme) { return .ignore }
        let host = url.host?.lowercased() ?? ""
        if (scheme == "http" || scheme == "https") && host.isEmpty { return .ignore }
        if needsSignIn { return .stay }
        if host == "slack.com" || host.hasSuffix(".slack.com") { return .stay }
        return .external(url)
    }

    /// The header readout's two lines from the probe's counts; unknown segments read "—", never invented.
    static func slackReadoutLines(enabled: Bool, needsSignIn: Bool, unread: Int?, mentions: Int?,
                                  activity: Int?, todos: Int?, topChannel: String?,
                                  topChannelCount: Int?) -> [String] {
        let standby = "ACTIVITY — · TO-DOS —"
        guard enabled else { return ["SLACK · OFF", standby] }
        if needsSignIn { return ["SLACK · SIGN IN NEEDED", standby] }
        guard let unread else { return ["SLACK · …", standby] }
        var first = unread == 0 ? "SLACK · ALL CAUGHT UP" : "SLACK · \(unread) UNREAD"
        if let mentions, mentions > 0 { first += " · \(mentions) MENTIONS" }
        var segments: [String] = []
        if let activity { segments.append("ACTIVITY \(activity)") }
        if let todos { segments.append("TO-DOS \(todos)") }
        if let topChannel, !topChannel.isEmpty {
            segments.append(topChannelCount.map { "\(topChannel.uppercased()) \($0)" }
                ?? topChannel.uppercased())
        }
        return [first, segments.isEmpty ? standby : segments.joined(separator: " · ")]
    }

    // MARK: Pop-outs

    /// The ops sub-panel's bottom bar.
    static func opsBottomBar(approvals: Int, teams: Int) -> String {
        if approvals > 0 { return "OPS · \(approvals) \(approvals == 1 ? "APPROVAL" : "APPROVALS") WAITING" }
        if teams > 0 { return "OPS · \(teams) AWAY \(teams == 1 ? "TEAM" : "TEAMS")" }
        return "OPS · READY ROOM"
    }

    /// The MISSION LOGS list's bottom bar.
    static func missionLogsFooter(total: Int, shown: Int) -> String {
        "\(total) \(total == 1 ? "LOG" : "LOGS") · \(shown) SHOWN"
    }
}
