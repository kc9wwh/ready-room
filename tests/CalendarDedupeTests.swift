import Foundation

let calendarDedupeTests: [(String, () throws -> Void)] = [
    ("testAgendaDuplicatesCollapse", testAgendaDuplicatesCollapse),
    ("testAgendaKeyNormalizesTitleAndKeepsTimesApart", testAgendaKeyNormalizesTitleAndKeepsTimesApart),
    ("testRecurrenceKeyFindsOneOccurrence", testRecurrenceKeyFindsOneOccurrence),
]

private func meeting(_ title: String, _ start: Date, _ end: Date) -> (title: String, start: Date, end: Date) {
    (title, start, end)
}

/// The same Design Review sitting in two calendars is one row, and the rest keeps its order.
func testAgendaDuplicatesCollapse() {
    let events = [meeting("Design Review", at(2026, 12, 8, 14, 30), at(2026, 12, 8, 15)),
                  meeting("Standup", at(2026, 12, 8, 9), at(2026, 12, 8, 9, 15)),
                  meeting("design review ", at(2026, 12, 8, 14, 30), at(2026, 12, 8, 15))]
    let out = deduped(events) { agendaKey(title: $0.title, start: $0.start, end: $0.end) }
    check(out.map { $0.title } == ["Design Review", "Standup"], "dedupe: \(out.map { $0.title })")
}

func testAgendaKeyNormalizesTitleAndKeepsTimesApart() {
    let start = at(2026, 12, 8, 14, 30), end = at(2026, 12, 8, 15)
    check(agendaKey(title: "Design Review", start: start, end: end)
          == agendaKey(title: " design review\t", start: start, end: end), "case and spacing")
    // Copies made separately can differ by seconds, or carry an invisible character in the title.
    check(agendaKey(title: "Design Review", start: start, end: end)
          == agendaKey(title: "Design\u{200B}  Review", start: start.addingTimeInterval(5), end: end.addingTimeInterval(5)),
          "seconds and invisibles")
    check(agendaKey(title: "Design Review", start: start, end: end)
          != agendaKey(title: "Design Review", start: end, end: end.addingTimeInterval(1800)), "different start")
    check(agendaKey(title: "Design Review", start: start, end: end)
          != agendaKey(title: "Design Review", start: start.addingTimeInterval(60), end: end.addingTimeInterval(60)), "a minute apart")
    check(agendaKey(title: "Design Review", start: start, end: end)
          != agendaKey(title: "Design Review", start: start, end: end.addingTimeInterval(1800)), "different end")
    check(agendaKey(title: "Design Review", start: start, end: end)
          != agendaKey(title: "Design Sync", start: start, end: end), "different title")
}

/// A moved instance of a recurring meeting is listed twice: old slot and new slot, same occurrence.
func testRecurrenceKeyFindsOneOccurrence() {
    let occurrence = at(2026, 12, 8, 14, 30)
    let old = recurrenceKey(externalID: "abc_R20261130T203000@google.com/RID=42", occurrence: occurrence)
    let moved = recurrenceKey(externalID: "abc_R20261208T203000@google.com/RID=42", occurrence: occurrence)
    check(old != nil && old == moved, "same occurrence: \(String(describing: old)) vs \(String(describing: moved))")
    check(recurrenceKey(externalID: "abc_R20261208T203000@google.com/RID=43", occurrence: occurrence) != old,
          "another occurrence of the series")
    check(recurrenceKey(externalID: "abc_R20261208T203000@google.com/RID=42", occurrence: occurrence.addingTimeInterval(3600)) != old,
          "another occurrence date")
    check(recurrenceKey(externalID: "plain-id@google.com", occurrence: occurrence) == nil, "not a recurring instance")
    check(recurrenceKey(externalID: "abc_R1@google.com/RID=42", occurrence: nil) == nil, "no occurrence date")
}
