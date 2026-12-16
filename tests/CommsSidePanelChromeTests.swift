import CoreGraphics
import Foundation

let commsSidePanelChromeTests: [(String, () throws -> Void)] = [
    ("testRailCodesArePaddedCounts", testRailCodesArePaddedCounts),
    ("testQuickHoldsTUIAndSlack", testQuickHoldsTUIAndSlack),
    ("testHeaderCodeIsTheChannelClock", testHeaderCodeIsTheChannelClock),
    ("testAwayTeamsLine", testAwayTeamsLine),
    ("testSidePanelBarsMeetTheirElbows", testSidePanelBarsMeetTheirElbows),
    ("testSidePanelBarsReadModuleThenStatus", testSidePanelBarsReadModuleThenStatus),
    ("testAwayStatusPillsKeepTheirColors", testAwayStatusPillsKeepTheirColors),
    ("testMissionAgeReadsInCapitals", testMissionAgeReadsInCapitals),
    ("testWaitLineShowsTheToolAndFile", testWaitLineShowsTheToolAndFile),
    ("testLinkLabelsAreFirstWordsWithoutArrows", testLinkLabelsAreFirstWordsWithoutArrows),
    ("testQuickPillsFollowTheirSession", testQuickPillsFollowTheirSession),
    ("testQuickBridgeWidthCoversGlassBeforeTUI", testQuickBridgeWidthCoversGlassBeforeTUI),
    ("testSysLines", testSysLines),
    ("testLogWhoLabelsMatchTheDebrief", testLogWhoLabelsMatchTheDebrief),
    ("testElbowSectionsAreTallEnoughForTheirElbows", testElbowSectionsAreTallEnoughForTheirElbows),
    ("testOpsBottomBarNeverBlank", testOpsBottomBarNeverBlank),
    ("testMissionLogsFooter", testMissionLogsFooter),
    ("testSidePanelLayoutLeavesTheFrameDivider", testSidePanelLayoutLeavesTheFrameDivider),
    ("testSlackUnreadFromTitle", testSlackUnreadFromTitle),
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
    check(C.tuiLabel(tabs: 0) == "TUI" && C.tuiLabel(tabs: 1) == "TUI" && C.tuiLabel(tabs: 3) == "TUI 3", "tab count")
}

func testQuickBridgeWidthCoversGlassBeforeTUI() {
    check(C.quickBridgeWidth(tui: .idle, slack: .idle, tuiWidth: 48) == nil, "no bridge when both idle")
    check(C.quickBridgeWidth(tui: .minimized, slack: .minimized, tuiWidth: 48) == nil, "no bridge when both minimized")
    check(C.quickBridgeWidth(tui: .open, slack: .idle, tuiWidth: 48) == 20, "TUI alone bridges into TUI only")
    check(C.quickBridgeWidth(tui: .idle, slack: .open, tuiWidth: 48) == 68,
          "Slack alone bridges glass before TUI, behind TUI, and into SLACK")
    check(C.quickBridgeWidth(tui: .minimized, slack: .open, tuiWidth: 62) == 82,
          "wide TUI tab-count pill still bridged cleanly to SLACK")
    check(C.quickBridgeWidth(tui: .open, slack: .open, tuiWidth: 48) == 68,
          "stacked bridges continuously through both pills")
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

func testSlackUnreadFromTitle() {
    check(C.slackUnread(fromTitle: "(13) Unreads | Fleet | Slack") == 13, "badge count")
    check(C.slackUnread(fromTitle: "(1) #help-customers | Fleet | Slack") == 1, "a channel title's badge")
    check(C.slackUnread(fromTitle: "Unreads | Fleet | Slack") == nil, "the Unreads view with no badge leaves it to the scrape")
    check(C.slackUnread(fromTitle: "Unreads (5) | Fleet | Slack") == 5, "a count anywhere in the title, not only a prefix")
    check(C.slackUnread(fromTitle: "Home | Fleet | Slack") == nil, "the Home title carries no count")
    check(C.slackUnread(fromTitle: "Unread Messages - Fleet - Slack") == nil, "no count in the title")
    check(C.slackUnread(fromTitle: "* Unread Messages - Fleet - Slack") == nil, "the asterisk adds no count")
    check(C.slackUnread(fromTitle: "Unread Messages - Fleet - 6 new items - Slack") == nil,
          "new items is the Activity tally, not unreads")
    check(C.slackUnread(fromTitle: "Activity - Fleet - 6 new items - Slack") == nil, "the Activity view is not unreads")
    check(C.slackUnread(fromTitle: "Recap - Fleet - 8 new items - Slack") == nil, "the Recap view is not unreads")
    check(C.slackUnread(fromTitle: "#general | Fleet | Slack") == nil, "a plain channel title says nothing")
    check(C.slackUnread(fromTitle: "Sign in | Slack") == nil, "the sign-in page has no count")
    check(C.slackUnread(fromTitle: "(abc) Unreads") == nil, "a malformed badge is not zero")
    check(C.slackUnread(fromTitle: "") == nil, "no title yet")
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

/// QUICK holds the TUI and SLACK pills only: the shell tabs replaced QUICK's CLAUDE, GEMINI and OPEN
/// CODE launchers, and Slack joins as a dock tab, not a launcher.
func testQuickHoldsTUIAndSlack() throws {
    let quick = try String(contentsOfFile: "Sources/CommsSidePanelQuick.swift", encoding: .utf8)
    for name in ["CLAUDE", "GEMINI", "OPEN CODE", "CommsQuickLauncher"] {
        check(!quick.contains(name), "QUICK has no \(name)")
    }
    check(quick.contains("\"SLACK\""), "QUICK holds a SLACK pill")
}
