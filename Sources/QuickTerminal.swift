import Foundation

/// A CLI the COMMS QUICK section launches in its own TUI flyout.
enum QuickTerminalKind: String, CaseIterable, Hashable {
    case tui
    case claude
    case gemini
    case openCode

    /// The QUICK pill's label.
    var label: String {
        switch self {
        case .tui: return "TUI"
        case .claude: return "CLAUDE"
        case .gemini: return "GEMINI"
        case .openCode: return "OPEN CODE"
        }
    }

    /// The flyout's top-bar title.
    var title: String {
        switch self {
        case .tui: return "TERMINAL"
        case .claude: return "CLAUDE"
        case .gemini: return "GEMINI"
        case .openCode: return "OPEN CODE"
        }
    }

    /// The flyout's bottom rail code.
    var railCode: String {
        switch self {
        case .tui: return "ZSH"
        case .claude: return "CLD"
        case .gemini: return "GEM"
        case .openCode: return "OPC"
        }
    }

    var tooltip: String {
        switch self {
        case .tui: return "Open a terminal"
        case .claude: return "Open Claude Code in the terminal"
        case .gemini: return "Open the Gemini CLI in the terminal"
        case .openCode: return "Open OpenCode in the terminal"
        }
    }

    /// The PTY's argv. CLIs start through a login, interactive zsh so PATH comes from ~/.zshrc, where they're installed.
    var argv: [String] {
        switch self {
        case .tui: return ["/bin/zsh", "-l", "-i"]
        case .claude: return Self.cliArgv("claude")
        // This Mac's Gemini CLI installs as `agy` in ~/.gemini/bin; try `gemini` first, then that.
        case .gemini: return Self.cliArgv("gemini", path: ["$HOME/.gemini/bin"], fallback: "agy")
        case .openCode: return Self.cliArgv("opencode")
        }
    }

    static func cliArgv(_ binary: String, path: [String] = [], fallback: String? = nil) -> [String] {
        ["/bin/zsh", "-l", "-i", "-c", cliCommand(binary, path: path, fallback: fallback)]
    }

    /// Runs the CLI, or says it's missing and leaves a shell open, so the flyout never closes without a word.
    /// `path` entries are prepended for CLIs installed outside the login PATH. `fallback` is another name to try,
    /// for a CLI that renamed itself.
    static func cliCommand(_ binary: String, path: [String] = [], fallback: String? = nil) -> String {
        let pathLine = path.isEmpty ? "" : "export PATH=\"\(path.joined(separator: ":")):$PATH\"\n"
        let names = [binary] + (fallback.map { [$0] } ?? [])
        let attempts = names.map { "if command -v \($0) >/dev/null 2>&1; then exec \($0); fi" }
            .joined(separator: "\n")
        return """
        \(pathLine)\(attempts)
        printf '%s\\n' '\(binary) not found on PATH.'
        printf '%s\\n' 'Opening a login shell instead.'
        exec /bin/zsh -l -i
        """
    }
}

/// Where one QUICK launcher's terminal session stands, for its pill.
enum QuickTerminalStatus: Equatable {
    case idle
    case open
    case minimized
}

/// What a QUICK pill tap does to that launcher's session.
enum QuickTerminalTap: Equatable {
    case start(QuickTerminalKind)
    case minimize(QuickTerminalKind)
    case restore(QuickTerminalKind)
}

/// What the tracked terminals ask of the side panel's float rule.
struct QuickTerminalFloat: Equatable {
    /// One has the keyboard.
    var focused = false
    /// One is open and pinned above other apps.
    var pinned = false
}

/// The four launchers' sessions: each keeps its own, one is out at a time, and the rest stay live minimized.
struct QuickTerminalSessions: Equatable {
    private(set) var statuses: [QuickTerminalKind: QuickTerminalStatus] = [:]

    func status(of kind: QuickTerminalKind) -> QuickTerminalStatus { statuses[kind] ?? .idle }

    /// A pill tap. The same launcher toggles; another one comes back or starts fresh, and the open one only shrinks.
    mutating func tap(_ kind: QuickTerminalKind) -> QuickTerminalTap {
        switch status(of: kind) {
        case .open:
            minimized(kind)
            return .minimize(kind)
        case .minimized:
            minimizeOpen(except: kind)
            statuses[kind] = .open
            return .restore(kind)
        case .idle:
            minimizeOpen(except: kind)
            statuses[kind] = .open
            return .start(kind)
        }
    }

    /// A flyout shrank, from its pill or because another surface took the slot: its session keeps running.
    mutating func minimized(_ kind: QuickTerminalKind) {
        guard status(of: kind) != .idle else { return }
        statuses[kind] = .minimized
    }

    /// The sidebar is going away: every open terminal shrinks, none ends.
    mutating func minimizeAll() {
        for kind in QuickTerminalKind.allCases where status(of: kind) == .open {
            statuses[kind] = .minimized
        }
    }

    /// A session ended: CLOSE ✕, ⌘W, its process exiting, or app shutdown.
    mutating func ended(_ kind: QuickTerminalKind) { statuses[kind] = nil }

    /// The terminals' part in the side panel's float rule: any focused flyout, or any open and pinned one.
    static func float(_ flyouts: [(kind: QuickTerminalKind, focused: Bool, open: Bool, pinned: Bool)]) -> QuickTerminalFloat {
        var result = QuickTerminalFloat()
        for flyout in flyouts {
            if flyout.focused { result.focused = true }
            if flyout.open && flyout.pinned { result.pinned = true }
        }
        return result
    }

    private mutating func minimizeOpen(except kind: QuickTerminalKind) {
        for other in QuickTerminalKind.allCases where other != kind && status(of: other) == .open {
            statuses[other] = .minimized
        }
    }
}
