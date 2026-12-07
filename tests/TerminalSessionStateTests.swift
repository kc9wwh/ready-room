import Foundation

let terminalSessionStateTests: [(String, () throws -> Void)] = [
    ("testSessionStartsOnlyOnce", testSessionStartsOnlyOnce),
    ("testClosedSessionCannotRestart", testClosedSessionCannotRestart),
    ("testFreshSessionCanStartAfterClose", testFreshSessionCanStartAfterClose),
]

func testSessionStartsOnlyOnce() {
    var state = TerminalSessionState()
    check(state.start(), "first start succeeds")
    check(state.isRunning, "session is running")
    check(!state.start(), "second start is ignored")
}

func testClosedSessionCannotRestart() {
    var state = TerminalSessionState()
    check(state.start(), "start")
    check(state.close(), "first close reports a transition")
    check(!state.close(), "second close is idempotent")
    check(!state.start(), "a closed session cannot restart")
    check(!state.isRunning, "closed session is not running")
}

func testFreshSessionCanStartAfterClose() {
    var first = TerminalSessionState()
    check(first.start(), "first session starts")
    check(first.close(), "first session closes")
    var replacement = TerminalSessionState()
    check(replacement.start(), "replacement session starts after the old one closes")
    check(replacement.isRunning, "replacement is running")
}
