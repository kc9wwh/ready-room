import Foundation

// HTML for a debrief's markdown, for the pasteboard flavour rich editors (Google Docs, Notes, Mail) read.
// The reader draws the blocks itself; this is only what a paste hands to another app.

extension MissionMarkdown {
    /// Whether text carries markdown worth converting on paste: a heading, list, fence, quote, table or
    /// inline emphasis. Plain prose and code stay as they are.
    static func looksLikeMarkdown(_ text: String) -> Bool {
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("# ") || line.hasPrefix("```") || line.hasPrefix("> ") { return true }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") { return true }
            if isOrdered(line) { return true }
            if line.contains("|"), line.contains("---") { return true }
        }
        return text.contains("**") || text.contains("`") || text.contains("](http")
    }

    private static func isOrdered(_ line: String) -> Bool {
        guard let dot = line.firstIndex(where: { $0 == "." || $0 == ")" }) else { return false }
        let head = line[..<dot]
        return !head.isEmpty && head.allSatisfy(\.isNumber)
    }

    /// The debrief as simple semantic HTML: headings, lists, quotes, code, rules, tables and the inline
    /// emphasis Foundation's markdown parser finds.
    static func html(_ text: String) -> String {
        var out: [String] = []
        var lists: [(depth: Int, ordered: Bool)] = []

        func closeList() {
            guard let last = lists.popLast() else { return }
            out.append(last.ordered ? "</ol>" : "</ul>")
        }
        func closeLists() {
            while !lists.isEmpty { closeList() }
        }
        func openList(ordered: Bool, depth: Int) {
            while let last = lists.last, last.depth > depth { closeList() }
            if let last = lists.last, last.depth == depth {
                if last.ordered == ordered { return }
                closeList()
            }
            out.append(ordered ? "<ol>" : "<ul>")
            lists.append((depth, ordered))
        }

        for block in blocks(text) {
            switch block {
            case .heading(let level, let text):
                closeLists()
                let tag = "h\(min(max(level, 1), 6))"
                out.append("<\(tag)>\(inline(text))</\(tag)>")
            case .bullet(let text, let depth):
                openList(ordered: false, depth: depth)
                out.append("<li>\(inline(text))</li>")
            case .number(let text, let depth):
                openList(ordered: true, depth: depth)
                out.append("<li>\(inline(text))</li>")
            case .quote(let text):
                closeLists()
                out.append("<blockquote>\(inline(text))</blockquote>")
            case .code(let text):
                closeLists()
                out.append("<pre><code>\(escape(text))</code></pre>")
            case .rule:
                closeLists()
                out.append("<hr>")
            case .table(let headers, let rows):
                closeLists()
                out.append(table(headers, rows))
            case .paragraph(let text):
                closeLists()
                out.append("<p>\(inline(text))</p>")
            }
        }
        closeLists()
        return out.joined(separator: "\n")
    }

    private static func table(_ headers: [String], _ rows: [[String]]) -> String {
        var out = "<table><thead><tr>"
        out += headers.map { "<th>\(inline($0))</th>" }.joined()
        out += "</tr></thead>"
        if !rows.isEmpty {
            out += "<tbody>"
            for row in rows {
                out += "<tr>" + row.map { "<td>\(inline($0))</td>" }.joined() + "</tr>"
            }
            out += "</tbody>"
        }
        return out + "</table>"
    }

    /// Inline markdown to HTML: Foundation finds the emphasis and links, and each run becomes its tags.
    private static func inline(_ s: String) -> String {
        guard let parsed = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        else { return escape(s) }
        var out = ""
        for run in parsed.runs {
            let chunk = escape(String(parsed[run.range].characters))
            var open = ""
            var close = ""
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) { open += "<code>"; close = "</code>" + close }
                if intent.contains(.stronglyEmphasized) { open += "<strong>"; close = "</strong>" + close }
                if intent.contains(.emphasized) { open += "<em>"; close = "</em>" + close }
                if intent.contains(.strikethrough) { open += "<s>"; close = "</s>" + close }
            }
            if let link = run.link {
                open += "<a href=\"\(escapeAttribute(link.absoluteString))\">"
                close += "</a>"
            }
            out += open + chunk + close
        }
        return out
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttribute(_ s: String) -> String {
        escape(s).replacingOccurrences(of: "\"", with: "&quot;")
    }
}
