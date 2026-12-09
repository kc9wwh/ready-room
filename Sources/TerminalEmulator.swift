import Foundation

/// Coordinates the PTY, parser, and screen for one terminal session. Lives on the main thread;
/// the PTY delivers output on the main queue.
final class TerminalEmulator: @unchecked Sendable {
    let screen: TerminalScreen
    private let parser: TerminalParser
    private let pty = PTYProcess()
    private var pendingOutput = Data()
    private var displayTimer: Timer?
    private var onClose: (() -> Void)?

    var onScreenUpdate: (() -> Void)?

    init(screen: TerminalScreen) {
        self.screen = screen
        let pty = self.pty
        self.parser = TerminalParser(screen: screen) { data in
            pty.write(data)
        }
    }

    /// Start a login shell in the PTY and report startup failure to the session owner.
    func start(home: String, cols: UInt16, rows: UInt16, argv: [String] = ["/bin/zsh", "-l", "-i"]) throws {
        // The wanted size may have been set while the session was stopped (the flyout does this before
        // opening): apply it to the drawing grid too, so the shell's rows always fit inside the viewport.
        screen.resize(cols: Int(cols), rows: Int(rows))
        pty.onOutput = { [weak self] data in self?.receive(data) }
        pty.onExit = { [weak self] _ in self?.didExit() }
        try pty.start(argv: argv, cwd: home, env: TerminalEnvironment.make(home: home), cols: cols, rows: rows)
    }

    func resize(cols: UInt16, rows: UInt16) {
        screen.resize(cols: Int(cols), rows: Int(rows))
        pty.resize(cols: cols, rows: rows)
        onScreenUpdate?()
    }

    func send(_ data: Data) {
        pty.write(data)
    }

    func close() {
        pty.close()
    }

    /// The child's working directory, for the top bar.
    var workingDirectory: String? { pty.workingDirectory }

    func setOnClose(_ closure: @escaping () -> Void) {
        onClose = closure
    }

    private func receive(_ data: Data) {
        pendingOutput.append(data)
        guard displayTimer == nil else { return }
        displayTimer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: false) { [weak self] _ in
            self?.flush()
        }
    }

    private func flush() {
        displayTimer?.invalidate()
        displayTimer = nil
        let data = pendingOutput
        pendingOutput.removeAll(keepingCapacity: true)
        parser.feed(data)
        onScreenUpdate?()
    }

    private func didExit() {
        flush()
        onClose?()
    }
}
