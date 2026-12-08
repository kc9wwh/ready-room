import Foundation

let quickLaunchTests: [(String, () throws -> Void)] = [
    ("testShellArgv", testShellArgv),
    ("testClaudeArgv", testClaudeArgv),
    ("testAntigravityArgv", testAntigravityArgv),
    ("testOpenCodeArgv", testOpenCodeArgv),
    ("testQuickLaunchSwitching", testQuickLaunchSwitching),
]

func testShellArgv() {
    check(QuickLaunch.shell.argv == ["/bin/zsh", "-l", "-i"], "shell argv \(QuickLaunch.shell.argv)")
    check(QuickLaunch.shell.label == "TUI", "label \(QuickLaunch.shell.label)")
}

func testClaudeArgv() {
    let argv = QuickLaunch.claude.argv
    check(Array(argv.prefix(4)) == ["/bin/zsh", "-l", "-i", "-c"], "prefix \(argv)")
    check(argv.count == 5, "count \(argv.count)")
    let command = argv.last ?? ""
    check(command.contains("command -v claude"), "checks claude: \(command)")
    check(command.contains("exec claude"), "execs claude: \(command)")
    check(command.contains("claude not found on PATH"), "says when missing: \(command)")
    check(command.contains("exec /bin/zsh -l -i"), "falls back to a shell: \(command)")
    check(QuickLaunch.claude.label == "CLAUDE", "label \(QuickLaunch.claude.label)")
}

func testOpenCodeArgv() {
    let argv = QuickLaunch.openCode.argv
    check(Array(argv.prefix(4)) == ["/bin/zsh", "-l", "-i", "-c"], "prefix \(argv)")
    let command = argv.last ?? ""
    check(command.contains("command -v opencode"), "checks opencode: \(command)")
    check(command.contains("exec opencode"), "execs opencode: \(command)")
    check(!command.contains("claude"), "doesn't run claude: \(command)")
    check(QuickLaunch.openCode.label == "OPEN CODE", "label \(QuickLaunch.openCode.label)")
}

func testAntigravityArgv() {
    let argv = QuickLaunch.antigravity.argv
    check(Array(argv.prefix(4)) == ["/bin/zsh", "-l", "-i", "-c"], "prefix \(argv)")
    let command = argv.last ?? ""
    check(command.contains("export PATH=\"$HOME/.gemini/bin:$PATH\""), "finds agy outside the login PATH: \(command)")
    check(command.contains("command -v agy"), "checks agy: \(command)")
    check(command.contains("exec agy"), "execs agy: \(command)")
    check(QuickLaunch.antigravity.label == "GEMINI", "label \(QuickLaunch.antigravity.label)")
}

func testQuickLaunchSwitching() {
    typealias R = QuickLaunchRules
    check(R.action(for: .shell, current: nil, isOpen: false) == .open(.shell), "no session opens one")
    check(R.action(for: .claude, current: .claude, isOpen: true) == .minimize, "same launcher, open: toggles")
    check(R.action(for: .claude, current: .claude, isOpen: false) == .resume, "same launcher, minimized: resumes")
    check(R.action(for: .openCode, current: .claude, isOpen: true) == .replace(.openCode), "different launcher replaces")
    check(R.action(for: .shell, current: .openCode, isOpen: false) == .replace(.shell), "different launcher replaces a minimized one")
    check(R.action(for: .antigravity, current: .openCode, isOpen: true) == .replace(.antigravity), "GEMINI replaces too")
}
