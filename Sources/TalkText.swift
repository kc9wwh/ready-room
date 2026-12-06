import Foundation

/// Strips a trailing fenced block (` ```...`) as text streams, without delaying normal prose.
struct FenceGate {
    private var closed = false
    private var atLineStart = true
    private var held = ""

    mutating func append(_ piece: String) -> String {
        guard !closed, !piece.isEmpty else { return "" }
        var out = ""
        for ch in piece {
            if !atLineStart {
                out.append(ch)
                if ch == "\n" { atLineStart = true }
                continue
            }
            held.append(ch)
            if ch == "\n" {
                out += held
                held = ""
                continue
            }
            let trimmed = held.drop { $0 == " " || $0 == "\t" || $0 == "\r" }
            if trimmed == "```" {
                closed = true
                held = ""
                break
            }
            if !(trimmed.isEmpty || "```".hasPrefix(trimmed)) {
                out += held
                held = ""
                atLineStart = false
            }
        }
        return out
    }

    mutating func flush() -> String {
        defer { held = "" }
        return closed ? "" : held
    }

    static func visible(_ full: String) -> String {
        var gate = FenceGate()
        return gate.append(full) + gate.flush()
    }
}
