import Foundation

let quickTerminalTests: [(String, () throws -> Void)] = [
    ("testFirstTapStarts", testFirstTapStarts),
    ("testLauncherPillShowsThePaneWithoutMinimizing", testLauncherPillShowsThePaneWithoutMinimizing),
    ("testSamePillToggles", testSamePillToggles),
    ("testMinimizeKeepsThePane", testMinimizeKeepsThePane),
    ("testEndedResets", testEndedResets),
    ("testTabCountMirrorsPane", testTabCountMirrorsPane),
    ("testFloatFollowsFocusAndPin", testFloatFollowsFocusAndPin),
    ("testBottomBarSizeReadout", testBottomBarSizeReadout),
    ("testBottomBarStatus", testBottomBarStatus),
    ("testTopBarTitleAndCwd", testTopBarTitleAndCwd),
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

func testBottomBarSizeReadout() {
    check(TerminalBarText.size(cols: 120, rows: 27, shell: "zsh") == "120 X 27 · ZSH · UTF-8",
          "the size segment reads <cols> X <rows> · <shell> · UTF-8 (Antonio's × is too small at 13 pt)")
    check(TerminalBarText.size(cols: 89, rows: 32, shell: "/bin/zsh") == "89 X 32 · ZSH · UTF-8",
          "a shell path shows its name")
}

func testBottomBarStatus() {
    check(TerminalBarText.status(title: "gitops dry run", exit: 0, idle: "ZSH") == "GITOPS DRY RUN · EXIT 0",
          "the last command and its exit")
    check(TerminalBarText.status(title: "", exit: nil, idle: "ZSH") == "ZSH", "idle shows the shell's name")
    check(TerminalBarText.status(title: "  ", exit: 2, idle: "ZSH") == "ZSH · EXIT 2", "an exit without a title")
    check(TerminalBarText.status(title: "claude", exit: nil, idle: "CLAUDE") == "CLAUDE", "a title alone")
}

func testTopBarTitleAndCwd() {
    check(TerminalBarText.title("TERMINAL", cwd: "/Users/josh/repos/it-and-security", home: "/Users/josh")
          == "TERMINAL · ~/REPOS/IT-AND-SECURITY", "home shortens to ~")
    check(TerminalBarText.title("CLAUDE", cwd: "/Users/josh", home: "/Users/josh") == "CLAUDE · ~", "home itself")
    check(TerminalBarText.title("TERMINAL", cwd: "/tmp", home: "/Users/josh") == "TERMINAL · /TMP", "outside home")
    check(TerminalBarText.title("TERMINAL", cwd: "/Users/joshua", home: "/Users/josh") == "TERMINAL · /USERS/JOSHUA",
          "a sibling that only starts like home stays whole")
    check(TerminalBarText.title("TERMINAL", cwd: nil, home: "/Users/josh") == "TERMINAL", "no cwd yet, the title alone")
}

/// CLAUDE, GEMINI and OPEN CODE bring the pane out (or start it) and never shrink it.
func testLauncherPillShowsThePaneWithoutMinimizing() {
    var s = QuickTerminalSessions()
    check(s.show() == .start, "an idle pane should start")
    check(s.status == .open, "the pane should be open after starting")
    check(s.show() == nil, "an open pane stays open; the launcher only switches tabs")
    check(s.status == .open, "still open")
    s.minimized()
    check(s.show() == .restore, "a shrunk pane should come back")
    check(s.status == .open, "open after restoring")
}
