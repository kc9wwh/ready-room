import Foundation

let quickLaunchTests: [(String, () throws -> Void)] = [
    ("testShellArgv", testShellArgv),
    ("testClaudeArgv", testClaudeArgv),
    ("testOpenCodeArgv", testOpenCodeArgv),
    ("testQuickLaunchSwitching", testQuickLaunchSwitching),
    ("testAntigravityLocation", testAntigravityLocation),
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

func testQuickLaunchSwitching() {
    typealias R = QuickLaunchRules
    check(R.action(for: .shell, current: nil, isOpen: false) == .open(.shell), "no session opens one")
    check(R.action(for: .claude, current: .claude, isOpen: true) == .minimize, "same launcher, open: toggles")
    check(R.action(for: .claude, current: .claude, isOpen: false) == .resume, "same launcher, minimized: resumes")
    check(R.action(for: .openCode, current: .claude, isOpen: true) == .replace(.openCode), "different launcher replaces")
    check(R.action(for: .shell, current: .openCode, isOpen: false) == .replace(.shell), "different launcher replaces a minimized one")
}

func testAntigravityLocation() {
    let home = "/Users/josh"
    let urls = AntigravityLocation.candidates(home: home)
    check(urls.map(\.path) == ["/Applications/Antigravity.app", "\(home)/Applications/Antigravity.app"], "order \(urls)")
    check(AntigravityLocation.findApplication(home: home) { $0 == urls[1].path }?.path == urls[1].path, "user app")
    check(AntigravityLocation.findApplication(home: home) { _ in false } == nil, "none found")
    check(AntigravityLocation.bundleIdentifier == "com.google.antigravity", "bundle id")
}
