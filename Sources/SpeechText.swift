import Foundation

/// Turns her reply into what the voice should say: markdown goes, links read as their text, bare URLs as
/// "a link", and the text is cut into one sentence per chunk: her first sentence plays while the next is
/// synthesized, rather than after the whole reply, and Qwen3-TTS voice clones speed up on long inputs.
enum SpeechText {
    static let maxChunk = 250
    /// A sentence shorter than this ("Sure thing.") is joined to the next.
    static let minChunk = 24

    static func plain(_ markdown: String) -> String {
        var text = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        // Code is never read aloud; an unclosed fence runs to the end.
        text = replace("```[\\s\\S]*?(?:```|\\z)", in: text, with: "\n")
        var lines: [String] = []
        for raw in text.components(separatedBy: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("|") { continue }
            var item = false
            for pattern in ["^#{1,6}\\s+", "^([-*+]|\\d+[.)])\\s+"] {
                let stripped = replace(pattern, in: line, with: "")
                if stripped != line { line = stripped; item = true }
            }
            line = replace("^>\\s?", in: line, with: "")
            // Headings and list items are separate thoughts: give each a pause.
            if item, let last = line.last, !".!?:;".contains(last) { line += "." }
            lines.append(line)
        }
        text = lines.joined(separator: " ")
        text = replace("!\\[[^\\]]*\\]\\([^)]*\\)", in: text, with: "")
        text = replace("\\[([^\\]]+)\\]\\([^)]*\\)", in: text, with: "$1")
        text = replace("https?://\\S*[^\\s.,;:!?)'\"]", in: text, with: "a link")
        text = replace("`([^`]*)`", in: text, with: "$1")
        text = replace("\\*\\*(.+?)\\*\\*", in: text, with: "$1")
        text = replace("__(.+?)__", in: text, with: "$1")
        text = replace("\\*([^*\\s][^*]*?)\\*", in: text, with: "$1")
        text = replace("\\s+", in: text, with: " ")
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Sentences, ending at `.`, `?` or `!` followed by a space and something that isn't lowercase.
    /// "e.g.", "Dr." and the like don't end one, and "3.5" has no space after its point.
    static func sentences(_ text: String) -> [String] {
        let chars = Array(text)
        var out: [String] = []
        var start = 0
        var i = 0
        while i < chars.count {
            guard ".?!".contains(chars[i]) else { i += 1; continue }
            var end = i
            while end + 1 < chars.count, ".?!".contains(chars[end + 1]) { end += 1 }
            var next = end + 1
            while next < chars.count, chars[next].isWhitespace { next += 1 }
            let atEnd = next >= chars.count
            let spaced = end + 1 < chars.count && chars[end + 1].isWhitespace
            let abbreviation = end == i && chars[i] == "." && isAbbreviation(chars, before: i)
            if atEnd || (spaced && !chars[next].isLowercase && !abbreviation) {
                let s = String(chars[start...end]).trimmingCharacters(in: .whitespaces)
                if !s.isEmpty { out.append(s) }
                start = next
            }
            i = end + 1
        }
        if start < chars.count {
            let tail = String(chars[start...]).trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty { out.append(tail) }
        }
        return out
    }

    /// One sentence per chunk, a very short one joined to what follows; a sentence over `max` characters is
    /// split at a comma, semicolon or space near the limit.
    static func chunks(_ text: String, max: Int = maxChunk, min: Int = minChunk) -> [String] {
        var joiner = ChunkJoiner(max: max, min: min)
        var out = sentences(text).flatMap { joiner.add($0) }
        if let last = joiner.finish() { out.append(last) }
        return out
    }

    /// Joins sentences into chunks as `chunks` does, one sentence at a time, so a stream (SentenceStream) cuts
    /// her reply exactly as the whole reply would be cut.
    struct ChunkJoiner {
        let max: Int
        let min: Int
        private var current = ""

        init(max: Int = maxChunk, min: Int = minChunk) {
            self.max = max
            self.min = min
        }

        /// The chunks this sentence completes; a short one is held to join the next.
        mutating func add(_ sentence: String) -> [String] {
            var out: [String] = []
            for piece in split(sentence, max: max) {
                if current.isEmpty {
                    current = piece
                } else if current.count < min && current.count + 1 + piece.count <= max {
                    current += " " + piece
                } else {
                    out.append(current)
                    current = piece
                }
            }
            // Only a short chunk is ever joined to the next, so a long one can go now.
            if current.count >= min {
                out.append(current)
                current = ""
            }
            return out
        }

        /// Whatever is held.
        mutating func finish() -> String? {
            defer { current = "" }
            return current.isEmpty ? nil : current
        }
    }

    private static func split(_ sentence: String, max: Int) -> [String] {
        var rest = Substring(sentence)
        var out: [String] = []
        while rest.count > max {
            let window = rest.prefix(max)
            let cut = window.lastIndex(where: { ",;".contains($0) }).map { window.index(after: $0) }
                ?? window.lastIndex(of: " ")
                ?? window.endIndex
            let head = rest[..<cut].trimmingCharacters(in: .whitespaces)
            if !head.isEmpty { out.append(head) }
            rest = rest[cut...].drop { $0 == " " }
        }
        let tail = rest.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { out.append(tail) }
        return out
    }

    private static let abbreviations: Set<String> = [
        "e.g", "i.e", "etc", "vs", "mr", "mrs", "ms", "dr", "st", "jr", "sr", "a.m", "p.m", "no", "inc", "ltd",
        "approx", "fig", "u.s", "cf",
    ]

    /// The word ending at the period at `index`, lowercased, is a known abbreviation or a single letter.
    private static func isAbbreviation(_ chars: [Character], before index: Int) -> Bool {
        var j = index - 1
        while j >= 0, !chars[j].isWhitespace { j -= 1 }
        let word = String(chars[(j + 1)..<index]).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "(\"'"))
        return abbreviations.contains(word) || (word.count == 1 && word.first?.isLetter == true)
    }

    private static func replace(_ pattern: String, in text: String, with template: String) -> String {
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return text }
        return r.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template)
    }
}
