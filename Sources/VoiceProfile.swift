import Foundation

/// A VoiceMode voice profile: the reference clip mlx-audio clones her voice from, and what it says.
struct VoiceProfile: Equatable {
    /// Absolute path to default.wav. mlx-audio reads the file itself, so it must be absolute.
    let refAudio: String
    /// The clip's transcript, from `transcript:` in voice.md's front matter, else default.txt.
    let refText: String

    /// nil when the folder has no clip or no transcript.
    static func load(directory: URL) -> VoiceProfile? {
        let clip = directory.appendingPathComponent("default.wav")
        guard FileManager.default.fileExists(atPath: clip.path) else { return nil }
        let md = (try? String(contentsOf: directory.appendingPathComponent("voice.md"), encoding: .utf8)).flatMap(transcript(inFrontMatter:))
        let txt = (try? String(contentsOf: directory.appendingPathComponent("default.txt"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let text = md ?? (txt?.isEmpty == false ? txt : nil) else { return nil }
        return VoiceProfile(refAudio: clip.standardizedFileURL.path, refText: text)
    }

    /// The `transcript:` value between the leading `---` lines, unquoted. Plain, "double-quoted" (with
    /// backslash escapes) and 'single-quoted' (with '' for ') values are understood.
    static func transcript(inFrontMatter text: String) -> String? {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        for line in lines.dropFirst() {
            if line.trimmingCharacters(in: .whitespaces) == "---" { return nil }
            guard line.hasPrefix("transcript:") else { continue }
            let value = unquote(String(line.dropFirst("transcript:".count)).trimmingCharacters(in: .whitespaces))
            // A closing --- has to follow, or this wasn't front matter after all.
            let rest = lines.drop { $0 != line }.dropFirst()
            guard rest.contains(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) else { return nil }
            return value.isEmpty ? nil : value
        }
        return nil
    }

    private static func unquote(_ v: String) -> String {
        if v.count >= 2, v.hasPrefix("\""), v.hasSuffix("\"") {
            var out = ""
            var escaped = false
            for ch in v.dropFirst().dropLast() {
                if escaped {
                    out.append(ch == "n" ? "\n" : ch == "t" ? "\t" : ch)
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else {
                    out.append(ch)
                }
            }
            return out
        }
        if v.count >= 2, v.hasPrefix("'"), v.hasSuffix("'") {
            return String(v.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        return v
    }
}
