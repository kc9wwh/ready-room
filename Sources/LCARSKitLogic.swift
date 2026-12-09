import Foundation

// The parts of the LCARS R2 kit that don't need SwiftUI: the ink rule and the date stepping behind
// LDateSegments. tests/LCARSKitTests.swift covers both.

/// Ink for a fill: black or the theme's light ink, whichever reads better on it. That is black on light
/// fills and starlight on dark ones, and for mid-tones (slate, coral, red) the one with more contrast.
enum LCARSInk {
    /// The ink on light fills.
    static let black = "#07080D"

    /// `darkInk` is the theme's `numeral` role: starlight on titan, the text color elsewhere.
    static func inkHex(onHex fill: String, darkInk: String) -> String {
        contrast(fill, black) >= contrast(fill, darkInk) ? black : darkInk
    }

    /// WCAG contrast ratio between two colors, 1...21.
    static func contrast(_ a: String, _ b: String) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// WCAG relative luminance of `#RRGGBB`.
    static func luminance(_ hex: String) -> Double {
        guard let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) else { return 0 }
        func lin(_ c: UInt32) -> Double {
            let x = Double(c) / 255
            return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin((v >> 16) & 255) + 0.7152 * lin((v >> 8) & 255) + 0.0722 * lin(v & 255)
    }
}

/// Which readout of a date a step acts on.
enum LCARSDatePart: CaseIterable {
    case month, day, year
}

/// Date arithmetic behind `LDateSegments`: steps clamp the day to its month, so Jan 31 + a month is
/// Feb 28 (or 29), never March 3.
enum LCARSDate {
    static func parts(of date: Date, calendar: Calendar = .current) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: date)
    }

    /// How many days `month`/`year` has.
    static func days(inMonth month: Int, year: Int, calendar: Calendar = .current) -> Int {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: first) else { return 31 }
        return range.count
    }

    /// Moves one part of `date` by `delta`, keeping the time of day and the day inside its month.
    static func step(_ date: Date, _ part: LCARSDatePart, by delta: Int, calendar: Calendar = .current) -> Date {
        guard delta != 0 else { return date }
        if part == .day {
            return calendar.date(byAdding: .day, value: delta, to: date) ?? date
        }
        var c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        var year = c.year ?? 2000
        var month = c.month ?? 1
        switch part {
        case .month:
            let index = year * 12 + (month - 1) + delta
            year = index / 12
            month = index % 12 + 1
        case .year:
            year += delta
        case .day:
            break
        }
        c.year = year
        c.month = month
        c.day = min(c.day ?? 1, days(inMonth: month, year: year, calendar: calendar))
        return calendar.date(from: c) ?? date
    }

    /// The date for a month, day and year, or nil when it doesn't exist (February 30).
    static func make(month: Int, day: Int, year: Int, calendar: Calendar = .current) -> Date? {
        guard (1...12).contains(month), year > 0,
              (1...days(inMonth: month, year: year, calendar: calendar)).contains(day) else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }
}
