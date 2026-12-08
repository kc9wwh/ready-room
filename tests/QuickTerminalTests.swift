import Foundation

let quickTerminalTests: [(String, () throws -> Void)] = [
    ("testQuickTerminalMetadata", testQuickTerminalMetadata),
    ("testTuiArgv", testTuiArgv),
    ("testClaudeArgv", testClaudeArgv),
    ("testGeminiArgv", testGeminiArgv),
    ("testOpenCodeArgv", testOpenCodeArgv),
    ("testSameLauncherToggles", testSameLauncherToggles),
    ("testIndependentSessionLifecycle", testIndependentSessionLifecycle),
    ("testMinimizeAllKeepsSessions", testMinimizeAllKeepsSessions),
    ("testMultiFlyoutFloat", testMultiFlyoutFloat),
]

func testQuickTerminalMetadata() {
    check(QuickTerminalKind.allCases == [.tui, .claude, .gemini, .openCode], "order \(QuickTerminalKind.allCases)")
    check(QuickTerminalKind.allCases.map(\.label) == ["TUI", "CLAUDE", "GEMINI", "OPEN CODE"],
          "labels \(QuickTerminalKind.allCases.map(\.label))")
    check(QuickTerminalKind.allCases.map(\.title) == ["TERMINAL", "CLAUDE", "GEMINI", "OPEN CODE"],
          "titles \(QuickTerminalKind.allCases.map(\.title))")
    check(QuickTerminalKind.allCases.map(\.railCode) == ["ZSH", "CLD", "GEM", "OPC"],
          "rail codes \(QuickTerminalKind.allCases.map(\.railCode))")
    let titles = QuickTerminalKind.allCases.map(\.title)
    let rails = QuickTerminalKind.allCases.map(\.railCode)
    check(Set(titles).count == titles.count && Set(rails).count == rails.count, "titles and codes are distinct")
}

func testTuiArgv() {
    check(QuickTerminalKind.tui.argv == ["/bin/zsh", "-l", "-i"], "tui argv \(QuickTerminalKind.tui.argv)")
}

func testClaudeArgv() {
    let argv = QuickTerminalKind.claude.argv
    check(Array(argv.prefix(4)) == ["/bin/zsh", "-l", "-i", "-c"], "prefix \(argv)")
    check(argv.count == 5, "count \(argv.count)")
    let command = argv.last ?? ""
    check(command.contains("command -v claude"), "checks claude: \(command)")
    check(command.contains("exec claude"), "execs claude: \(command)")
    check(command.contains("claude not found on PATH"), "says when missing: \(command)")
    check(command.contains("exec /bin/zsh -l -i"), "leaves a shell open: \(command)")
    check(!command.contains("opencode") && !command.contains("gemini"), "only runs claude: \(command)")
}

func testGeminiArgv() {
    let argv = QuickTerminalKind.gemini.argv
    check(Array(argv.prefix(4)) == ["/bin/zsh", "-l", "-i", "-c"], "prefix \(argv)")
    let command = argv.last ?? ""
    check(command.contains("export PATH=\"$HOME/.gemini/bin:$PATH\""),
          "finds the Gemini CLI outside the login PATH: \(command)")
    check(command.contains("command -v gemini") && command.contains("exec gemini"), "tries gemini: \(command)")
    check(command.contains("command -v agy") && command.contains("exec agy"), "falls back to this Mac's agy: \(command)")
    check(command.contains("gemini not found on PATH"), "says when missing: \(command)")
    check(command.contains("exec /bin/zsh -l -i"), "leaves a shell open: \(command)")
    check(!command.contains("claude") && !command.contains("opencode"), "only runs Gemini: \(command)")
}

func testOpenCodeArgv() {
    let argv = QuickTerminalKind.openCode.argv
    check(Array(argv.prefix(4)) == ["/bin/zsh", "-l", "-i", "-c"], "prefix \(argv)")
    let command = argv.last ?? ""
    check(command.contains("command -v opencode"), "checks opencode: \(command)")
    check(command.contains("exec opencode"), "execs opencode: \(command)")
    check(command.contains("opencode not found on PATH"), "says when missing: \(command)")
    check(!command.contains("claude") && !command.contains("gemini"), "only runs opencode: \(command)")
}

func testSameLauncherToggles() {
    var sessions = QuickTerminalSessions()
    check(sessions.status(of: .tui) == .idle, "starts idle")
    check(sessions.tap(.tui) == .start(.tui), "the first tap starts a session")
    check(sessions.status(of: .tui) == .open, "it's open")
    check(sessions.tap(.tui) == .minimize(.tui), "the same pill minimizes")
    check(sessions.status(of: .tui) == .minimized, "minimized, still live")
    check(sessions.tap(.tui) == .restore(.tui), "the same pill restores")
    check(sessions.status(of: .tui) == .open, "open again")
}

func testIndependentSessionLifecycle() {
    var sessions = QuickTerminalSessions()
    _ = sessions.tap(.tui)
    check(sessions.tap(.claude) == .start(.claude), "another launcher starts its own")
    check(sessions.status(of: .tui) == .minimized, "the first one is minimized, not ended")
    check(sessions.status(of: .claude) == .open, "the new one is open")
    check(sessions.tap(.tui) == .restore(.tui), "switching back restores the exact live session")
    check(sessions.status(of: .claude) == .minimized, "Claude keeps running in the background")
    check(sessions.tap(.claude) == .restore(.claude), "Claude comes back too")
    check(sessions.status(of: .tui) == .minimized, "TUI is still alive")
    sessions.ended(.claude)
    check(sessions.status(of: .claude) == .idle, "an explicit close ends only Claude")
    check(sessions.status(of: .tui) == .minimized, "TUI is untouched")
    check(sessions.tap(.claude) == .start(.claude), "a closed launcher starts fresh")
    check(sessions.status(of: .tui) == .minimized, "the fresh start leaves TUI running")
}

func testMinimizeAllKeepsSessions() {
    var sessions = QuickTerminalSessions()
    _ = sessions.tap(.openCode)
    sessions.minimizeAll()
    check(sessions.status(of: .openCode) == .minimized, "hiding the sidebar only minimizes")
    check(sessions.tap(.openCode) == .restore(.openCode), "and the session restores")
    sessions.ended(.openCode)
    sessions.minimizeAll()
    check(sessions.status(of: .openCode) == .idle, "ending it clears the pill")
}

func testMultiFlyoutFloat() {
    typealias F = QuickTerminalSessions
    func flyout(_ kind: QuickTerminalKind, focused: Bool = false, open: Bool = false,
                pinned: Bool = false) -> (kind: QuickTerminalKind, focused: Bool, open: Bool, pinned: Bool) {
        (kind: kind, focused: focused, open: open, pinned: pinned)
    }
    check(F.float([]) == QuickTerminalFloat(), "no terminals asks for nothing")
    let pinnedMinimized = F.float([flyout(.tui), flyout(.claude, pinned: true)])
    check(!pinnedMinimized.focused && !pinnedMinimized.pinned, "a minimized pinned session doesn't float")
    let focused = F.float([flyout(.tui), flyout(.claude, focused: true, open: true)])
    check(focused.focused && !focused.pinned, "any focused flyout counts")
    let pinned = F.float([flyout(.tui, open: true, pinned: true), flyout(.openCode)])
    check(!pinned.focused && pinned.pinned, "any open pinned flyout counts")
    let both = F.float([flyout(.tui, focused: true, open: true), flyout(.gemini, open: true, pinned: true)])
    check(both.focused && both.pinned, "focus from one and pin from another both count")
}
