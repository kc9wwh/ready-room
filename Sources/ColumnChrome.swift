import Foundation

/// The column's small pieces of logic, kept out of the views so they can be tested without SwiftUI:
/// the week number in the chrono, the data cascade's row split and the TASKS header's bridge.
enum ColumnChrome {
    /// ISO week number (1...53), so the chrono's WEEK matches the stardate year.
    static func weekNumber(_ date: Date, calendar: Calendar = Calendar(identifier: .iso8601)) -> Int {
        calendar.component(.weekOfYear, from: date)
    }

    /// Splits the cascade's tokens into three rows, keeping their order. The earlier rows take the extras.
    static func cascadeRows(_ tokens: [String]) -> [String] {
        guard !tokens.isEmpty else { return ["", "", ""] }
        let base = tokens.count / 3, extra = tokens.count % 3
        var rows: [String] = []
        var i = 0
        for r in 0..<3 {
            let n = base + (r < extra ? 1 : 0)
            rows.append(tokens[i..<i + n].joined(separator: " "))
            i += n
        }
        return rows
    }

    /// Where the 14-pt bridge leaves the BACKLOG pill: 10 in from its leading edge, so it reads as
    /// coming out of the button. `plusWidth` and `gap` are the header group's first segment and its gap.
    static func bridgeStart(plusWidth: CGFloat, gap: CGFloat) -> CGFloat { plusWidth + gap + 10 }

    /// The clock as the chrono rail's code: "1422".
    static func clockDigits(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
