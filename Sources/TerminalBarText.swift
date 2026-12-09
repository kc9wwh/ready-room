import Foundation

/// The terminal frame's bar text: "<TITLE> · <cwd>" on top, "<status>" and "<cols> × <rows> · <shell> · UTF-8"
/// below. Uppercase, as the bars draw it.
enum TerminalBarText {
    static let separator = " · "

    /// The top bar: the launcher's title and the session's working directory, home shortened to ~.
    static func title(_ title: String, cwd: String?, home: String) -> String {
        guard let cwd, !cwd.isEmpty else { return title.uppercased() }
        return (title + separator + abbreviate(cwd, home: home)).uppercased()
    }

    /// The bottom bar's status: the title the running program set, with the last exit when shell integration
    /// reports one; the launcher's idle name when there's no title.
    static func status(title: String, exit: Int?, idle: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? idle : trimmed
        let text = exit.map { name + separator + "EXIT \($0)" } ?? name
        return text.uppercased()
    }

    /// The bottom bar's size readout.
    static func size(cols: Int, rows: Int, shell: String) -> String {
        let name = (shell as NSString).lastPathComponent
        return "\(cols) X \(rows)\(separator)\(name)\(separator)UTF-8".uppercased()
    }

    private static func abbreviate(_ path: String, home: String) -> String {
        guard !home.isEmpty else { return path }
        if path == home { return "~" }
        let prefix = home.hasSuffix("/") ? home : home + "/"
        return path.hasPrefix(prefix) ? "~/" + path.dropFirst(prefix.count) : path
    }
}
