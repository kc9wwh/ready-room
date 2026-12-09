import Foundation

let quickTerminalTests: [(String, () throws -> Void)] = [
    ("testFirstTapStarts", testFirstTapStarts),
    ("testSamePillToggles", testSamePillToggles),
    ("testMinimizeKeepsThePane", testMinimizeKeepsThePane),
    ("testEndedResets", testEndedResets),
    ("testTabCountMirrorsPane", testTabCountMirrorsPane),
    ("testFloatFollowsFocusAndPin", testFloatFollowsFocusAndPin),
]

func testFirstTapStarts() {
    var sessions = QuickTerminalSessions()
    check(sessions.status == .idle, "starts idle")
    check(sessions.tap() == .start, "the first tap starts the pane")
    check(sessions.status == .open, "it's open")
}

func testSamePillToggles() {
    var sessions = QuickTerminalSessions()
    _ = sessions.tap()
    check(sessions.tap() == .minimize, "the same pill minimizes")
    check(sessions.status == .minimized, "minimized, still live")
    check(sessions.tap() == .restore, "the same pill restores")
    check(sessions.status == .open, "open again")
}

func testMinimizeKeepsThePane() {
    var sessions = QuickTerminalSessions()
    _ = sessions.tap()
    sessions.minimized()
    check(sessions.status == .minimized, "hiding the sidebar only minimizes")
    check(sessions.tap() == .restore, "and the pane restores")
    sessions.minimized()
    sessions.ended()
    sessions.minimized()
    check(sessions.status == .idle, "minimizing a dead pane leaves the pill idle")
}

func testEndedResets() {
    var sessions = QuickTerminalSessions()
    _ = sessions.tap()
    sessions.setTabCount(3)
    sessions.ended()
    check(sessions.status == .idle, "the pill clears when the last tab ends")
    check(sessions.tabCount == 0, "and the count goes with it")
    check(sessions.tap() == .start, "the next tap starts fresh")
}

func testTabCountMirrorsPane() {
    var sessions = QuickTerminalSessions()
    _ = sessions.tap()
    sessions.setTabCount(3)
    check(sessions.tabCount == 3, "the pill shows how many shells are live")
}

func testFloatFollowsFocusAndPin() {
    check(QuickTerminalFloat.from(focused: false, open: false, pinned: false) == QuickTerminalFloat(),
          "a closed pane asks for nothing")
    let hiddenPinned = QuickTerminalFloat.from(focused: false, open: false, pinned: true)
    check(!hiddenPinned.focused && !hiddenPinned.pinned, "a minimized pinned pane doesn't float")
    let focused = QuickTerminalFloat.from(focused: true, open: true, pinned: false)
    check(focused.focused && !focused.pinned, "focus alone counts")
    let pinned = QuickTerminalFloat.from(focused: false, open: true, pinned: true)
    check(!pinned.focused && pinned.pinned, "open and pinned counts without focus")
}
