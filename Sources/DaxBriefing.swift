import Foundation

/// What Ready Room's panel shows right now (the time, the weather, the calendar and your tasks) as a short
/// block at the top of each COMMS message. She answers "what's the weather?" or "what's next?" from it
/// instead of sending a tool to look it up, which took fifteen seconds for one weather question. It goes in
/// the message rather than the system prompt, so Claude's prompt cache over the conversation keeps working.
/// A nil `events` or `tasks` leaves that part out (no calendar access, TASKS turned off). A reading the
/// forecast left out (NaN) is skipped.
struct DaxBriefing {
    struct Event: Equatable {
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
    }

    /// The labels for the units `units` in config.json asks Open-Meteo for.
    struct Units: Equatable {
        let temp: String
        let wind: String
        let precip: String

        init(temp: String = "°F", wind: String = "mph", precip: String = "in") {
            self.temp = temp
            self.wind = wind
            self.precip = precip
        }

        init(config: AppConfig) {
            temp = config.tempUnit == "celsius" ? "°C" : "°F"
            wind = ["kmh": "km/h", "ms": "m/s", "kn": "knots"][config.windUnit] ?? "mph"
            precip = config.precipUnit == "mm" ? "mm" : "in"
        }
    }

    static let hourLimit = 6
    static let dayLimit = 5
    static let eventLimit = 8
    static let taskLimit = 8
    /// A station reading older than this says when it's from, as the panel marks it stale.
    static let staleAfter: TimeInterval = 900

    var now: Date
    var station: StationReading?
    var forecast: Forecast?
    var alerts: [WxAlert] = []
    var units = Units()
    var events: [Event]?
    /// How many days `events` covers from today: `agenda.days`, so a panel showing only today doesn't
    /// claim tomorrow is free. Only today and tomorrow are listed.
    var eventDays = 2
    var tasks: [TodoItem]?
    var hour24 = false
    var calendar = Calendar.current
    /// One line per away mission card (`MissionControl.briefingLines`); nil or empty leaves the block out.
    var missions: [String]?

    var text: String {
        // Parts, not one long `+` chain: CI's compiler gives up type-checking the chain.
        let now: [String] = ["<ready-room>", "Now: \(format(self.now, "EEEE, MMMM d, yyyy")), \(time(self.now)) \(zone)."]
        let parts: [[String]] = [now, weatherLines, calendarLines, taskLines, missionLines, ["</ready-room>"]]
        return parts.flatMap { $0 }.joined(separator: "\n")
    }

    private var missionLines: [String] {
        guard let missions, !missions.isEmpty else { return [] }
        return ["Away missions:"] + missions.map { "- \(Self.oneLine($0))" }
    }

    // MARK: Weather

    private var weatherLines: [String] {
        var lines: [String] = []
        if let current = currentWeather { lines.append("Weather now\(stationAge): \(current).") }
        let days = forecast?.days ?? []
        if let today = days.first(where: { calendar.isDate($0.at, inSameDayAs: now) }) {
            var parts = [condition(today.code), degrees(today.hi).map { "high \($0)" }, degrees(today.lo).map { "low \($0)" },
                         whole(today.pop).map { "\($0)% chance of precipitation" }].compactMap { $0 }
            if today.rain.isFinite && today.rain > 0 { parts.append("\(String(format: "%.2f", today.rain)) \(units.precip) expected") }
            if let g = whole(today.gust), g > 0 { parts.append("gusts to \(g) \(units.wind)") }
            lines.append("Today: \(parts.joined(separator: ", ")).")
        }
        let hours = (forecast?.hours ?? []).filter { $0.at > now }.prefix(Self.hourLimit).map { h in
            [hourLabel(h.at), degrees(h.temp), condition(h.code), whole(h.pop).map { "\($0)%" }].compactMap { $0 }.joined(separator: " ")
        }
        if !hours.isEmpty { lines.append("Next hours: \(hours.joined(separator: "; ")).") }
        let later = days.filter { $0.at > now && !calendar.isDate($0.at, inSameDayAs: now) }.prefix(Self.dayLimit).map { d in
            "\(format(d.at, "EEEE")) " + [condition(d.code), degrees(d.hi).map { "high \($0)" }, degrees(d.lo).map { "low \($0)" },
                                          whole(d.pop).map { "\($0)%" }].compactMap { $0 }.joined(separator: ", ")
        }
        if !later.isEmpty { lines.append("Coming days: \(later.joined(separator: "; ")).") }
        if !alerts.isEmpty { lines.append("Alerts: \(alerts.map(\.event).joined(separator: ", ")).") }
        return lines
    }

    /// The station first, the forecast's current conditions where it has no reading, like the ATMOS strip.
    private var currentWeather: String? {
        let s = station, f = forecast
        guard let temp = degrees(s?.temp ?? f?.temp) else { return nil }
        var parts = [temp]
        if let feels = degrees(s?.feels ?? f?.feels) { parts.append("feels like \(feels)") }
        if let c = condition(f?.code) { parts.append(c) }
        if let h = s?.humidity ?? f?.humidity.flatMap(whole).map(String.init) { parts.append("humidity \(h)%") }
        var wind: String?
        if let s, s.wind != nil || !s.windText.isEmpty {
            wind = (s.wind ?? 0) == 0 ? "calm" : "\(s.windText) \(units.wind) \(s.windDir)".trimmingCharacters(in: .whitespaces)
        } else if s == nil, let w = f?.wind, let speed = whole(w) {
            wind = w < 0.5 ? "calm" : "\(speed) \(units.wind) \(compass(f?.windDir))".trimmingCharacters(in: .whitespaces)
        }
        let gust = s != nil ? s?.gust : f?.gust.flatMap(whole).map(String.init)
        if var w = wind {
            if let gust, gust != "0" { w += " gusting to \(gust) \(units.wind)" }
            parts.append("wind \(w)")
        }
        if let rain = s?.rain { parts.append("rain today \(rain) \(units.precip)") }
        return parts.joined(separator: ", ")
    }

    private func condition(_ code: Int?) -> String? {
        code.flatMap { Weather.wmo[$0] }?.lowercased().replacingOccurrences(of: " · ", with: " with ")
    }

    /// " (station last reported at 9:11 AM)" when the station's reading is stale, else nothing.
    private var stationAge: String {
        guard let epoch = station?.epoch, station?.temp != nil, now.timeIntervalSince1970 - epoch > Self.staleAfter else { return "" }
        return " (station last reported at \(time(Date(timeIntervalSince1970: epoch))))"
    }

    private func degrees(_ value: Double?) -> String? { value.flatMap(whole).map { "\($0)\(units.temp)" } }

    /// Rounded, or nil for a NaN or infinite reading (Int(_:) would trap on one).
    private func whole(_ value: Double) -> Int? { value.isFinite ? Int(value.rounded()) : nil }

    // MARK: Calendar

    private var calendarLines: [String] {
        guard let events else { return [] }
        let today = calendar.startOfDay(for: now)
        let span = max(1, min(2, eventDays))
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              let after = calendar.date(byAdding: .day, value: span, to: today) else { return [] }
        let soon = events.filter { $0.end > now && $0.start < after }
        guard !soon.isEmpty else { return [span == 2 ? "Calendar: nothing else today or tomorrow." : "Calendar: nothing else today."] }
        var lines = [span == 2 ? "Calendar through tomorrow:" : "Calendar for the rest of today:"]
        for e in soon.prefix(Self.eventLimit) {
            let day = e.start < tomorrow ? "today" : "tomorrow"
            let title = Self.oneLine(e.title)
            if e.allDay {
                lines.append("- \(day), all day: \(title)")
            } else if e.start <= now {
                lines.append("- now until \(time(e.end)): \(title)")
            } else {
                lines.append("- \(day) \(time(e.start)) to \(time(e.end)): \(title)")
            }
        }
        if soon.count > Self.eventLimit { lines.append("- and \(soon.count - Self.eventLimit) more") }
        return lines
    }

    // MARK: Tasks

    private var taskLines: [String] {
        guard let tasks else { return [] }
        let open = tasks.filter { !$0.done }.sorted(by: Self.order)
        guard !open.isEmpty else { return ["Open tasks: none."] }
        var lines = ["Open tasks, \(open.count):"]
        for t in open.prefix(Self.taskLimit) {
            var notes: [String] = []
            if t.pinned { notes.append("pinned") }
            if t.priority != .none { notes.append("\(t.priority.rawValue) priority") }
            if let due = t.due {
                let date = format(due.date(calendar: calendar), "EEEE, MMMM d")
                switch t.dueStatus(now: now, calendar: calendar) {
                case .today: notes.append("due today")
                case .overdue: notes.append("overdue, was due \(date)")
                case .future, .none: notes.append("due \(date)")
                }
            }
            let title = Self.oneLine(t.title)
            lines.append(notes.isEmpty ? "- \(title)" : "- \(title) (\(notes.joined(separator: ", ")))")
        }
        if open.count > Self.taskLimit { lines.append("- and \(open.count - Self.taskLimit) more") }
        return lines
    }

    /// Pinned first (the panel's five), then highest priority, soonest due (none last), oldest.
    private static func order(_ a: TodoItem, _ b: TodoItem) -> Bool {
        if a.pinned != b.pinned { return a.pinned }
        if a.priority != b.priority { return a.priority.rank > b.priority.rank }
        if a.due != b.due {
            guard let da = a.due else { return false }
            guard let db = b.due else { return true }
            return da < db
        }
        return a.created < b.created
    }

    // MARK: Text

    /// A title on one line, with no angle brackets, so it can't close the block or open another. An invite's
    /// title is whatever its sender wrote.
    private static func oneLine(_ s: String) -> String {
        s.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
            .replacingOccurrences(of: "<", with: "‹").replacingOccurrences(of: ">", with: "›")
    }

    private var zone: String { calendar.timeZone.abbreviation(for: now) ?? calendar.timeZone.identifier }

    private func time(_ d: Date) -> String { format(d, hour24 ? "HH:mm" : "h:mm a") }

    private func hourLabel(_ d: Date) -> String { format(d, hour24 ? "HH:mm" : "h a") }

    private func format(_ d: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = pattern
        return f.string(from: d)
    }
}
