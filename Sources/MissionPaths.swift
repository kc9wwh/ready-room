import Foundation

/// Which of a mission's permission prompts Ready Room answers itself. Dax's settings ask before every write, and an
/// ask rule beats an allow rule, so `--allowedTools` can't approve them; a write that lands in the missions
/// folder — the team's own, another's, or its md brief at the root — is approved here instead. Everything else
/// goes to the card.
enum MissionPaths {
    /// The tools that write a file, and the input key that names it.
    static let writeTools = ["Write": "file_path", "Edit": "file_path", "MultiEdit": "file_path", "NotebookEdit": "notebook_path"]

    static func autoApproves(_ request: PermissionRequest, root: String) -> Bool {
        guard let key = writeTools[request.toolName], let path = request.input[key]?.string,
              let target = resolved(path), let base = resolved(root) else { return false }
        return target == base || target.hasPrefix(base + "/")
    }

    /// Where an absolute path really lands: symlinks resolved on the deepest part that exists (a dangling link counts
    /// as existing and fails), the rest appended, then `.` and `..` taken out. Nil for a relative path or a dangling link.
    static func resolved(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        let parts = path.split(separator: "/").map(String.init)
        for count in stride(from: parts.count, through: 0, by: -1) {
            let head = "/" + parts.prefix(count).joined(separator: "/")
            var info = stat()
            guard lstat(head, &info) == 0 else { continue }
            guard let real = realPath(head) else { return nil }
            let rest = parts.dropFirst(count)
            let joined = rest.isEmpty ? real : real + "/" + rest.joined(separator: "/")
            return URL(fileURLWithPath: joined).standardized.path
        }
        return nil
    }

    private static func realPath(_ path: String) -> String? {
        guard let c = realpath(path, nil) else { return nil }
        defer { free(c) }
        return String(cString: c)
    }
}
