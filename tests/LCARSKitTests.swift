import Foundation

let lcarsKitTests: [(String, () throws -> Void)] = [
    ("testInkIsBlackOnLightFills", testInkIsBlackOnLightFills),
    ("testInkIsStarlightOnDarkFills", testInkIsStarlightOnDarkFills),
    ("testLuminanceOrdering", testLuminanceOrdering),
    ("testInkOnEveryFillPassesContrast", testInkOnEveryFillPassesContrast),
    ("testInkTakesTheStrongerContrast", testInkTakesTheStrongerContrast),
    ("testMonthStepClampsTheDay", testMonthStepClampsTheDay),
    ("testMonthStepKeepsLeapDay", testMonthStepKeepsLeapDay),
    ("testYearStepClampsLeapDay", testYearStepClampsLeapDay),
    ("testDayStepCrossesMonths", testDayStepCrossesMonths),
    ("testMakeRejectsImpossibleDates", testMakeRejectsImpossibleDates),
]

private let starlight = "#F3F4F7"

func testInkIsBlackOnLightFills() {
    for fill in ["#FF977B", "#F6B26B", "#FF6753", "#9EA5BA"] {
        check(LCARSInk.inkHex(onHex: fill, darkInk: starlight) == LCARSInk.black, "\(fill) took \(LCARSInk.inkHex(onHex: fill, darkInk: starlight))")
    }
}

func testInkIsStarlightOnDarkFills() {
    for fill in ["#52596E", "#2A7193", "#1C3C55", "#2F3749", "#07080D"] {
        check(LCARSInk.inkHex(onHex: fill, darkInk: starlight) == starlight, "\(fill) took \(LCARSInk.inkHex(onHex: fill, darkInk: starlight))")
    }
}

func testLuminanceOrdering() {
    check(LCARSInk.luminance("#FFFFFF") > LCARSInk.luminance("#FF977B"), "white is not brighter than accent")
    check(LCARSInk.luminance("#FF977B") > LCARSInk.luminance("#52596E"), "accent is not brighter than railTop")
    check(LCARSInk.luminance("#52596E") > LCARSInk.luminance("#07080D"), "railTop is not brighter than black")
    check(LCARSInk.luminance("#not-a-color") == 0, "a bad hex should read as black")
}

private var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(secondsFromGMT: 0)!
    return c
}

private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

private func ymd(_ date: Date) -> String {
    let c = LCARSDate.parts(of: date, calendar: utc)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
}

func testMonthStepClampsTheDay() {
    check(ymd(LCARSDate.step(day(2026, 1, 31), .month, by: 1, calendar: utc)) == "2026-02-28",
          "Jan 31 + 1 month: \(ymd(LCARSDate.step(day(2026, 1, 31), .month, by: 1, calendar: utc)))")
    check(ymd(LCARSDate.step(day(2026, 3, 31), .month, by: -1, calendar: utc)) == "2026-02-28",
          "Mar 31 - 1 month: \(ymd(LCARSDate.step(day(2026, 3, 31), .month, by: -1, calendar: utc)))")
}

func testMonthStepKeepsLeapDay() {
    check(ymd(LCARSDate.step(day(2024, 1, 31), .month, by: 1, calendar: utc)) == "2024-02-29",
          "Jan 31 + 1 month in a leap year: \(ymd(LCARSDate.step(day(2024, 1, 31), .month, by: 1, calendar: utc)))")
}

func testYearStepClampsLeapDay() {
    check(ymd(LCARSDate.step(day(2024, 2, 29), .year, by: 1, calendar: utc)) == "2025-02-28",
          "Feb 29 + 1 year: \(ymd(LCARSDate.step(day(2024, 2, 29), .year, by: 1, calendar: utc)))")
}

func testDayStepCrossesMonths() {
    check(ymd(LCARSDate.step(day(2026, 12, 31), .day, by: 1, calendar: utc)) == "2027-01-01",
          "Dec 31 + 1 day: \(ymd(LCARSDate.step(day(2026, 12, 31), .day, by: 1, calendar: utc)))")
}

func testMakeRejectsImpossibleDates() {
    check(LCARSDate.make(month: 2, day: 30, year: 2026, calendar: utc) == nil, "February 30 should not exist")
    check(LCARSDate.make(month: 2, day: 29, year: 2024, calendar: utc) != nil, "February 29, 2024 should exist")
    check(LCARSDate.make(month: 13, day: 1, year: 2026, calendar: utc) == nil, "month 13 should not exist")
    check(LCARSDate.make(month: 12, day: 8, year: 2026, calendar: utc).map(ymd) == "2026-12-08", "December 8, 2026")
}

/// Every role drawn as a fill with bold 13 text on it, in every theme: its ink must reach WCAG AA (4.5:1).
func testInkOnEveryFillPassesContrast() {
    let fills = ["railTop", "railAtmos", "railCore", "railAgenda", "subAgenda", "cap", "accent", "pillNow", "pillNext",
                 "pill", "pillAllDay", "warn", "alert", "info", "meterOk", "ok"]
    for (name, palette) in ThemePalettes.all {
        let darkInk = palette["numeral"] ?? "#FFFFFF"
        for role in fills {
            guard let fill = palette[role] else { continue }
            let ink = LCARSInk.inkHex(onHex: fill, darkInk: darkInk)
            let ratio = LCARSInk.contrast(fill, ink)
            check(ratio >= 4.5, "\(name) \(role) \(fill) with ink \(ink) is \(String(format: "%.2f", ratio)):1")
        }
    }
}

func testInkTakesTheStrongerContrast() {
    // Mid-tone fills, where a fixed luminance cut picks the weaker ink.
    for fill in ["#6D748C", "#E7442A", "#F0643C", "#4F7BFF"] {
        let ink = LCARSInk.inkHex(onHex: fill, darkInk: starlight)
        let other = ink == LCARSInk.black ? starlight : LCARSInk.black
        check(LCARSInk.contrast(fill, ink) >= LCARSInk.contrast(fill, other), "\(fill) took the weaker ink \(ink)")
    }
    check(abs(LCARSInk.contrast("#FFFFFF", "#000000") - 21) < 0.01, "white on black is 21:1")
}
