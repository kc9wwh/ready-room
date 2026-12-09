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
