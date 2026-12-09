import CoreGraphics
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
    ("testRailNumbersShellTabsAndOffersPlus", testRailNumbersShellTabsAndOffersPlus),
    ("testSwitchingLightsTheChosenTab", testSwitchingLightsTheChosenTab),
    ("testRailClosingActiveHandsOver", testRailClosingActiveHandsOver),
    ("testPlusHidesAtTheRailLimit", testPlusHidesAtTheRailLimit),
    ("testTabPanelsFitAboveTheQuickPanel", testTabPanelsFitAboveTheQuickPanel),
    ("testTabsRunALoginShell", testTabsRunALoginShell),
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

// MARK: - Shell tabs on the rail

/// Opens `n` tabs and returns the order with the rail's view of them.
private func opened(_ n: Int) -> TerminalTabOrder {
    var order = TerminalTabOrder()
    for _ in 0..<n { _ = order.open() }
    return order
}

private func railTabs(_ order: TerminalTabOrder) -> [TerminalRailTab] {
    order.ids.map { TerminalRailTab(id: $0) }
}

func testRailNumbersShellTabsAndOffersPlus() {
    let order = opened(3)
    let items = TerminalRail.items(tabs: railTabs(order), active: order.active)
    check(items.map(\.code) == ["01", "02", "03", ""], "panels number down the rail, the + has none: \(items.map(\.code))")
    check(items.map(\.label) == ["ZSH", "ZSH", "ZSH", "+"], "every tab is a shell: \(items.map(\.label))")
    check(items.last?.kind == .add, "the + opens another shell")
}

func testSwitchingLightsTheChosenTab() {
    var order = opened(3)
    let first = order.ids[0]
    order.activate(first)
    let items = TerminalRail.items(tabs: railTabs(order), active: order.active)
    check(items.map(\.role) == ["accent", "railAgenda", "railAgenda", "pillAllDay"],
          "the open tab is accent, the others railAgenda, the + pillAllDay: \(items.map(\.role))")
    order.activate(99)
    check(order.active == first, "switching to a tab that isn't there changes nothing")
}

func testRailClosingActiveHandsOver() {
    var order = opened(3)
    let middle = order.ids[1]
    let last = order.ids[2]
    order.activate(middle)
    order.close(middle)
    check(order.active == last, "closing the open tab hands the pane to the next panel down")
    let items = TerminalRail.items(tabs: railTabs(order), active: order.active)
    check(items.map(\.code) == ["01", "02", ""], "the rail renumbers, as \u{2318}1-9 do: \(items.map(\.code))")
}

func testPlusHidesAtTheRailLimit() {
    let order = opened(TerminalRail.maxTabs)
    let items = TerminalRail.items(tabs: railTabs(order), active: order.active)
    check(!items.contains { $0.kind == .add }, "a full rail shows no +")
    check(TerminalRail.canOpen(count: TerminalRail.maxTabs - 1) && !TerminalRail.canOpen(count: TerminalRail.maxTabs),
          "\u{2318}T stops at the limit too")
}

func testTabPanelsFitAboveTheQuickPanel() {
    for n in 1...TerminalRail.maxTabs {
        let h = TerminalRailLayout.tabHeight(count: n)
        let add = n < TerminalRail.maxTabs ? TerminalRailLayout.addHeight + LCARSSpec.panelGap : 0
        let used = CGFloat(n) * h + CGFloat(n - 1) * LCARSSpec.panelGap + add
        check(used <= TerminalRailLayout.tabBudget + 0.5, "\(n) tabs fit the rail: \(used) of \(TerminalRailLayout.tabBudget)")
        check(h >= TerminalRailLayout.minTabHeight && h <= TerminalRailLayout.maxTabHeight, "\(n) tabs: \(h) high")
    }
    check(TerminalRailLayout.tabHeight(count: 1) == TerminalRailLayout.maxTabHeight, "a lone tab is full height")
}

func testTabsRunALoginShell() {
    check(TerminalShell.argv == ["/bin/zsh", "-l", "-i"], "a tab is a login, interactive zsh")
}
