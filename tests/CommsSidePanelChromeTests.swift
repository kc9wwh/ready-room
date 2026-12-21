import CoreGraphics
import Foundation

let commsSidePanelChromeTests: [(String, () throws -> Void)] = [
    ("testRailCodesArePaddedCounts", testRailCodesArePaddedCounts),
    ("testQuickHoldsAllSixPills", testQuickHoldsAllSixPills),
    ("testQuickColumnsGrowWithPanelWidth", testQuickColumnsGrowWithPanelWidth),
    ("testT3CodeAppLocatesInstalledApps", testT3CodeAppLocatesInstalledApps),
    ("testHeaderCodeIsTheChannelClock", testHeaderCodeIsTheChannelClock),
    ("testAwayTeamsLine", testAwayTeamsLine),
    ("testSidePanelBarsMeetTheirElbows", testSidePanelBarsMeetTheirElbows),
    ("testSidePanelBarsReadModuleThenStatus", testSidePanelBarsReadModuleThenStatus),
    ("testAwayStatusPillsKeepTheirColors", testAwayStatusPillsKeepTheirColors),
    ("testMissionAgeReadsInCapitals", testMissionAgeReadsInCapitals),
    ("testWaitLineShowsTheToolAndFile", testWaitLineShowsTheToolAndFile),
    ("testLinkLabelsAreFirstWordsWithoutArrows", testLinkLabelsAreFirstWordsWithoutArrows),
    ("testQuickPillsFollowTheirSession", testQuickPillsFollowTheirSession),
    ("testDockPillsBlinkWarnForUnread", testDockPillsBlinkWarnForUnread),
    ("testQuickLauncherRoles", testQuickLauncherRoles),
    ("testQuickAppConfigLoading", testQuickAppConfigLoading),
    ("testQuickRowsBalanceItemsWithinColumns", testQuickRowsBalanceItemsWithinColumns),
    ("testQuickPillsFillContentWidth", testQuickPillsFillContentWidth),
    ("testQuickBridgeWidthCoversGlassBeforeTUI", testQuickBridgeWidthCoversGlassBeforeTUI),
    ("testSysLines", testSysLines),
    ("testLogWhoLabelsMatchTheDebrief", testLogWhoLabelsMatchTheDebrief),
    ("testElbowSectionsAreTallEnoughForTheirElbows", testElbowSectionsAreTallEnoughForTheirElbows),
    ("testOpsBottomBarNeverBlank", testOpsBottomBarNeverBlank),
    ("testMissionLogsFooter", testMissionLogsFooter),
    ("testSidePanelLayoutLeavesTheFrameDivider", testSidePanelLayoutLeavesTheFrameDivider),
    ("testSlackNeedsSignIn", testSlackNeedsSignIn),
    ("testSlackLinkDestination", testSlackLinkDestination),
    ("testSlackReadoutLines", testSlackReadoutLines),
    ("testSlackConfigLoading", testSlackConfigLoading),
]

private typealias C = CommsSidePanelChrome

func testRailCodesArePaddedCounts() {
    check(C.railCode(9, count: 5) == "09-0005", C.railCode(9, count: 5))
    check(C.railCode(10, count: 0) == "10-0000", C.railCode(10, count: 0))
    check(C.railCode(10, count: 123_456) == "10-9999", "a huge count stays four digits: \(C.railCode(10, count: 123_456))")
}

func testHeaderCodeIsTheChannelClock() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let opened = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 8, minute: 14))!
    check(C.headerCode(opened: opened, calendar: cal) == "0814", C.headerCode(opened: opened, calendar: cal))
    check(C.headerCode(opened: nil, calendar: cal) == "0000", "no channel yet: \(C.headerCode(opened: nil, calendar: cal))")
}

func testAwayTeamsLine() {
    check(C.awayTeamsLine(teams: 5, debriefsOpen: 1) == "5 AWAY TEAMS · 1 DEBRIEF OPEN", C.awayTeamsLine(teams: 5, debriefsOpen: 1))
    check(C.awayTeamsLine(teams: 1, debriefsOpen: 0) == "1 AWAY TEAM · 0 DEBRIEFS OPEN", C.awayTeamsLine(teams: 1, debriefsOpen: 0))
    check(C.awayTeamsLine(teams: 0, debriefsOpen: 0) == "0 AWAY TEAMS · 0 DEBRIEFS OPEN", C.awayTeamsLine(teams: 0, debriefsOpen: 0))
}

func testSidePanelBarsMeetTheirElbows() {
    let bars: [(String, [LBarSegment])] = [
        ("header", C.headerBar(name: "Dax")),
        ("voice", C.voiceBar(offline: false)),
        ("sys", C.bottomBar(name: "Dax", stardate: "80924.9")),
    ]
    for (name, bar) in bars {
        let shown = C.rightRailBar(bar, elbowHex: "#ABCDEF")
        check(shown.count == bar.count, "\(name): segments lost")
        // A right rail's bar runs leftward, so the segment that meets the elbow is the last one drawn.
        check(shown.last?.hex == "#ABCDEF", "\(name): the segment at the elbow isn't the elbow's color: \(shown)")
        check(shown.last?.text == bar.first?.text, "\(name): the elbow's segment moved: \(shown)")
        check(shown.dropLast().allSatisfy { $0.hex == nil }, "\(name): only the elbow's segment takes its color")
    }
    check(C.rightRailBar([], elbowHex: "#ABCDEF").isEmpty, "no segments, no bar")
}

func testSidePanelBarsReadModuleThenStatus() {
    check(C.headerBar(name: "Dax").map(\.text) == ["COMMS · DAX"], "\(C.headerBar(name: "Dax").map(\.text))")
    let voice = C.voiceBar(offline: false).map(\.text)
    check(voice.first == "VOICE · MLX ONLINE", "\(voice)")
    check(C.voiceBar(offline: true).first?.text == "VOICE · MLX OFFLINE", "offline")
    check(C.voiceBar(offline: false).map(\.role).dropFirst() == ["railAgenda", "accent"], "voice bar colors: \(C.voiceBar(offline: false))")
    let bottom = C.bottomBar(name: "Dax", stardate: "80924.9").map(\.text)
    check(bottom == ["STARDATE 80924.9", "DAX · COMMS"], "\(bottom)")
    let every = C.headerBar(name: "Dax") + C.voiceBar(offline: false) + C.bottomBar(name: "Dax", stardate: "1")
    check(every.allSatisfy { $0.text.isEmpty || $0.text == $0.text.uppercased() }, "bar text is uppercase")
}

func testAwayStatusPillsKeepTheirColors() {
    let expected: [AwayStatus: String] = [
        .running: "pillNext", .waiting: "warn", .done: "dim", .ended: "dim",
        .fault: "alert", .queued: "labelHi", .interrupted: "labelHi",
    ]
    for status in AwayStatus.allCases {
        check(awayRole(status) == expected[status], "\(status): \(awayRole(status))")
    }
    check(AwayStatus.allCases.map(\.code) == ["QUEUED", "ACT", "WAIT", "DONE", "FAULT", "ENDED", "INT"], "pill words")
}

func testMissionAgeReadsInCapitals() {
    check(C.missionAge(minutes: 12) == "12M", C.missionAge(minutes: 12))
    check(C.missionAge(minutes: 0) == "0M", C.missionAge(minutes: 0))
    check(C.missionAge(minutes: 75) == "1H 15M", C.missionAge(minutes: 75))
    check(C.missionAge(minutes: -3) == "0M", "a clock skew never shows a negative age")
}

func testWaitLineShowsTheToolAndFile() {
    let file = C.waitLine(tool: "Write", detail: "~/repos/fleet-gitops/teams/globex.yml")
    check(file.tool == "WRITE", file.tool)
    check(file.detail == "globex.yml", "a path shows its file: \(String(describing: file.detail))")
    let bash = C.waitLine(tool: "Bash", detail: "gh pr list --state open")
    check(bash.tool == "BASH" && bash.detail == "gh pr list --state open", "a command stays whole: \(bash)")
    let bare = C.waitLine(tool: "Write", detail: nil)
    check(bare.tool == "WRITE" && bare.detail == nil, "\(bare)")
}

func testLinkLabelsAreFirstWordsWithoutArrows() {
    let links = [MissionLink(label: "Draft", target: "/tmp/M1/fr.md"),
                 MissionLink(label: "Issue", target: "https://github.com/x"),
                 MissionLink(label: "Gong call (12-01)", target: "https://app.gong.io/call?id=1")]
    let labels = C.linkLabels(links)
    check(labels == ["DRAFT", "ISSUE", "GONG"], "\(labels)")
    check(labels.allSatisfy { !$0.contains("↗") }, "no arrows")
}

func testQuickPillsFollowTheirSession() {
    check(C.quickRole(.open) == "pillNow", C.quickRole(.open))
    check(C.quickRole(.minimized) == "pillNext", C.quickRole(.minimized))
    check(C.quickRole(.idle) == "pillAllDay", C.quickRole(.idle))
}

/// A dock pill blinks amber for unread messages while its pane is not open; an open pane stays pillNow.
func testDockPillsBlinkWarnForUnread() {
    check(C.dockRole(.open, unread: true) == "pillNow", "an open pane stays pillNow")
    check(!C.dockPulses(.open, unread: true), "an open pane never pulses")
    check(C.dockRole(.minimized, unread: true) == "warn", "a minimized pane with unread blinks warn")
    check(C.dockRole(.idle, unread: true) == "warn", "an idle pane with unread blinks warn")
    check(C.dockRole(.minimized, unread: false) == "pillNext", "no unread stays pillNext")
    check(C.dockRole(.idle, unread: false) == "pillAllDay", "no unread stays pillAllDay")
    check(C.dockPulses(.minimized, unread: true), "minimized unread pulses")
    check(C.dockPulses(.idle, unread: true), "idle unread pulses")
    check(!C.dockPulses(.minimized, unread: false), "no unread does not pulse")
    check(!C.dockPulses(.idle, unread: false), "idle without unread does not pulse")
    check(C.slackHasUnread(enabled: true, needsSignIn: false, unread: 2, mentions: 0), "unreads blink")
    check(C.slackHasUnread(enabled: true, needsSignIn: false, unread: 0, mentions: 1), "a mention alone blinks")
    check(C.slackHasUnread(enabled: true, needsSignIn: false, unread: nil, mentions: 1), "a mention with unknown unreads blinks")
    check(!C.slackHasUnread(enabled: true, needsSignIn: false, unread: 0, mentions: 0), "caught up stays steady")
    check(!C.slackHasUnread(enabled: true, needsSignIn: false, unread: nil, mentions: nil), "unknown counts stay steady")
    check(!C.slackHasUnread(enabled: false, needsSignIn: false, unread: 2, mentions: 1), "disabled never blinks")
    check(!C.slackHasUnread(enabled: true, needsSignIn: true, unread: 2, mentions: 1), "a sign-in wall never blinks")
}

/// FILES is always lit, since Finder is always running; WEB and custom apps light only while they are up.
func testQuickLauncherRoles() {
    check(C.filesRole == "pillNext", "FILES is always lit like a running app")
    check(C.webRole(running: true) == "pillNext", "WEB lights when the browser is running")
    check(C.webRole(running: false) == "pillAllDay", "WEB is dark when the browser is not running")
    check(C.quickAppRole(running: true) == "pillNext", "a custom app lights while running")
    check(C.quickAppRole(running: false) == "pillAllDay", "a custom app is dark while stopped")
}

func testQuickAppConfigLoading() {
    check(AppConfig.load(data: Data("{}".utf8)).quickApps.isEmpty, "custom QUICK apps default to none")
    let json = #"{"quick":{"apps":[{"label":" notes ","bundleID":" com.apple.Notes "},{"label":"XCODE","bundleID":"com.apple.dt.Xcode"},{"label":"DUPLICATE","bundleID":"com.apple.Notes"},{"label":"","bundleID":"com.apple.TextEdit"},{"label":"NO BUNDLE"},"bad"]}}"#
    let apps = AppConfig.load(data: Data(json.utf8)).quickApps
    check(apps.map(\.label) == ["NOTES", "XCODE"], "labels trim, normalize and drop invalid or duplicate apps: \(apps)")
    check(apps.map(\.bundleID) == ["com.apple.Notes", "com.apple.dt.Xcode"], "bundle IDs trim and keep their order")

    let long = AppConfig.load(data: Data(#"{"quick":{"apps":[{"label":"ABCDEFGHIJ","bundleID":"example.long"}]}}"#.utf8))
    check(long.quickApps.first?.label == "ABCDEFGH", "labels are bounded to eight characters")
    let many = (0..<(QuickAppConfig.maxConfiguredApps + 1)).map {
        #"{"label":"APP\#($0)","bundleID":"example.\#($0)"}"#
    }.joined(separator: ",")
    let capped = AppConfig.load(data: Data(#"{"quick":{"apps":[\#(many)]}}"#.utf8))
    check(capped.quickApps.count == QuickAppConfig.maxConfiguredApps, "the configured app count is bounded")
}

func testQuickRowsBalanceItemsWithinColumns() {
    let nine = Array(0..<9)
    let rows = C.quickRows(nine, panelWidth: 400, railWidth: 72)
    check(rows.map(\.count) == [5, 4], "nine buttons at 400 pt fill rows of five and four: \(rows.map(\.count))")
    check(rows.flatMap { $0 } == nine, "row packing preserves item order")
    check(C.quickRows(Array(0..<12), panelWidth: 400, railWidth: 72).map(\.count) == [4, 4, 4],
          "twelve buttons at 400 pt balance into three rows of four")
    check(C.quickRows(Array(0..<12), panelWidth: 544, railWidth: 72).map(\.count) == [6, 6],
          "twelve buttons at 544 pt use two rows of six")
    check(C.quickRows(Array(0..<6), panelWidth: 400, railWidth: 72).map(\.count) == [3, 3],
          "six built-in buttons stay balanced 3 + 3 rather than 5 + 1")
    check(C.quickRows(Array(0..<8), panelWidth: 400, railWidth: 72).map(\.count) == [4, 4],
          "eight buttons fill two rows of four")
    check(C.quickRows([Int](), panelWidth: 400, railWidth: 72).isEmpty, "no items, no rows")
}

func testQuickPillsFillContentWidth() {
    // At 400 pt the content is 296 pt wide and five 56 pt pills plus four gaps fill it exactly.
    check(C.quickRowInset(count: 5, panelWidth: 400, railWidth: 72) == 0,
          "a full five-pill row fills a 400 pt panel")
    check(C.quickRowInset(count: 4, panelWidth: 400, railWidth: 72) == 30,
          "a four-pill row centers with 30 pt each side")
    check(C.quickRowInset(count: 3, panelWidth: 400, railWidth: 72) == 60,
          "a three-pill row centers with 60 pt each side")
    check(C.quickRowInset(count: 4, panelWidth: 360, railWidth: 72) == 0,
          "a full four-pill row fills a 360 pt panel")
    check(C.quickRowInset(count: 0, panelWidth: 400, railWidth: 72) == 0,
          "an empty row has no inset")
}

func testQuickBridgeWidthCoversGlassBeforeTUI() {
    let pill = C.quickPillWidth(panelWidth: 400, railWidth: 72)
    let txt = 2 * (pill + C.quickGap)
    check(C.quickBridgeWidth(tui: .idle, slack: .idle, txt: .idle, tuiWidth: pill, txtOffset: txt) == nil,
          "no bridge when all idle")
    check(C.quickBridgeWidth(tui: .minimized, slack: .minimized, txt: .minimized, tuiWidth: pill, txtOffset: txt) == nil,
          "no bridge when all minimized")
    check(C.quickBridgeWidth(tui: .open, slack: .idle, txt: .idle, tuiWidth: pill, txtOffset: txt) == 20,
          "TUI alone bridges into TUI only")
    check(C.quickBridgeWidth(tui: .idle, slack: .open, txt: .idle, tuiWidth: pill, txtOffset: txt) == 76,
          "Slack alone bridges glass before TUI, behind TUI, and into SLACK")
    check(C.quickBridgeWidth(tui: .open, slack: .open, txt: .idle, tuiWidth: pill, txtOffset: txt) == 76,
          "stacked bridges continuously through both pills")
}

/// The TXT dock's bridge reaches the TXT pill at index 2: the 8pt of glass before the row, behind
/// TERM and SLACK, and 8pt into TXT. It wins over the TUI's short stub, like Slack's does.
func testQuickBridgeWidthReachesTheTXTDock() {
    let pill = C.quickPillWidth(panelWidth: 400, railWidth: 72)
    let txt = 2 * (pill + C.quickGap)
    check(pill == 56, "five pills are 56 pt wide at 400 pt")
    check(txt == 120, "TXT's left edge sits at \(txt)")
    check(C.quickBridgeWidth(tui: .idle, slack: .idle, txt: .open, tuiWidth: pill, txtOffset: txt) == 136,
          "TXT alone bridges the whole row into TXT: \(String(describing: C.quickBridgeWidth(tui: .idle, slack: .idle, txt: .open, tuiWidth: pill, txtOffset: txt)))")
    check(C.quickBridgeWidth(tui: .open, slack: .idle, txt: .open, tuiWidth: pill, txtOffset: txt) == 136,
          "stacked TUI and TXT bridge to TXT, the dock pill")
    check(C.quickBridgeWidth(tui: .open, slack: .open, txt: .open, tuiWidth: pill, txtOffset: txt) == 76,
          "Slack and the TUI beat TXT, which the slot's mutual exclusion makes unreachable")
}

func testSysLines() {
    check(C.sysLines(offline: false, hint: "⌃⌥D") == ["MLX-AUDIO ONLINE", "HOLD ⌃⌥D TO TALK"], "\(C.sysLines(offline: false, hint: "⌃⌥D"))")
    check(C.sysLines(offline: false, hint: nil) == ["MLX-AUDIO ONLINE", "CLICK TALK TO TALK"], "no hotkey")
    check(C.sysLines(offline: true, hint: "⌃⌥D").first == "MLX-AUDIO OFFLINE", "offline")
}

func testLogWhoLabelsMatchTheDebrief() {
    check(C.logWhoWidth == 48, "who-labels are \(C.logWhoWidth) wide")
}

func testElbowSectionsAreTallEnoughForTheirElbows() {
    let elbow = LCARSElbow.height
    check(C.sectionMinHeight(topElbow: false, bottomElbow: false) == 0, "a plain section takes its content's height")
    check(C.sectionMinHeight(topElbow: true, bottomElbow: false) >= elbow + 30, "top elbow plus room for the rail panel")
    check(C.sectionMinHeight(topElbow: false, bottomElbow: true) >= elbow + 30, "bottom elbow plus room for the rail panel")
    check(C.sectionMinHeight(topElbow: true, bottomElbow: true) >= 2 * elbow, "both elbows")
}

func testOpsBottomBarNeverBlank() {
    check(C.opsBottomBar(approvals: 2, teams: 1) == "OPS · 2 APPROVALS WAITING", C.opsBottomBar(approvals: 2, teams: 1))
    check(C.opsBottomBar(approvals: 1, teams: 0) == "OPS · 1 APPROVAL WAITING", C.opsBottomBar(approvals: 1, teams: 0))
    check(C.opsBottomBar(approvals: 0, teams: 3) == "OPS · 3 AWAY TEAMS", C.opsBottomBar(approvals: 0, teams: 3))
    check(C.opsBottomBar(approvals: 0, teams: 0) == "OPS · READY ROOM", C.opsBottomBar(approvals: 0, teams: 0))
}

func testMissionLogsFooter() {
    check(C.missionLogsFooter(total: 9, shown: 4) == "9 LOGS · 4 SHOWN", C.missionLogsFooter(total: 9, shown: 4))
    check(C.missionLogsFooter(total: 1, shown: 1) == "1 LOG · 1 SHOWN", C.missionLogsFooter(total: 1, shown: 1))
    check(C.missionLogsFooter(total: 0, shown: 0) == "0 LOGS · 0 SHOWN", C.missionLogsFooter(total: 0, shown: 0))
}

func testSidePanelLayoutLeavesTheFrameDivider() {
    let spacing = LCARSSpec.panelGap, divider = LCARSSpec.frameDivider
    let heights = CommsSidePanelLayout.heights(boundsHeight: 900, natural: [80, 120, 200, 60, 44, 80],
                                               spacing: spacing, logMinimum: 120, divider: divider)
    let used = heights.reduce(0, +) + spacing * 4 + divider
    check(used == 900, "sections and gaps fill the panel: \(heights) use \(used)")
    check(heights[2] == 200, "missions keep their natural height: \(heights)")
}

func testSlackNeedsSignIn() {
    check(C.slackNeedsSignIn(url: "https://app.slack.com/signin", title: "Sign in | Slack"), "the sign-in page")
    check(C.slackNeedsSignIn(url: "https://slack.com/get-started", title: "Get started"), "the get-started page")
    check(C.slackNeedsSignIn(url: "https://app.slack.com/workspace-signin?redir=%2Fclient", title: "Find your workspace | Slack"),
          "the workspace picker a signed-out client boots to")
    check(C.slackNeedsSignIn(url: "https://fleet.slack.com/signin?return_to=/client", title: "Sign in | Slack"),
          "a sign-in path wins over a return_to naming the client")
    check(C.slackNeedsSignIn(url: "https://app.slack.com/client", title: "Find your workspace | Slack"),
          "a sign-in title wins while the URL still reads /client")
    check(!C.slackNeedsSignIn(url: "https://fleet.slack.com/client/T123/C1", title: "#general | Fleet | Slack"), "inside the client")
    check(!C.slackNeedsSignIn(url: "https://app.slack.com/client", title: "(3) Unreads | Slack"), "the client root with a badge")
}

func testSlackLinkDestination() {
    let github = URL(string: "https://github.com/fleetdm/fleet/issues/47116")!
    check(C.slackLinkDestination(url: github, needsSignIn: false) == .external(github),
          "a web link from the client opens in the browser, not in the Slack pane")
    check(C.slackLinkDestination(url: github, needsSignIn: true) == .stay,
          "a sign-in pop-up stays in the page so the auth flow completes")
    check(C.slackLinkDestination(url: URL(string: "https://accounts.google.com/signin")!, needsSignIn: true) == .stay,
          "the identity pop-up behind the sign-in wall stays in the page")
    check(C.slackLinkDestination(url: URL(string: "https://app.slack.com/client/T123/C1")!, needsSignIn: false) == .stay,
          "a Slack link stays in the client")
    check(C.slackLinkDestination(url: URL(string: "https://fleet.slack.com/client")!, needsSignIn: false) == .stay,
          "a workspace Slack link stays in the client")
    check(C.slackLinkDestination(url: URL(string: "https://slack.com/help")!, needsSignIn: false) == .stay,
          "slack.com stays in the page")
    let lookalike = URL(string: "https://evilslack.com/phish")!
    check(C.slackLinkDestination(url: lookalike, needsSignIn: false) == .external(lookalike),
          "a lookalike host is not Slack")
    let mail = URL(string: "mailto:someone@example.com")!
    check(C.slackLinkDestination(url: mail, needsSignIn: false) == .external(mail),
          "a mail link goes to the system handler")
    check(C.slackLinkDestination(url: URL(string: "about:blank"), needsSignIn: false) == .ignore,
          "a blank pop-up never blanks the client")
    check(C.slackLinkDestination(url: URL(string: "javascript:alert(1)"), needsSignIn: false) == .ignore,
          "a script link is dropped")
    check(C.slackLinkDestination(url: nil, needsSignIn: false) == .ignore, "no URL is dropped")
}

func testSlackReadoutLines() {
    let full = C.slackReadoutLines(enabled: true, needsSignIn: false, unread: 13, mentions: 2,
                                   activity: 4, todos: 13, topChannel: "#help-customers", topChannelCount: 3)
    check(full == ["SLACK · 13 UNREAD · 2 MENTIONS", "ACTIVITY 4 · TO-DOS 13 · #HELP-CUSTOMERS 3"], "\(full)")
    let quiet = C.slackReadoutLines(enabled: true, needsSignIn: false, unread: 0, mentions: 0,
                                    activity: nil, todos: nil, topChannel: nil, topChannelCount: nil)
    check(quiet == ["SLACK · ALL CAUGHT UP", "ACTIVITY — · TO-DOS —"], "\(quiet)")
    let bare = C.slackReadoutLines(enabled: true, needsSignIn: false, unread: 5, mentions: nil,
                                   activity: nil, todos: nil, topChannel: nil, topChannelCount: nil)
    check(bare == ["SLACK · 5 UNREAD", "ACTIVITY — · TO-DOS —"], "\(bare)")
    let loading = C.slackReadoutLines(enabled: true, needsSignIn: false, unread: nil, mentions: nil,
                                      activity: nil, todos: nil, topChannel: nil, topChannelCount: nil)
    check(loading == ["SLACK · …", "ACTIVITY — · TO-DOS —"], "\(loading)")
    let signIn = C.slackReadoutLines(enabled: true, needsSignIn: true, unread: nil, mentions: nil,
                                     activity: nil, todos: nil, topChannel: nil, topChannelCount: nil)
    check(signIn == ["SLACK · SIGN IN NEEDED", "ACTIVITY — · TO-DOS —"], "\(signIn)")
    let off = C.slackReadoutLines(enabled: false, needsSignIn: false, unread: 13, mentions: nil,
                                  activity: nil, todos: nil, topChannel: nil, topChannelCount: nil)
    check(off == ["SLACK · OFF", "ACTIVITY — · TO-DOS —"], "\(off)")
}

func testSlackConfigLoading() {
    check(AppConfig.load(data: Data("{}".utf8)).slack.enabled, "slack on by default")
    let off = AppConfig.load(data: Data(#"{"slack": {"enabled": false}}"#.utf8))
    check(!off.slack.enabled, "slack.enabled false parses")
}

/// QUICK holds one row of six pills: the three panes' toggles (TERM, SLACK, TXT) and the three
/// launchers (CODE, WEB, FILES). The old shell-tab launchers (CLAUDE, GEMINI, OPEN CODE) are gone,
/// and the terminal pill shows no tab count for now — the row has no room for it beside six pills.
func testQuickHoldsAllSixPills() throws {
    let quick = try String(contentsOfFile: "Sources/CommsSidePanelQuick.swift", encoding: .utf8)
    for name in ["CLAUDE", "GEMINI", "OPEN CODE", "CommsQuickLauncher"] {
        check(!quick.contains(name), "QUICK has no \(name)")
    }
    check(quick.contains("\"TERM\""), "QUICK holds a TERM pill")
    check(quick.contains("\"SLACK\""), "QUICK holds a SLACK pill")
    check(quick.contains("\"TXT\""), "QUICK holds a TXT pill")
    check(quick.contains("\"CODE\""), "QUICK holds a CODE pill")
    check(quick.contains("\"WEB\""), "QUICK holds a WEB pill")
    check(quick.contains("\"FILES\""), "QUICK holds a FILES pill")
    check(quick.contains("onQuickTerminal") && quick.contains("onSlack") && quick.contains("onTxt"),
          "QUICK toggles the three panes")
    check(quick.contains("onT3Code") && quick.contains("onWeb") && quick.contains("onFiles"),
          "QUICK can launch T3 Code, the browser and Finder")
    check(quick.contains("onQuickApp") && quick.contains("quickRows") && quick.contains("appRunning"),
          "QUICK renders configured apps in the shared balanced row grid")
    check(!quick.contains("tabCount"), "the terminal pill shows no tab count for now")
}

/// QUICK columns and pill width follow the COMMS bar width: four columns minimum, up to six.
func testQuickColumnsGrowWithPanelWidth() {
    check(C.quickContentWidth(panelWidth: 400, railWidth: 72) == 296, "400 pt panel leaves 296 pt")
    check(C.quickColumnCount(panelWidth: 400, railWidth: 72) == 5, "a 400 pt bar gives five columns")
    check(C.quickPillWidth(panelWidth: 400, railWidth: 72) == 56, "five pills are 56 pt wide at 400")
    check(C.quickColumnCount(panelWidth: 360, railWidth: 72) == 4, "the default 360 pt bar gives four columns")
    check(C.quickPillWidth(panelWidth: 360, railWidth: 72) == 61, "four pills stretch to 61 pt at 360")
    check(C.quickColumnCount(panelWidth: 420, railWidth: 72) == 5, "a 420 pt bar keeps five columns")
    check(C.quickPillWidth(panelWidth: 420, railWidth: 72) == 60, "five pills are 60 pt wide at 420")
    check(C.quickColumnCount(panelWidth: 544, railWidth: 72) == 6, "a 544 pt bar gives six columns")
    check(C.quickPillWidth(panelWidth: 544, railWidth: 72) == 70, "six pills are 70 pt wide at 544")
    check(C.quickColumnCount(panelWidth: 280, railWidth: 72) == 4, "narrow panels never drop below four columns")
}

func testT3CodeAppLocatesInstalledApps() {
    check(T3CodeApp.bundleIdentifier == "com.t3tools.t3code", T3CodeApp.bundleIdentifier)
    check(T3CodeApp.applicationPaths.contains("/Applications/T3 Code.app"), "release app path")
    check(T3CodeApp.applicationPaths.contains("/Applications/T3 Code (Beta).app"), "beta app path")
    check(T3CodeApp.applicationPaths.contains(NSHomeDirectory() + "/Applications/T3 Code.app"), "user app path")
}
