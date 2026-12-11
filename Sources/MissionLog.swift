import Foundation

// Past mission debriefs: the md briefs away teams leave in the missions folder, read back for the MISSION LOGS
// browser. New briefs open with YAML frontmatter (stardate, mission_number, commander, summary); older ones
// have none, so the filename and the first heading stand in.

/// The metadata block at the top of a debrief, when it has one.
struct MissionDebriefMeta: Equatable {
    var stardate: String?
    var missionNumber: String?
    var commander: String?
    var summary: String?
}

enum MissionDebrief {
    /// Splits a debrief into its frontmatter and the markdown body under it. No frontmatter, or an unclosed one,
    /// means the whole text is the body.
    static func parse(_ text: String) -> (meta: MissionDebriefMeta, body: String) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard let split = split(normalized) else { return (MissionDebriefMeta(), normalized) }
        return (meta(from: split.front), body: split.body)
    }

    /// The metadata alone, nil when there's no frontmatter at all (an old brief).
    static func metadata(in text: String) -> MissionDebriefMeta? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard let split = split(normalized) else { return nil }
        return meta(from: split.front)
    }

    private static func split(_ text: String) -> (front: [String], body: String)? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var i = 0
        while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).isEmpty { i += 1 }
        guard i < lines.count, lines[i].trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        var j = i + 1
        while j < lines.count {
            let line = lines[j].trimmingCharacters(in: .whitespaces)
            if line == "---" || line == "..." {
                return (Array(lines[(i + 1)..<j]), lines[(j + 1)...].joined(separator: "\n"))
            }
            j += 1
        }
        return nil
    }

    private static func meta(from lines: [String]) -> MissionDebriefMeta {
        var meta = MissionDebriefMeta()
        var last: String?
        for line in lines {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, !text.hasPrefix("#") else { continue }
            guard let colon = text.firstIndex(of: ":") else {
                if let last { append(text, to: last, &meta) }
                continue
            }
            let key = normalize(String(text[..<colon]))
            var value = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if value == ">" || value == "|" { value = "" }
            value = unquote(value)
            last = key
            assign(value, to: key, &meta)
        }
        return meta
    }

    private static func normalize(_ key: String) -> String {
        switch key.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "-", with: "_") {
        case "stardate", "star_date": return "stardate"
        case "mission", "mission_number", "mission_id", "number": return "mission_number"
        case "commander", "leader", "captain": return "commander"
        case "summary", "tl_dr", "tldr": return "summary"
        default: return key.lowercased()
        }
    }

    private static func assign(_ value: String, to key: String, _ meta: inout MissionDebriefMeta) {
        guard !value.isEmpty else { return }
        switch key {
        case "stardate": meta.stardate = value
        case "mission_number": meta.missionNumber = value
        case "commander": meta.commander = value
        case "summary": meta.summary = value
        default: break
        }
    }

    private static func append(_ value: String, to key: String, _ meta: inout MissionDebriefMeta) {
        guard !value.isEmpty else { return }
        switch key {
        case "stardate": meta.stardate = joined(meta.stardate, value)
        case "mission_number": meta.missionNumber = joined(meta.missionNumber, value)
        case "commander": meta.commander = joined(meta.commander, value)
        case "summary": meta.summary = joined(meta.summary, value)
        default: break
        }
    }

    private static func joined(_ old: String?, _ new: String) -> String {
        guard let old, !old.isEmpty else { return new }
        return old + " " + new
    }

    private static func unquote(_ value: String) -> String {
        var v = value
        if v.count >= 2, let first = v.first, let last = v.last, first == last, first == "\"" || first == "'" {
            v = String(v.dropFirst().dropLast())
        }
        return v.trimmingCharacters(in: .whitespaces)
    }
}

/// One past debrief, ready to list and read.
struct MissionLog: Equatable, Identifiable {
    let path: String
    let title: String
    let stardate: String
    let missionNumber: String
    let commander: String
    let summary: String
    let body: String

    var id: String { path }
    var fileName: String { (path as NSString).lastPathComponent }

    /// Reads one markdown file by path, nil when it isn't readable.
    static func read(path: String) -> MissionLog? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        return make(path: path, text: text)
    }

    /// The logs with `path` among them, reading it in when the scan missed it (a DRAFT link).
    static func including(path: String, in logs: [MissionLog]) -> [MissionLog] {
        guard !logs.contains(where: { $0.id == path }), let log = read(path: path) else { return logs }
        return sorted(logs + [log])
    }

    /// Reads one file's text into a log. Metadata wins; an old brief falls back to its filename and first
    /// heading, and its first paragraph for the summary.
    static func make(path: String, text: String) -> MissionLog {
        let parsed = MissionDebrief.parse(text)
        let base = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let named = fromFileName(base)
        let stardate = nonEmpty(parsed.meta.stardate) ?? named.stardate ?? ""
        let number = normalizedMissionNumber(parsed.meta.missionNumber) ?? named.missionNumber ?? ""
        let commander = nonEmpty(parsed.meta.commander) ?? ""
        let title = firstHeading(parsed.body) ?? firstLine(parsed.body) ?? titleFromFileName(base)
        let summary = nonEmpty(parsed.meta.summary) ?? firstParagraph(parsed.body) ?? ""
        return MissionLog(path: path, title: title, stardate: stardate, missionNumber: number,
                          commander: commander, summary: summary, body: parsed.body)
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /// M9, m9 and 9 all read M9.
    static func normalizedMissionNumber(_ raw: String?) -> String? {
        guard let raw = nonEmpty(raw) else { return nil }
        let upper = raw.uppercased()
        if upper.hasPrefix("M"), Int(upper.dropFirst()) != nil { return upper }
        if Int(upper) != nil { return "M" + upper }
        return upper
    }

    private static func fromFileName(_ base: String) -> (stardate: String?, missionNumber: String?) {
        let parts = base.split(separator: "-").map(String.init)
        let stardate = parts.first.flatMap { Double($0) != nil ? $0 : nil }
        let number = parts.lazy.compactMap { part -> String? in
            let lower = part.lowercased()
            guard lower.hasPrefix("m"), Int(lower.dropFirst()) != nil else { return nil }
            return lower.uppercased()
        }.first
        return (stardate, number)
    }

    private static func titleFromFileName(_ base: String) -> String {
        var parts = base.split(separator: "-").map(String.init)
        if let first = parts.first, Double(first) != nil { parts.removeFirst() }
        if let first = parts.first, first.lowercased().hasPrefix("m"), Int(first.dropFirst()) != nil { parts.removeFirst() }
        let title = parts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? base : title.capitalized
    }

    private static func firstHeading(_ body: String) -> String? {
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix("#") else { continue }
            let title = text.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            if !title.isEmpty { return plain(title) }
        }
        return nil
    }

    private static func firstLine(_ body: String) -> String? {
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, !text.hasPrefix("#"), !text.hasPrefix("```") else { continue }
            return plain(text)
        }
        return nil
    }

    private static func firstParagraph(_ body: String) -> String? {
        var lines: [String] = []
        var inCode = false
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("```") { inCode.toggle(); if !lines.isEmpty { break } else { continue } }
            if inCode { continue }
            if text.isEmpty {
                if !lines.isEmpty { break }
                continue
            }
            if text.hasPrefix("#") {
                if !lines.isEmpty { break }
                continue
            }
            lines.append(plain(text))
        }
        let joined = lines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return joined.isEmpty ? nil : joined
    }

    /// Markdown's markers off, for one-line titles and snippets.
    private static func plain(_ text: String) -> String {
        var out = text
        for marker in ["**", "__", "`", "*", "_"] { out = out.replacingOccurrences(of: marker, with: "") }
        if out.hasPrefix("> ") { out = String(out.dropFirst(2)) }
        return out.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Sorting and filtering

    /// Newest first: by stardate, then mission number, then path so the order is stable.
    static func sorted(_ logs: [MissionLog]) -> [MissionLog] {
        logs.sorted { a, b in
            let sa = Double(a.stardate) ?? -.greatestFiniteMagnitude
            let sb = Double(b.stardate) ?? -.greatestFiniteMagnitude
            if sa != sb { return sa > sb }
            let na = ordinal(a.missionNumber), nb = ordinal(b.missionNumber)
            if na != nb { return na > nb }
            return a.path < b.path
        }
    }

    private static func ordinal(_ number: String) -> Int {
        Int(number.drop(while: { !$0.isNumber })) ?? -1
    }

    /// Matches the query against the fields a row shows.
    static func matches(_ log: MissionLog, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        return [log.title, log.missionNumber, log.commander, log.stardate, log.summary]
            .contains { $0.lowercased().contains(q) }
    }

    static func filter(_ logs: [MissionLog], query: String) -> [MissionLog] {
        logs.filter { matches($0, query: query) }
    }
}

// MARK: - Links into the reader

/// The path of a readable local markdown file, for links that open in the mission log reader rather than Finder.
func missionLogPath(_ target: String) -> String? {
    let path = (target as NSString).expandingTildeInPath
    guard path.hasPrefix("/"), (path as NSString).pathExtension.lowercased() == "md",
          FileManager.default.isReadableFile(atPath: path) else { return nil }
    return path
}

extension MissionLink {
    /// The markdown file this link opens in the reader, when it is one.
    var markdownPath: String? { missionLogPath(target) }
}

extension DaxPanelLink {
    /// The markdown file this chip opens in the reader, when it is one.
    var markdownPath: String? { missionLogPath(target) }
}

/// Finds debriefs under the missions root: the day folders' md briefs, plus any old ones left at the root.
/// Scratch folders inside a day (or the old per-mission folders) hold working files, not debriefs, so they're
/// left out.
enum MissionLogScanner {
    static func scan(root: String, fileManager: FileManager = .default) -> [MissionLog] {
        guard !root.isEmpty else { return [] }
        let rootURL = URL(fileURLWithPath: root)
        let rootPath = rootURL.resolvingSymlinksInPath().standardized.path
        guard let walk = fileManager.enumerator(at: rootURL,
                                               includingPropertiesForKeys: [.isRegularFileKey],
                                               options: [.skipsHiddenFiles]) else { return [] }
        var logs: [MissionLog] = []
        for case let url as URL in walk {
            guard url.pathExtension.lowercased() == "md" else { continue }
            let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardized.path
            guard parent == rootPath || isDayFolder(parent, root: rootPath) else { continue }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            logs.append(MissionLog.make(path: url.path, text: text))
        }
        return MissionLog.sorted(logs)
    }

    /// `<root>/YYYY/MM/dd`, exactly.
    static func isDayFolder(_ path: String, root: String) -> Bool {
        guard path.hasPrefix(root + "/") else { return false }
        let parts = path.dropFirst(root.count + 1).split(separator: "/").map(String.init)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return false }
        guard let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return false }
        return year >= 1000 && (1...12).contains(month) && (1...31).contains(day)
    }
}

/// The debrief body as readable blocks: headings, bullets, quotes, code, tables and paragraphs. Foundation only,
/// so the reader's layout can be checked in the test build.
enum MissionMarkdown {
    enum Block: Equatable {
        case heading(level: Int, text: String)
        case bullet(text: String, depth: Int)
        case number(text: String, depth: Int)
        case quote(text: String)
        case code(text: String)
        case rule
        case table(headers: [String], rows: [[String]])
        case paragraph(text: String)
    }

    static func blocks(_ text: String) -> [Block] {
        var out: [Block] = []
        var paragraph: [String] = []
        var code: [String]?
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        func flush() {
            let joined = paragraph.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !joined.isEmpty { out.append(.paragraph(text: joined)) }
            paragraph = []
        }

        var i = 0
        while i < lines.count {
            let line = lines[i]
            i += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if var body = code {
                if trimmed.hasPrefix("```") { out.append(.code(text: body.joined(separator: "\n"))); code = nil }
                else { body.append(line); code = body }
                continue
            }
            if trimmed.hasPrefix("```") { flush(); code = []; continue }
            if trimmed.isEmpty { flush(); continue }
            if let level = headingLevel(trimmed) {
                flush()
                out.append(.heading(level: level, text: String(trimmed.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if trimmed == "---" || trimmed == "***" || trimmed == "___" { flush(); out.append(.rule); continue }
            // A pipe row with a dash row under it: the header, then rows until a blank or pipe-less line.
            if trimmed.contains("|"), i < lines.count, isTableSeparator(lines[i]) {
                flush()
                var headers = cells(trimmed)
                i += 1
                var rows: [[String]] = []
                while i < lines.count {
                    let rowLine = lines[i].trimmingCharacters(in: .whitespaces)
                    guard !rowLine.isEmpty, rowLine.contains("|") else { break }
                    var row = cells(rowLine)
                    if row.count < headers.count { row += Array(repeating: "", count: headers.count - row.count) }
                    if row.count > headers.count { row = Array(row.prefix(headers.count)) }
                    rows.append(row)
                    i += 1
                }
                if headers.isEmpty { headers = [""] }
                out.append(.table(headers: headers, rows: rows))
                continue
            }
            let depth = (line.prefix(while: { $0 == " " }).count) / 2
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
                flush()
                out.append(.bullet(text: String(trimmed.dropFirst(2)), depth: depth))
                continue
            }
            if let dot = trimmed.firstIndex(where: { $0 == "." || $0 == ")" }), Int(trimmed[..<dot]) != nil {
                flush()
                out.append(.number(text: String(trimmed[trimmed.index(after: dot)...]).trimmingCharacters(in: .whitespaces), depth: depth))
                continue
            }
            if trimmed.hasPrefix("> ") {
                flush()
                out.append(.quote(text: String(trimmed.dropFirst(2))))
                continue
            }
            paragraph.append(trimmed)
        }
        if let body = code, !body.isEmpty { out.append(.code(text: body.joined(separator: "\n"))) }
        flush()
        return out
    }

    /// The cells of a pipe row, with the outer pipes and each cell's padding removed.
    private static func cells(_ line: String) -> [String] {
        var row = line.trimmingCharacters(in: .whitespaces)
        if row.hasPrefix("|") { row.removeFirst() }
        if row.hasSuffix("|") { row.removeLast() }
        return row.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// `---`, `:---`, `---:` and `:---:`, the row that turns the line above it into a table header.
    private static func isTableSeparator(_ line: String) -> Bool {
        let row = cells(line)
        guard !row.isEmpty else { return false }
        return row.allSatisfy { cell in
            let dashes = cell.replacingOccurrences(of: " ", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            return !dashes.isEmpty && dashes.allSatisfy { $0 == "-" }
        }
    }

    private static func headingLevel(_ line: String) -> Int? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard hashes > 0, hashes <= 6, line.dropFirst(hashes).hasPrefix(" ") else { return nil }
        return hashes
    }
}
