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

/// The QUICK section's launchers, left to right.
enum CommsQuickLauncher: CaseIterable {
    case tui, claude, gemini, openCode

    var label: String {
        switch self {
        case .tui: return "TUI"
        case .claude: return "CLAUDE"
        case .gemini: return "GEMINI"
        case .openCode: return "OPEN CODE"
        }
    }

    /// The terminal tab this pill starts or shows.
    var terminal: TerminalLauncher {
        switch self {
        case .tui: return .zsh
        case .claude: return .claude
        case .gemini: return .gemini
        case .openCode: return .openCode
        }
    }
}

enum CommsSidePanelChrome {
    /// The COMMS log's who-labels; the debrief's log uses the same width.
    static let logWhoWidth: CGFloat = 48
    /// Characters in every row of the header's data cascade.
    static let cascadeWidth = 30
    /// One cascade character's width, the column's 256 / 34.
    static let cascadeCell: CGFloat = ColumnChrome.cascadeBlockWidth / CGFloat(ColumnChrome.cascadeWidth)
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

    /// A launcher pill's color: open, running minimized, or nothing running.
    static func quickRole(_ status: QuickTerminalStatus) -> String {
        switch status {
        case .open: return "pillNow"
        case .minimized: return "pillNext"
        case .idle: return "pillAllDay"
        }
    }

    /// A launcher pill's color: pillNow for the open pane's active tab, pillNext for any other live tab,
    /// pillAllDay when nothing of its kind is running.
    static func launcherRole(_ launcher: CommsQuickLauncher, live: Set<TerminalLauncher>, active: TerminalLauncher?,
                             pane: QuickTerminalStatus) -> String {
        guard live.contains(launcher.terminal) else { return quickRole(.idle) }
        return pane == .open && active == launcher.terminal ? quickRole(.open) : quickRole(.minimized)
    }

    static func tuiLabel(tabs: Int) -> String { tabs > 1 ? "TUI \(tabs)" : "TUI" }

    static func sysLines(offline: Bool, hint: String?) -> [String] {
        if offline { return ["MLX-AUDIO OFFLINE", "voicemode service start mlx-audio"] }
        return ["MLX-AUDIO ONLINE", hint.map { "HOLD \($0) TO TALK" } ?? "CLICK TALK TO TALK"]
    }

    // MARK: Header cascade

    /// Three rows of live numbers: the teams out, when the channel opened, the counts and the stardate.
    static func cascadeRows(missionIDs: [String], opened: Date?, exchanges: Int, live: Int, stardate: String,
                            calendar: Calendar = .current) -> [String] {
        let digits = stardate.filter(\.isNumber)
        let tokens = missionIDs + [headerCode(opened: opened, calendar: calendar), String(exchanges),
                                   String(missionIDs.count), digits, String(live), "2214", "0005"]
        return ColumnChrome.cascadeRows(tokens, width: cascadeWidth)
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
