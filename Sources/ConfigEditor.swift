import Foundation

/// The editor "Open Config…" opens config.json with in the built-in TUI: nvim, then vim, then nano.
/// A login shell does the finding, so Homebrew, MacPorts and system installs all count; the pure
/// parts below pick from its answer and build the command line.
enum ConfigEditor {
    /// Preference order: the first installed editor wins.
    static let candidates = ["nvim", "vim", "nano"]

    /// The one line a login shell runs to find the first installed editor.
    static var lookup: String {
        candidates.map { "command -v \($0)" }.joined(separator: " || ")
    }

    /// The first installed editor's path in a `lookup` run's output, or nil when none is installed.
    /// Whatever the shell's rc files printed is ignored; only an absolute path counts.
    static func firstPath(in output: String) -> String? {
        output.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("/") }
    }

    /// The line that opens `file` in `editor`, each part single-quoted so no space, quote or dollar
    /// in either path is read as shell syntax.
    static func command(editor: String, file: String) -> String {
        "\(quoted(editor)) \(quoted(file))"
    }

    private static func quoted(_ text: String) -> String {
        "'\(text.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    // MARK: Live (outside tests/run.sh: it spawns a shell)

    /// `zsh -lc '<lookup>'`, given five seconds; "" when the shell fails or runs out of time.
    static func loginShellLookup() -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", lookup]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let deadline = Date().addingTimeInterval(5)
        while p.isRunning && Date() < deadline { usleep(50_000) }
        if p.isRunning { p.terminate(); return "" }
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
}