import Foundation

// MARK: - Small parsing helpers

func num(_ v: Any?) -> Double? {
    switch v {
    case let d as Double: return d.isFinite ? d : nil
    case let i as Int: return Double(i)
    case let n as NSNumber: return n.doubleValue
    case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
    default: return nil
    }
}

func dict(_ v: Any?) -> [String: Any] { (v as? [String: Any]) ?? [:] }
func arr(_ v: Any?) -> [Any] { (v as? [Any]) ?? [] }
func str(_ v: Any?) -> String? {
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return nil
}

func parseJSON(_ data: Data?) -> Any? {
    guard let data, !data.isEmpty else { return nil }
    return try? JSONSerialization.jsonObject(with: data)
}

// MARK: - Regex helpers (NSRegularExpression, case-insensitive)

private var regexCache: [String: NSRegularExpression] = [:]
func rx(_ pattern: String) -> NSRegularExpression? {
    if let r = regexCache[pattern] { return r }
    let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    regexCache[pattern] = r
    return r
}

/// First capture group (or the whole match when the pattern has no group).
func firstMatch(_ pattern: String, in s: String) -> String? {
    guard let r = rx(pattern) else { return nil }
    let ns = s as NSString
    guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
    let idx = m.numberOfRanges > 1 ? 1 : 0
    let range = m.range(at: idx)
    return range.location == NSNotFound ? nil : ns.substring(with: range)
}

/// Every match, as arrays of its capture groups (index 0 is the whole match).
func allMatches(_ pattern: String, in s: String) -> [[String]] {
    guard let r = rx(pattern) else { return [] }
    let ns = s as NSString
    return r.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
        (0..<m.numberOfRanges).map { i in
            let range = m.range(at: i)
            return range.location == NSNotFound ? "" : ns.substring(with: range)
        }
    }
}

private let entities: [String: String] = [
    "&deg;": "°", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'",
    "&middot;": "·", "&bull;": "•", "&ndash;": "–", "&mdash;": "—", "&nbsp;": " ",
]

func decodeEntities(_ s: String) -> String {
    var out = s
    for (k, v) in entities { out = out.replacingOccurrences(of: k, with: v) }
    for m in allMatches("&#(\\d+);", in: out) {
        if let code = UInt32(m[1]), let scalar = Unicode.Scalar(code) {
            out = out.replacingOccurrences(of: m[0], with: String(Character(scalar)))
        }
    }
    return out
}

func stripTags(_ s: String) -> String {
    let noTags = rx("<[^>]*>")?.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "") ?? s
    let decoded = decodeEntities(noTags)
    let collapsed = rx("\\s+")?.stringByReplacingMatches(in: decoded, range: NSRange(location: 0, length: (decoded as NSString).length), withTemplate: " ") ?? decoded
    return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
}

func htmlAttr(_ tag: String, _ name: String) -> String {
    decodeEntities(firstMatch(name + "\\s*=\\s*[\"']([^\"']*)[\"']", in: tag) ?? "").trimmingCharacters(in: .whitespaces)
}

// MARK: - Lists

/// Keeps the first item of each key, in order.
func deduped<T, K: Hashable>(_ items: [T], by key: (T) -> K) -> [T] {
    var seen = Set<K>()
    return items.filter { seen.insert(key($0)).inserted }
}

/// What makes two agenda entries the same meeting: its title, ignoring case, spacing and invisible characters,
/// and its span to the minute. A meeting that lives in two calendars comes back from EventKit once per calendar,
/// and the copies can differ by a second or a hidden character while the panel shows them identically.
func agendaKey(title: String, start: Date, end: Date) -> String {
    let visible = title.unicodeScalars.filter {
        $0.properties.generalCategory != .format && !CharacterSet.controlCharacters.contains($0)
    }
    let t = String(String.UnicodeScalarView(visible))
        .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        .lowercased()
    let s = Int((start.timeIntervalSince1970 / 60).rounded()), e = Int((end.timeIntervalSince1970 / 60).rounded())
    return "\(t)@\(s)-\(e)"
}

/// One occurrence of a recurring event, from its external identifier, or nil when it isn't one.
/// Google writes `<series>_R<instance>@google.com/RID=<recurrence id>`, and a moved instance can be listed
/// twice, at its old and new slots, under the same key; its `occurrenceDate` stays the original one.
func recurrenceKey(externalID: String?, occurrence: Date?) -> String? {
    guard let ext = externalID, let occurrence, let rid = ext.range(of: "/RID=") else { return nil }
    let series = ext[ext.startIndex..<rid.lowerBound].components(separatedBy: "_R")[0]
    return "\(series)/\(ext[rid.upperBound...])@\(occurrence.timeIntervalSince1970)"
}

// MARK: - Time

let DOW = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
let MON = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

func p2(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

func parts(_ d: Date) -> DateComponents {
    Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: d)
}

/// "0930" (24 h) or "9:30A".
func hhmm(_ d: Date, _ h24: Bool) -> String {
    let c = parts(d), h = c.hour ?? 0, m = c.minute ?? 0
    return h24 ? "\(p2(h))\(p2(m))" : "\((h + 11) % 12 + 1):\(p2(m))\(h < 12 ? "A" : "P")"
}

/// "20:04" (24 h) or "8:04".
func clockText(_ d: Date, _ h24: Bool) -> String {
    let c = parts(d), h = c.hour ?? 0, m = c.minute ?? 0
    return h24 ? "\(p2(h)):\(p2(m))" : "\((h + 11) % 12 + 1):\(p2(m))"
}

func dow(_ d: Date) -> String { DOW[(parts(d).weekday ?? 1) - 1] }

func startOfDay(_ d: Date) -> Date { Calendar.current.startOfDay(for: d) }

func sameDay(_ a: Date, _ b: Date) -> Bool { Calendar.current.isDate(a, inSameDayAs: b) }

/// "45M", "2H 05M", "3D 4H", or "NOW".
func duration(_ seconds: TimeInterval) -> String {
    if seconds <= 0 { return "NOW" }
    let m = Int((seconds / 60).rounded())
    if m < 60 { return "\(m)M" }
    let h = m / 60
    if h < 48 { return "\(h)H \(p2(m % 60))M" }
    return "\(h / 24)D \(h % 24)H"
}

/// Whether a meeting offers JOIN at `now`: it has a link, and it is in progress or starts within 10 minutes.
/// Every meeting that qualifies gets one, even when several run at the same time.
func canJoin(start: Date, end: Date, allDay: Bool, hasLink: Bool, now: Date) -> Bool {
    guard !allDay, hasLink else { return false }
    if start <= now && end > now { return true }
    return start > now && start.timeIntervalSince(now) < 600
}

/// 1000 per year since 1946 plus the fraction of the current year (2026-12-03 ≈ 80922).
func stardate(_ d: Date) -> String {
    let cal = Calendar.current
    let y = cal.component(.year, from: d)
    guard let jan1 = cal.date(from: DateComponents(year: y, month: 1, day: 1)),
          let next = cal.date(from: DateComponents(year: y + 1, month: 1, day: 1)) else { return "" }
    let frac = d.timeIntervalSince(jan1) / next.timeIntervalSince(jan1)
    return String(format: "%.1f", Double(1000 * (y - 1946)) + 1000 * frac)
}

func compass(_ degrees: Double?) -> String {
    guard let d = degrees else { return "" }
    let names = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
    let i = Int(((d.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 22.5).rounded()) % 16
    return names[i]
}

func iso8601(_ s: String?) -> Date? {
    guard let s else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}
