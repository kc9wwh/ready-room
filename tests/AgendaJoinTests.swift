import Foundation

let agendaJoinTests: [(String, () throws -> Void)] = [
    ("testJoinForEveryMeetingAtTheSameTime", testJoinForEveryMeetingAtTheSameTime),
    ("testJoinWindow", testJoinWindow),
]

/// Two meetings can run at the same time: each one with a link gets its own JOIN.
func testJoinForEveryMeetingAtTheSameTime() {
    let now = at(2026, 12, 8, 13, 0)
    let start = at(2026, 12, 8, 13, 0), end = at(2026, 12, 8, 13, 30)
    check(canJoin(start: start, end: end, allDay: false, hasLink: true, now: now), "first meeting")
    check(canJoin(start: start, end: end, allDay: false, hasLink: true, now: now), "the overlapping meeting too")
}

func testJoinWindow() {
    let start = at(2026, 12, 8, 13, 0), end = at(2026, 12, 8, 13, 30)
    check(canJoin(start: start, end: end, allDay: false, hasLink: true, now: at(2026, 12, 8, 12, 55)), "10 minutes out")
    check(!canJoin(start: start, end: end, allDay: false, hasLink: true, now: at(2026, 12, 8, 12, 45)), "too early")
    check(canJoin(start: start, end: end, allDay: false, hasLink: true, now: at(2026, 12, 8, 13, 10)), "in progress")
    check(!canJoin(start: start, end: end, allDay: false, hasLink: true, now: end), "over")
    check(!canJoin(start: start, end: end, allDay: false, hasLink: false, now: at(2026, 12, 8, 13, 10)), "no link")
    check(!canJoin(start: start, end: end, allDay: true, hasLink: true, now: at(2026, 12, 8, 13, 10)), "all day")
}
