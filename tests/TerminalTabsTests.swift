import Foundation

let terminalTabsTests: [(String, () throws -> Void)] = [
    ("testOpenAppendsAndActivates", testOpenAppendsAndActivates),
    ("testActivateExistingOnly", testActivateExistingOnly),
    ("testCloseActiveHandsToRightNeighbor", testCloseActiveHandsToRightNeighbor),
    ("testCloseLastHandsToLeft", testCloseLastHandsToLeft),
    ("testCloseInactiveKeepsActive", testCloseInactiveKeepsActive),
    ("testCloseUnknownChangesNothing", testCloseUnknownChangesNothing),
    ("testIdsAreNotReused", testIdsAreNotReused),
    ("testCloseActive", testCloseActive),
    ("testRankedTabsSortByLauncher", testRankedTabsSortByLauncher),
    ("testRailListsTabsInLauncherOrder", testRailListsTabsInLauncherOrder),
    ("testSwitchingLightsTheChosenTab", testSwitchingLightsTheChosenTab),
    ("testPlusPicksFirstIdleLauncher", testPlusPicksFirstIdleLauncher),
    ("testRailClosingActiveHandsOver", testRailClosingActiveHandsOver),
    ("testLauncherLabels", testLauncherLabels),
]

func testOpenAppendsAndActivates() {
    var order = TerminalTabOrder()
    check(order.isEmpty && order.active == nil, "starts empty")
    let first = order.open()
    let second = order.open()
    check(order.ids == [first, second], "tabs append in order")
    check(order.active == second, "the newest tab is active")
    check(!order.isEmpty, "not empty after opening")
}

func testActivateExistingOnly() {
    var order = TerminalTabOrder()
    let first = order.open()
    _ = order.open()
    order.activate(first)
    check(order.active == first, "an existing tab can be activated")
    order.activate(99)
    check(order.active == first, "an unknown id is ignored")
}

func testCloseActiveHandsToRightNeighbor() {
    var order = TerminalTabOrder()
    let first = order.open()
    let second = order.open()
    let third = order.open()
    order.activate(second)
    check(order.close(second), "closing a tab reports it existed")
    check(order.ids == [first, third], "the tab is gone")
    check(order.active == third, "the right neighbor takes over")
}

func testCloseLastHandsToLeft() {
    var order = TerminalTabOrder()
    let first = order.open()
    let second = order.open()
    check(order.active == second, "the last opened is active")
    order.close(second)
    check(order.active == first, "the left neighbor takes over at the end")
}

func testCloseInactiveKeepsActive() {
    var order = TerminalTabOrder()
    let first = order.open()
    let second = order.open()
    order.close(first)
    check(order.active == second, "closing a background tab leaves the active one alone")
}

func testCloseUnknownChangesNothing() {
    var order = TerminalTabOrder()
    let first = order.open()
    check(!order.close(42), "an unknown id isn't a tab")
    check(order.ids == [first] && order.active == first, "state is untouched")
}

func testIdsAreNotReused() {
    var order = TerminalTabOrder()
    let first = order.open()
    order.close(first)
    let second = order.open()
    check(second != first, "a reopened tab gets a fresh number: \(first) then \(second)")
}

func testCloseActive() {
    var order = TerminalTabOrder()
    _ = order.open()
    let last = order.open()
    check(order.closeActive(), "closes the active tab")
    check(!order.ids.contains(last) && order.ids.count == 1, "the active one went")
    order.closeActive()
    check(order.isEmpty && order.active == nil, "closing the last tab empties the strip")
    check(!order.closeActive(), "nothing left to close")
}

// MARK: - Session tabs on the rail

/// Opens launchers in the given order and returns the order plus each tab's launcher.
private func opened(_ launchers: [TerminalLauncher]) -> (TerminalTabOrder, [Int: TerminalLauncher]) {
    var order = TerminalTabOrder()
    var map: [Int: TerminalLauncher] = [:]
    for launcher in launchers { map[order.open(rank: launcher.rank)] = launcher }
    return (order, map)
}

private func railTabs(_ order: TerminalTabOrder, _ map: [Int: TerminalLauncher]) -> [TerminalRailTab] {
    order.ids.compactMap { id in map[id].map { TerminalRailTab(id: id, launcher: $0) } }
}

func testRankedTabsSortByLauncher() {
    let (order, map) = opened([.gemini, .zsh, .claude])
    check(order.ids.map { map[$0]! } == [.zsh, .claude, .gemini],
          "tabs sit in launcher order whatever order they opened in: \(order.ids.map { map[$0]! })")
    check(map[order.active!] == .claude, "the newest tab is active")
    var plain = TerminalTabOrder()
    let first = plain.open()
    let second = plain.open()
    check(plain.ids == [first, second], "unranked tabs still append")
}

func testRailListsTabsInLauncherOrder() {
    let (order, map) = opened([.claude, .zsh, .gemini])
    let items = TerminalRail.items(tabs: railTabs(order, map), active: order.active)
    check(items.map(\.code) == ["01", "02", "03", ""], "codes follow the launcher, the + has none: \(items.map(\.code))")
    check(items.map(\.label) == ["ZSH", "CLD", "GEM", "+"], "labels: \(items.map(\.label))")
    check(items.last?.kind == .add(.openCode), "the + starts OPEN CODE, the only idle launcher")
}

func testSwitchingLightsTheChosenTab() {
    var (order, map) = opened([.zsh, .claude, .gemini])
    let zsh = order.ids[0]
    order.activate(zsh)
    check(order.active == zsh, "switching makes the clicked tab active")
    let items = TerminalRail.items(tabs: railTabs(order, map), active: order.active)
    check(items.map(\.role) == ["accent", "railAgenda", "railAgenda", "pillAllDay"],
          "the open session is accent, live ones railAgenda, the + pillAllDay: \(items.map(\.role))")
    map[99] = .openCode
    order.activate(99)
    check(order.active == zsh, "switching to a tab that isn't there changes nothing")
}

func testPlusPicksFirstIdleLauncher() {
    check(TerminalRail.nextLauncher(live: []) == .zsh, "an empty pane starts the shell")
    check(TerminalRail.nextLauncher(live: [.zsh, .gemini]) == .claude, "the first idle launcher, in rail order")
    check(TerminalRail.nextLauncher(live: [.zsh, .claude, .gemini]) == .openCode, "the last one left")
    check(TerminalRail.nextLauncher(live: Set(TerminalLauncher.allCases)) == nil, "nothing idle, nothing to start")
    let (order, map) = opened(TerminalLauncher.allCases)
    let items = TerminalRail.items(tabs: railTabs(order, map), active: order.active)
    check(!items.contains { if case .add = $0.kind { return true } else { return false } },
          "with every launcher live the rail shows no +")
}

func testRailClosingActiveHandsOver() {
    var (order, map) = opened([.zsh, .claude, .gemini])
    let claude = order.ids[1]
    order.activate(claude)
    order.close(claude)
    map[claude] = nil
    check(map[order.active!] == .gemini, "closing the open session hands the pane to the next panel down")
    let items = TerminalRail.items(tabs: railTabs(order, map), active: order.active)
    check(items.map(\.label) == ["ZSH", "GEM", "+"], "the closed launcher goes idle: \(items.map(\.label))")
    check(items.last?.kind == .add(.claude), "and the + would start it again")
}

func testLauncherLabels() {
    check(TerminalLauncher.allCases.map(\.code) == ["01", "02", "03", "04"], "codes 01 to 04")
    check(TerminalLauncher.allCases.map(\.railLabel) == ["ZSH", "CLD", "GEM", "OPC"], "rail labels")
    check(TerminalLauncher.allCases.map(\.title) == ["TERMINAL", "CLAUDE", "GEMINI", "OPEN CODE"],
          "top-bar titles keep the QUICK names")
    check(TerminalLauncher.zsh.argv == ["/bin/zsh", "-l", "-i"], "the shell is a login, interactive zsh")
    let claude = TerminalLauncher.claude.argv
    check(claude.prefix(4) == ["/bin/zsh", "-l", "-i", "-c"] && claude.last?.contains("exec claude") == true,
          "a CLI starts through a login zsh so PATH comes from ~/.zshrc")
    check(claude.last?.contains("exec /bin/zsh -l -i") == true, "a missing CLI leaves a shell, not a vanished tab")
}
