import Foundation

/// A text selection over the terminal's combined buffer (scrollback + live grid).
/// Lines are combined-buffer indices, so a selection stays on the same text while
/// the viewport scrolls or new lines enter history.
struct TerminalSelection: Equatable {
    struct Point: Equatable {
        var line: Int
        var col: Int
    }

    private(set) var anchor: Point
    private(set) var head: Point

    init(anchor: Point, head: Point) {
        self.anchor = anchor
        self.head = head
    }

    /// Ordered endpoints: dragging left or up selects the same range as right or down.
    var from: Point { ordered.0 }
    var to: Point { ordered.1 }

    private var ordered: (Point, Point) {
        if (anchor.line, anchor.col) <= (head.line, head.col) { return (anchor, head) }
        return (head, anchor)
    }

    func contains(line: Int, col: Int) -> Bool {
        let (start, end) = ordered
        if line < start.line || line > end.line { return false }
        if line == start.line && col < start.col { return false }
        if line == end.line && col > end.col { return false }
        return true
    }

    /// The selected text, one string per buffer line with trailing blanks trimmed.
    func selectedText(from screen: TerminalScreen) -> String {
        let (start, end) = ordered
        guard start.line >= 0, start.line <= end.line else { return "" }
        var lines: [String] = []
        for line in start.line...end.line {
            let first = line == start.line ? start.col : 0
            let last = line == end.line ? end.col : screen.cols - 1
            var text = ""
            if first <= last {
                for col in first...last {
                    let char = screen.bufferCellAt(line: line, col: col)?.char ?? ""
                    text += char.isEmpty ? " " : char
                }
            }
            lines.append(TerminalSelection.trimmingTrailingSpaces(text))
        }
        return lines.joined(separator: "\n")
    }

    /// The contiguous non-blank run around a point, for double-click.
    static func word(at point: Point, in screen: TerminalScreen) -> TerminalSelection? {
        guard isWordCell(screen.bufferCellAt(line: point.line, col: point.col)) else { return nil }
        var start = point.col
        while start > 0 && isWordCell(screen.bufferCellAt(line: point.line, col: start - 1)) {
            start -= 1
        }
        var end = point.col
        while end + 1 < screen.cols && isWordCell(screen.bufferCellAt(line: point.line, col: end + 1)) {
            end += 1
        }
        return TerminalSelection(anchor: Point(line: point.line, col: start),
                                 head: Point(line: point.line, col: end))
    }

    /// The whole buffer line, for triple-click.
    static func fullLine(_ line: Int, cols: Int) -> TerminalSelection {
        TerminalSelection(anchor: Point(line: line, col: 0), head: Point(line: line, col: max(0, cols - 1)))
    }

    /// Maps a point in view coordinates to a combined-buffer cell. The view is not
    /// flipped, so row 0 sits at `boundsHeight - cellHeight`.
    static func point(at location: CGPoint, boundsHeight: CGFloat, cellSize: CGSize,
                      in screen: TerminalScreen) -> Point {
        let cellHeight = max(1, cellSize.height)
        let cellWidth = max(1, cellSize.width)
        let row = max(0, min(screen.rows - 1, Int(floor((boundsHeight - location.y) / cellHeight))))
        let col = max(0, min(screen.cols - 1, Int(floor(location.x / cellWidth))))
        return Point(line: screen.bufferLine(forVisibleRow: row), col: col)
    }

    /// Keeps the selection on the same text after history drops its oldest rows.
    /// Returns nil when the whole selection fell out of the buffer.
    func scrollbackTrimmed(_ count: Int) -> TerminalSelection? {
        guard count > 0 else { return self }
        var start = from
        var end = to
        start.line -= count
        end.line -= count
        if end.line < 0 { return nil }
        if start.line < 0 {
            start.line = 0
            start.col = 0
        }
        return TerminalSelection(anchor: start, head: end)
    }

    private static func isWordCell(_ cell: TerminalCell?) -> Bool {
        guard let cell, let scalar = cell.char.unicodeScalars.first else { return false }
        return !CharacterSet.whitespaces.contains(scalar)
    }

    private static func trimmingTrailingSpaces(_ text: String) -> String {
        var end = text.endIndex
        while end > text.startIndex {
            let previous = text.index(before: end)
            if text[previous] != " " { break }
            end = previous
        }
        return String(text[..<end])
    }
}
