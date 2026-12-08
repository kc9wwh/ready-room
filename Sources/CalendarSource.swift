import AppKit
import EventKit

struct AgendaEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let calendarTitle: String
    let rsvp: EKParticipantStatus
    let link: URL?
}

struct CalendarInfo {
    let id: String
    let title: String
    let source: String
    let color: NSColor
}

/// Reads Calendar.app's calendars with EventKit. Which calendars are hidden is remembered in UserDefaults.
final class CalendarSource {
    private(set) var store = EKEventStore()
    private static let hiddenKey = "hiddenCalendarIDs"

    var status: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }
    var hasAccess: Bool { status == .fullAccess }

    var hidden: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Self.hiddenKey) }
    }

    func toggle(_ calendarID: String) {
        var h = hidden
        if h.contains(calendarID) { h.remove(calendarID) } else { h.insert(calendarID) }
        hidden = h
    }

    func requestAccess() async -> Bool {
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        if granted { store = EKEventStore() } // a fresh store sees the newly allowed calendars
        return granted
    }

    func calendars() -> [CalendarInfo] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, source: $0.source?.title ?? "Other", color: $0.color) }
            .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
    }

    func events(days: Int, cfg: AppConfig) -> [AgendaEvent] {
        guard hasAccess else { return [] }
        let hiddenIDs = hidden
        let excludedNames = Set(cfg.excludeCalendars.map { $0.lowercased() })
        let titles = TitleFilter(cfg.excludeTitles)
        let cals = store.calendars(for: .event).filter {
            !hiddenIDs.contains($0.calendarIdentifier) && !excludedNames.contains($0.title.lowercased())
        }
        guard !cals.isEmpty else { return [] }
        let start = startOfDay(Date())
        guard let end = Calendar.current.date(byAdding: .day, value: days, to: start) else { return [] }
        let found = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: cals))

        var shown: [EKEvent] = []
        var occurrenceIndex: [String: Int] = [:]
        for e in found {
            if e.status == .canceled { continue }
            let title = e.title ?? ""
            if titles.hides(title) { continue }
            let mine = e.attendees?.first(where: { $0.isCurrentUser })?.participantStatus ?? .unknown
            if cfg.hideDeclined && mine == .declined { continue }
            if !cfg.includeAllDay && e.isAllDay { continue }
            // A moved recurring instance can be listed at its old slot too: keep the copy changed most recently.
            let key = recurrenceKey(externalID: e.calendarItemExternalIdentifier, occurrence: e.occurrenceDate)
            if let key, let i = occurrenceIndex[key] {
                if (e.lastModifiedDate ?? .distantPast) > (shown[i].lastModifiedDate ?? .distantPast) { shown[i] = e }
                continue
            }
            if let key { occurrenceIndex[key] = shown.count }
            shown.append(e)
        }
        return shown.map { e in
            let mine = e.attendees?.first(where: { $0.isCurrentUser })?.participantStatus ?? .unknown
            return AgendaEvent(
                id: (e.calendarItemExternalIdentifier ?? e.eventIdentifier ?? UUID().uuidString) + "@\(e.startDate.timeIntervalSince1970)",
                title: e.title ?? "", start: e.startDate, end: e.endDate, allDay: e.isAllDay,
                calendarTitle: e.calendar?.title ?? "", rsvp: mine, link: Self.meetingLink(e))
        }
    }

    private static let linkPattern = try? NSRegularExpression(
        pattern: #"https://[A-Za-z0-9.-]*(zoom\.us/(j|my|w)/|meet\.google\.com/|teams\.microsoft\.com/l/meetup-join/|webex\.com/)[^\s<>"')]+"#)

    static func meetingLink(_ e: EKEvent) -> URL? {
        for text in [e.url?.absoluteString, e.location, e.notes].compactMap({ $0 }) {
            let range = NSRange(text.startIndex..., in: text)
            if let m = linkPattern?.firstMatch(in: text, range: range), let r = Range(m.range, in: text) {
                return URL(string: String(text[r]))
            }
        }
        return nil
    }
}
