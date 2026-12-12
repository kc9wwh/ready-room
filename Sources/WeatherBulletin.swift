import Foundation

/// One logical paragraph or labeled field block (`* WHAT...`, `* HAZARD...`) inside an NWS alert bulletin.
struct WeatherBulletinBlock: Equatable {
    let label: String?
    let text: String
}

/// Pure formatting, reflow, speech-script preparation, and severity helpers for NWS alerts.
enum WeatherBulletin {
    static func isRed(_ alert: WxAlert) -> Bool {
        Weather.severityRank(alert.severity) >= 2
    }

    static func severityRole(_ alert: WxAlert) -> String {
        isRed(alert) ? "alert" : "warn"
    }

    static func issuedDate(_ alert: WxAlert) -> Date? {
        alert.effective ?? alert.onset ?? alert.sent
    }

    static func expiresDate(_ alert: WxAlert) -> Date? {
        alert.ends ?? alert.expires
    }

    static func timeText(_ date: Date, hour24: Bool) -> String {
        hour24 ? clockText(date, true) : hhmm(date, false)
    }

    /// Strips sub-office slashes and trailing two-letter state codes for compact footer bars.
    static func shortOffice(_ senderName: String) -> String {
        let trimmed = senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "NWS" }
        let beforeSlash = trimmed.split(separator: "/", maxSplits: 1).first.map(String.init) ?? trimmed
        let clean = replaceExact(#"\s+[A-Z]{2}$"#, in: beforeSlash.trimmingCharacters(in: .whitespaces), with: "")
        let out = clean.trimmingCharacters(in: .whitespaces)
        return (out.isEmpty ? trimmed : out).uppercased()
    }

    static func codeBadge(_ alert: WxAlert) -> String {
        let parts = [alert.eventCode, alert.awipsID]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? "NWS" : parts.joined(separator: " · ").uppercased()
    }

    static func railCode(_ alert: WxAlert) -> String {
        let code = alert.eventCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if !code.isEmpty { return code.uppercased() }
        let awips = alert.awipsID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !awips.isEmpty { return String(awips.prefix(3)).uppercased() }
        return "WX"
    }

    /// Unwraps hard-wrapped NWS lines into clean paragraphs while splitting `* LABEL...` sections.
    static func parseBlocks(_ raw: String) -> [WeatherBulletinBlock] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var chunks: [String] = []
        var current: [String] = []

        func flush() {
            guard !current.isEmpty else { return }
            let joined = collapseSpaces(current.joined(separator: " "))
            if !joined.isEmpty { chunks.append(joined) }
            current.removeAll()
        }

        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flush()
                continue
            }
            if trimmed.hasPrefix("* ") || matchesExact(#"^[A-Z][A-Z0-9 /&()-]{1,36}\.\.\."#, in: trimmed) {
                flush()
            }
            current.append(trimmed)
        }
        flush()

        return chunks.compactMap { chunk in
            if let labeled = splitLabelBlock(chunk) {
                return labeled
            }
            let cleaned = chunk.hasPrefix("* ") ? String(chunk.dropFirst(2)).trimmingCharacters(in: .whitespaces) : chunk
            return cleaned.isEmpty ? nil : WeatherBulletinBlock(label: nil, text: cleaned)
        }
    }

    /// Unwraps hard-wrapped lines per blank-line-delimited paragraph.
    static func reflow(_ raw: String) -> [String] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var out: [String] = []
        var current: [String] = []

        func flush() {
            guard !current.isEmpty else { return }
            let joined = collapseSpaces(current.joined(separator: " "))
            if !joined.isEmpty { out.append(joined) }
            current.removeAll()
        }

        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flush()
            } else {
                current.append(trimmed)
            }
        }
        flush()
        return out
    }

    /// Builds a natural NOAA-style spoken announcement for `AVSpeechSynthesizer`.
    static func speechScript(for alert: WxAlert) -> String {
        var parts: [String] = []
        let event = alert.event.trimmingCharacters(in: .whitespacesAndNewlines)
        let sender = alert.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !event.isEmpty && !sender.isEmpty {
            parts.append("\(event) from \(sender)")
        } else if !event.isEmpty {
            parts.append(event)
        }

        let primaryHeadline = !alert.nwsHeadline.isEmpty ? alert.nwsHeadline : alert.headline
        if !primaryHeadline.isEmpty {
            parts.append(primaryHeadline)
        }

        for block in parseBlocks(alert.description) {
            if let label = block.label, !label.isEmpty {
                parts.append("\(label): \(block.text)")
            } else {
                parts.append(block.text)
            }
        }

        let instr = reflow(alert.instruction).joined(separator: " ")
        if !instr.isEmpty {
            parts.append("Recommended action. \(instr)")
        }

        let cleanedParts = parts
            .map { expandSpeechText($0) }
            .map { trimSentenceJoiners($0) }
            .filter { !$0.isEmpty }
        guard !cleanedParts.isEmpty else { return "" }
        return cleanedParts.map(ensureSentenceEnding).joined(separator: " ")
    }

    // MARK: Private text helpers

    private static let labelRegex = try? NSRegularExpression(
        pattern: #"^\*?\s*([A-Z][A-Z0-9 /&()-]{1,36}?)\.\.\.\s*(.*)$"#,
        options: []
    )

    private static func splitLabelBlock(_ chunk: String) -> WeatherBulletinBlock? {
        guard let regex = labelRegex else { return nil }
        let ns = chunk as NSString
        guard let match = regex.firstMatch(in: chunk, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 3 else { return nil }
        let label = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
        let body = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return nil }
        return WeatherBulletinBlock(label: label, text: body)
    }

    private static let abbreviationReplacements: [(String, String, Bool)] = [
        (#"\bNWS\b"#, "National Weather Service", false),
        (#"\bmph\b"#, "miles per hour", true),
        (#"\bCST\b"#, "Central Standard Time", false),
        (#"\bCDT\b"#, "Central Daylight Time", false),
        (#"\bEST\b"#, "Eastern Standard Time", false),
        (#"\bEDT\b"#, "Eastern Daylight Time", false),
        (#"\bMST\b"#, "Mountain Standard Time", false),
        (#"\bMDT\b"#, "Mountain Daylight Time", false),
        (#"\bPST\b"#, "Pacific Standard Time", false),
        (#"\bPDT\b"#, "Pacific Daylight Time", false),
    ]

    private static func expandSpeechText(_ raw: String) -> String {
        var out = raw.replacingOccurrences(of: "...", with: ", ")
        for (pattern, replacement, ignoreCase) in abbreviationReplacements {
            if ignoreCase {
                out = replaceInsensitive(pattern, in: out, with: replacement)
            } else {
                out = replaceExact(pattern, in: out, with: replacement)
            }
        }
        return collapseSpaces(out)
    }

    private static func trimSentenceJoiners(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
    }

    private static func ensureSentenceEnding(_ s: String) -> String {
        guard let last = s.last else { return s }
        return ".!?".contains(last) ? s : "\(s)."
    }

    private static func collapseSpaces(_ s: String) -> String {
        replaceExact(#"\s+"#, in: s, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matchesExact(_ pattern: String, in s: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return false }
        let ns = s as NSString
        return regex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static func replaceExact(_ pattern: String, in s: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return s }
        let ns = s as NSString
        return regex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
    }

    private static func replaceInsensitive(_ pattern: String, in s: String, with replacement: String) -> String {
        guard let regex = rx(pattern) else { return s }
        let ns = s as NSString
        return regex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
    }
}

/// Generates mono Float32 PCM samples for the brief 1050 Hz NOAA attention tone lead-in.
enum WeatherTone {
    static func samples(frequency: Double = 1050, duration: Double = 0.75, sampleRate: Double = 44_100,
                        amplitude: Float = 0.16, fadeSeconds: Double = 0.025) -> [Float] {
        let count = max(0, Int((duration * sampleRate).rounded()))
        guard count > 0, sampleRate > 0 else { return [] }
        let fadeCount = min(count / 2, max(1, Int((fadeSeconds * sampleRate).rounded())))
        var out: [Float] = []
        out.reserveCapacity(count)
        let angular = 2.0 * Double.pi * frequency / sampleRate
        for i in 0..<count {
            let env: Double
            if i < fadeCount {
                env = Double(i) / Double(fadeCount)
            } else if i >= count - fadeCount {
                env = Double(count - 1 - i) / Double(fadeCount)
            } else {
                env = 1.0
            }
            let sample = Float(sin(angular * Double(i)) * env) * amplitude
            out.append(sample)
        }
        return out
    }
}
