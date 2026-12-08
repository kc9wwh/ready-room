import Foundation

/// A CLI the COMMS QUICK section launches in the TUI flyout.
enum QuickLaunch: String, CaseIterable, Equatable {
    case shell
    case claude
    case openCode

    var label: String {
        switch self {
        case .shell: return "TUI"
        case .claude: return "CLAUDE"
        case .openCode: return "OPEN CODE"
        }
    }

    var tooltip: String {
        switch self {
        case .shell: return "Open a terminal"
        case .claude: return "Open Claude Code in the terminal"
        case .openCode: return "Open OpenCode in the terminal"
        }
    }

    /// The PTY's argv. CLIs start through a login, interactive zsh so PATH comes from ~/.zshrc, where they're installed.
    var argv: [String] {
        switch self {
        case .shell: return ["/bin/zsh", "-l", "-i"]
        case .claude: return Self.cliArgv("claude")
        case .openCode: return Self.cliArgv("opencode")
        }
    }

    static func cliArgv(_ binary: String) -> [String] {
        ["/bin/zsh", "-l", "-i", "-c", cliCommand(binary)]
    }

    /// Runs the CLI, or says it's missing and leaves a shell open, so the flyout never closes without a word.
    static func cliCommand(_ binary: String) -> String {
        """
        if command -v \(binary) >/dev/null 2>&1; then
          exec \(binary)
        else
          printf '%s\\n' '\(binary) not found on PATH.'
          printf '%s\\n' 'Opening a login shell instead.'
          exec /bin/zsh -l -i
        fi
        """
    }
}

/// What a QUICK button does to the TUI flyout that may already exist.
enum TerminalQuickAction: Equatable {
    case open(QuickLaunch)
    case minimize
    case resume
    case replace(QuickLaunch)
}

enum QuickLaunchRules {
    /// The same launcher toggles like TUI does; a different one replaces the session, so CLAUDE never re-shows zsh.
    static func action(for requested: QuickLaunch, current: QuickLaunch?, isOpen: Bool) -> TerminalQuickAction {
        guard let current else { return .open(requested) }
        guard current == requested else { return .replace(requested) }
        return isOpen ? .minimize : .resume
    }
}

/// Where the GEMINI button finds Antigravity: by the installed app's bundle id first, then these paths.
enum AntigravityLocation {
    static let bundleIdentifier = "com.google.antigravity"
    static let appName = "Antigravity"

    /// The system Applications folder first, then the user's.
    static func candidates(home: String) -> [URL] {
        ["/Applications/\(appName).app", "\(home)/Applications/\(appName).app"]
            .map { URL(fileURLWithPath: $0) }
    }

    static func findApplication(home: String, exists: (String) -> Bool) -> URL? {
        candidates(home: home).first { exists($0.path) }
    }
}
