import Foundation

/// The column's small pieces of logic, kept out of the views so they can be tested without SwiftUI:
/// the week number in the chrono, the data cascade's row split and the TASKS header's bridge.
enum ColumnChrome {
    /// ISO week number (1...53), so the chrono's WEEK matches the stardate year.
    static func weekNumber(_ date: Date, calendar: Calendar = Calendar(identifier: .iso8601)) -> Int {
        calendar.component(.weekOfYear, from: date)
    }

    /// Every cascade row's character count, so the block's right edge and left edge both line up.
    static let cascadeWidth = 34
    /// The cascade's right-aligned block.
    static let cascadeBlockWidth: CGFloat = 256

    /// Lays the cascade's tokens into three rows of exactly `cascadeWidth` characters, in order. A token
    /// that doesn't fit pads the row with its leading digits and starts the next row whole; the tokens
    /// repeat once they run out. Every character comes from a live value, so the rows only change when
    /// the values do.
    static func cascadeRows(_ tokens: [String], width: Int = cascadeWidth) -> [String] {
        let live = tokens.filter { !$0.isEmpty }
        guard !live.isEmpty, width > 0 else { return ["", "", ""] }
        var rows: [String] = []
        var i = 0
        for _ in 0..<3 {
            var row = ""
            while row.count < width {
                let token = live[i % live.count]
                let room = width - row.count - (row.isEmpty ? 0 : 1)
                if token.count <= room {
                    row += (row.isEmpty ? "" : " ") + token
                    i += 1
                } else if row.isEmpty {
                    row = String(token.prefix(width))
                    i += 1
                } else if room == 0 {
                    row += String(token.prefix(1))
                } else {
                    row += " " + token.prefix(room)
                }
            }
            rows.append(row)
        }
        return rows
    }

    /// The top frame's bottom bar: the condition, then the registry.
    static func conditionBar(condition: String, conditionRole: String, registry: String) -> [LBarSegment] {
        [LBarSegment(condition, role: conditionRole), LBarSegment(registry, role: "railCore", width: 80)]
    }

    /// The main frame's top bar. Its first segment takes the elbow's color when it is drawn.
    static func mainTopBar() -> [LBarSegment] {
        [LBarSegment("LOCAL SENSORS", role: "railAtmos"),
         LBarSegment("", role: "accent", width: 18),
         LBarSegment("", role: "cap", width: 44)]
    }

    /// The main frame's bottom bar: "STARDATE 80924.9 | READY ROOM".
    static func bottomBar(stardate: String) -> [LBarSegment] {
        [LBarSegment("STARDATE \(stardate)", role: "railAtmos"), LBarSegment("READY ROOM", role: "cap", width: 80)]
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
