import Foundation

/// A CLI the COMMS QUICK section launches in the TUI flyout.
enum QuickLaunch: String, CaseIterable, Equatable {
    case shell
    case claude
    case antigravity
    case openCode

    var label: String {
        switch self {
        case .shell: return "TUI"
        case .claude: return "CLAUDE"
        case .antigravity: return "GEMINI"
        case .openCode: return "OPEN CODE"
        }
    }

    var tooltip: String {
        switch self {
        case .shell: return "Open a terminal"
        case .claude: return "Open Claude Code in the terminal"
        case .antigravity: return "Open the Antigravity CLI in the terminal"
        case .openCode: return "Open OpenCode in the terminal"
        }
    }

    /// The PTY's argv. CLIs start through a login, interactive zsh so PATH comes from ~/.zshrc, where they're installed.
    var argv: [String] {
        switch self {
        case .shell: return ["/bin/zsh", "-l", "-i"]
        case .claude: return Self.cliArgv("claude")
        case .antigravity: return Self.cliArgv("agy", path: ["$HOME/.gemini/bin"])
        case .openCode: return Self.cliArgv("opencode")
        }
    }

    static func cliArgv(_ binary: String, path: [String] = []) -> [String] {
        ["/bin/zsh", "-l", "-i", "-c", cliCommand(binary, path: path)]
    }

    /// Runs the CLI, or says it's missing and leaves a shell open, so the flyout never closes without a word.
    /// `path` entries are prepended for CLIs installed outside the login PATH.
    static func cliCommand(_ binary: String, path: [String] = []) -> String {
        let pathLine = path.isEmpty ? "" : "export PATH=\"\(path.joined(separator: ":")):$PATH\"\n"
        return """
        \(pathLine)if command -v \(binary) >/dev/null 2>&1; then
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
