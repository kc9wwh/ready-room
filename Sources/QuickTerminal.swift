import Foundation

/// Where the TUI pane stands, for its QUICK pill.
enum QuickTerminalStatus: Equatable {
    case idle
    case open
    case minimized
}

/// What a QUICK pill tap does to the TUI pane.
enum QuickTerminalTap: Equatable {
    case start
    case minimize
    case restore
}

/// What the TUI pane asks of the side panel's float rule.
struct QuickTerminalFloat: Equatable {
    /// The pane has the keyboard.
    var focused = false
    /// The pane is open and pinned above other apps.
    var pinned = false

    static func from(focused: Bool, open: Bool, pinned: Bool) -> QuickTerminalFloat {
        QuickTerminalFloat(focused: focused, pinned: open && pinned)
    }
}

/// The TUI pane's state as the QUICK pill sees it: whether the pane is out, shrunk, or gone, and how many
/// shell tabs it holds. The pane itself owns the tabs; this only mirrors their count.
struct QuickTerminalSessions: Equatable {
    private(set) var status: QuickTerminalStatus = .idle
    private(set) var tabCount = 0

    /// A pill tap: the same button toggles between out and shrunk, and starts the pane the first time.
    mutating func tap() -> QuickTerminalTap {
        switch status {
        case .open:
            status = .minimized
            return .minimize
        case .minimized:
            status = .open
            return .restore
        case .idle:
            status = .open
            return .start
        }
    }

    /// A launcher pill (CLAUDE, GEMINI, OPEN CODE): bring the pane out, or start it, but never shrink it.
    /// Nil when the pane is already out; the launcher then only switches tabs.
    mutating func show() -> QuickTerminalTap? {
        switch status {
        case .open: return nil
        case .minimized:
            status = .open
            return .restore
        case .idle:
            status = .open
            return .start
        }
    }

    /// The pane shrank back into the sidebar: its tabs keep running.
    mutating func minimized() {
        guard status != .idle else { return }
        status = .minimized
    }

    /// The last tab ended: the pane is gone and the next tap starts a fresh one.
    mutating func ended() {
        status = .idle
        tabCount = 0
    }

    mutating func setTabCount(_ count: Int) {
        tabCount = count
    }
}
