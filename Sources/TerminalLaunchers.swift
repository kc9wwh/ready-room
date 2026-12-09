import Foundation

/// A program the TUI pane runs in a session tab. The pane keeps at most one live tab per launcher, and the
/// rail lists them in this order.
enum TerminalLauncher: Int, CaseIterable, Hashable {
    case zsh
    case claude
    case gemini
    case openCode

    /// Where the tab sits on the rail.
    var rank: Int { rawValue }

    /// The rail panel's small code, "01" to "04".
    var code: String { String(format: "%02d", rawValue + 1) }

    /// The rail panel's label.
    var railLabel: String {
        switch self {
        case .zsh: return "ZSH"
        case .claude: return "CLD"
        case .gemini: return "GEM"
        case .openCode: return "OPC"
        }
    }

    /// The top bar's title, the QUICK launcher's name.
    var title: String {
        switch self {
        case .zsh: return "TERMINAL"
        case .claude: return "CLAUDE"
        case .gemini: return "GEMINI"
        case .openCode: return "OPEN CODE"
        }
    }

    /// What the bottom bar shows while nothing has reported a status.
    var idleStatus: String {
        switch self {
        case .zsh: return "ZSH"
        case .claude: return "CLAUDE"
        case .gemini: return "GEMINI"
        case .openCode: return "OPENCODE"
        }
    }

    /// The shell every launcher runs in.
    static let shell = "/bin/zsh"

    /// The PTY's argv. CLIs start through a login, interactive zsh so PATH comes from ~/.zshrc.
    var argv: [String] {
        switch self {
        case .zsh: return [Self.shell, "-l", "-i"]
        case .claude: return Self.cliArgv("claude")
        // The Gemini CLI may install as `agy` in ~/.gemini/bin; try `gemini` first, then that.
        case .gemini: return Self.cliArgv("gemini", path: ["$HOME/.gemini/bin"], fallback: "agy")
        case .openCode: return Self.cliArgv("opencode")
        }
    }

    static func cliArgv(_ binary: String, path: [String] = [], fallback: String? = nil) -> [String] {
        [shell, "-l", "-i", "-c", cliCommand(binary, path: path, fallback: fallback)]
    }

    /// Runs the CLI, or says it's missing and leaves a shell open, so a tab never vanishes without a word.
    static func cliCommand(_ binary: String, path: [String] = [], fallback: String? = nil) -> String {
        let pathLine = path.isEmpty ? "" : "export PATH=\"\(path.joined(separator: ":")):$PATH\"\n"
        let names = [binary] + (fallback.map { [$0] } ?? [])
        let attempts = names.map { "if command -v \($0) >/dev/null 2>&1; then exec \($0); fi" }
            .joined(separator: "\n")
        let notFound = "printf '%s\\n' '\(binary) not found on PATH. Opening a login shell instead.'"
        return [pathLine + attempts, notFound, "exec \(shell) -l -i"].joined(separator: "\n")
    }
}
