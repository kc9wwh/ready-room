import Foundation

/// One terminal session starts once and closes once; its owner replaces it for the next shell.
struct TerminalSessionState {
    private(set) var isRunning = false
    private var closed = false

    mutating func start() -> Bool {
        guard !isRunning, !closed else { return false }
        isRunning = true
        return true
    }

    mutating func close() -> Bool {
        guard !closed else { return false }
        closed = true
        isRunning = false
        return true
    }
}
