import Foundation

/// A terminal color used for cell styling.
enum TerminalColor: Equatable {
    case `default`
    case indexed16(UInt8)
    case indexed256(UInt8)
    case trueColor(r: UInt8, g: UInt8, b: UInt8)
}

/// Style carried by a cell.
struct TerminalStyle: Equatable {
    var foreground: TerminalColor = .default
    var background: TerminalColor = .default
    var bold = false
    var dim = false
    var italic = false
    var underline = false
    var inverse = false
}

/// One cell in the terminal grid.
struct TerminalCell: Equatable {
    var char: String = ""
    var style: TerminalStyle = TerminalStyle()
    var foreground: TerminalColor { style.foreground }
    var background: TerminalColor { style.background }
    var bold: Bool { style.bold }
    var dim: Bool { style.dim }
    var italic: Bool { style.italic }
    var underline: Bool { style.underline }
    var inverse: Bool { style.inverse }
}

/// A two-dimensional terminal screen with main/alternate buffers, scroll region, and cursor.
final class TerminalScreen {
    /// Rows of history kept beyond the live grid.
    static let scrollbackLimit = 5_000

    private(set) var cols: Int
    private(set) var rows: Int
    private var mainCells: [[TerminalCell]]
    private var altCells: [[TerminalCell]]?
    private var mainCursor = TerminalCursor()
    private var altCursor: TerminalCursor?
    private var savedCursor = TerminalCursor()
    private var mainStyle = TerminalStyle()
    private var altStyle: TerminalStyle?

    private(set) var cursor: TerminalCursor
    private var cells: [[TerminalCell]]
    private var style: TerminalStyle

    private var scrollTop: Int = 0
    private var scrollBottom: Int = 0
    private var lastWrittenScalar: Unicode.Scalar?

    /// Rows evicted off the top of the full-screen main buffer, oldest first.
    private var scrollback: [[TerminalCell]] = []
    /// How many history rows the view is scrolled back from the live bottom.
    private(set) var viewportOffset = 0
    /// Active text selection over combined-buffer lines, owned here so buffer events can adjust it.
    var selection: TerminalSelection?

    private var mouseModes: Set<Int> = []

    var cursorVisible = true
    var applicationCursor = false
    var bracketedPaste = false
    var autoWrap = true
    var sgrMouseEncoding = false
    /// The window title the running program set with OSC 0/2, for the bottom bar.
    private(set) var title = ""
    /// The last command's exit status, when the shell reports it with OSC 133;D.
    private(set) var lastExitStatus: Int?

    var usingAlternateScreen: Bool { altCells != nil }
    var mouseReporting: Bool { !mouseModes.isEmpty }
    var scrollbackCount: Int { scrollback.count }

    init(cols: Int, rows: Int) {
        self.cols = max(1, cols)
        self.rows = max(1, rows)
        self.mainCells = TerminalScreen.blankCells(cols: self.cols, rows: self.rows)
        self.cells = TerminalScreen.blankCells(cols: self.cols, rows: self.rows)
        self.cursor = TerminalCursor()
        self.style = TerminalStyle()
        self.scrollBottom = self.rows - 1
    }

    // MARK: - Writing and cursor motion

    func write(_ text: String) {
        for scalar in text.unicodeScalars {
            writeScalar(scalar)
        }
    }

    func writeScalar(_ scalar: Unicode.Scalar) {
        let s = String(scalar)
        switch scalar.value {
        case 0x0A:
            lineFeed()
        case 0x0D:
            carriageReturn()
        case 0x08:
            moveCursorLeft(1)
        case 0x09:
            tab()
        case 0x07:
            break // BEL
        default:
            guard scalar.value >= 0x20 || scalar.value == 0x09 else { return }
            lastWrittenScalar = scalar
            if autoWrap && cursor.col >= cols {
                cursor.col = 0
                lineFeed()
            }
            if cursor.row < rows && cursor.col < cols {
                cells[cursor.row][cursor.col] = TerminalCell(char: s, style: style)
                cursor.col += 1
            }
        }
    }

    func repeatLastScalar(_ n: Int) {
        guard let scalar = lastWrittenScalar else { return }
        let count = max(1, min(n, cols * rows))
        for _ in 0..<count {
            writeScalar(scalar)
        }
    }

    func lineFeed() {
        if cursor.row == scrollBottom {
            scrollUp()
        } else if cursor.row < rows - 1 {
            cursor.row += 1
        }
    }

    func carriageReturn() {
        cursor.col = 0
    }

    func tab() {
        let next = (cursor.col / 8 + 1) * 8
        cursor.col = min(next, cols - 1)
    }

    func moveCursorUp(_ n: Int) {
        cursor.row = max(scrollTop, cursor.row - max(1, n))
    }

    func moveCursorDown(_ n: Int) {
        cursor.row = min(scrollBottom, cursor.row + max(1, n))
    }

    func moveCursorLeft(_ n: Int) {
        cursor.col = max(0, cursor.col - max(1, n))
    }

    func moveCursorRight(_ n: Int) {
        cursor.col = min(cols - 1, cursor.col + max(1, n))
    }

    func moveCursorToColumn(_ col: Int) {
        cursor.col = max(0, min(cols - 1, col - 1))
    }

    func setCursor(row: Int, col: Int) {
        cursor.row = max(0, min(rows - 1, row))
        cursor.col = max(0, min(cols - 1, col))
    }

    func setCursorFromOneBased(row: Int, col: Int) {
        setCursor(row: row - 1, col: col - 1)
    }

    func setRowFromOneBased(_ row: Int) {
        cursor.row = max(0, min(rows - 1, row - 1))
    }

    func reverseIndex() {
        if cursor.row == scrollTop {
            scrollDown()
        } else if cursor.row > 0 {
            cursor.row -= 1
        }
    }

    func saveCursor() {
        savedCursor = cursor
    }

    func restoreCursor() {
        cursor = savedCursor
    }

    // MARK: - Erase and scrolling

    func clearDisplay() {
        cells = Array(repeating: Array(repeating: eraseCell(), count: cols), count: rows)
        cursor = TerminalCursor()
        savedCursor = TerminalCursor()
    }

    func clearToEndOfScreen() {
        let blank = eraseCell()
        for c in cursor.col..<cols { cells[cursor.row][c] = blank }
        for r in (cursor.row + 1)..<rows {
            for c in 0..<cols { cells[r][c] = blank }
        }
    }

    func clearToStartOfScreen() {
        let blank = eraseCell()
        for c in 0...cursor.col { cells[cursor.row][c] = blank }
        for r in 0..<cursor.row {
            for c in 0..<cols { cells[r][c] = blank }
        }
    }

    func clearLine() {
        let blank = eraseCell()
        for c in 0..<cols { cells[cursor.row][c] = blank }
    }

    func clearToEndOfLine() {
        let blank = eraseCell()
        for c in cursor.col..<cols { cells[cursor.row][c] = blank }
    }

    func clearToStartOfLine() {
        let blank = eraseCell()
        for c in 0...cursor.col { cells[cursor.row][c] = blank }
    }

    func eraseCharacters(_ n: Int) {
        let blank = eraseCell()
        let count = max(1, n)
        for i in 0..<count {
            let col = cursor.col + i
            guard col < cols else { break }
            cells[cursor.row][col] = blank
        }
    }

    func setScrollRegion(top: Int, bottom: Int) {
        let t = max(1, top)
        let b = min(rows, bottom)
        guard t < b else { return }
        scrollTop = t - 1
        scrollBottom = b - 1
    }

    func scrollUp() {
        let removed = cells.remove(at: scrollTop)
        let blankRow = Array(repeating: eraseCell(), count: cols)
        cells.insert(blankRow, at: scrollBottom)
        if !usingAlternateScreen && scrollTop == 0 && scrollBottom == rows - 1 {
            pushScrollback(removed)
        }
    }

    func scrollDown() {
        let removed = cells.remove(at: scrollBottom)
        let blankRow = Array(repeating: eraseCell(), count: cols)
        cells.insert(blankRow, at: scrollTop)
        // Reverse scrolling has no history semantics; the removed line is discarded.
        _ = removed
    }

    private func pushScrollback(_ line: [TerminalCell]) {
        scrollback.append(line)
        if scrollback.count > TerminalScreen.scrollbackLimit {
            let dropped = scrollback.count - TerminalScreen.scrollbackLimit
            scrollback.removeFirst(dropped)
            selection = selection?.scrollbackTrimmed(dropped)
        }
        // Keep a scrolled-back viewport anchored on the same lines as history grows above it.
        if viewportOffset > 0 {
            viewportOffset = min(viewportOffset + 1, scrollback.count)
        }
    }

    // MARK: - Scrollback viewport

    /// `0` is the live bottom; each step shows one more history row above it.
    func setViewportOffset(_ offset: Int) {
        viewportOffset = max(0, min(offset, scrollback.count))
    }

    func scrollViewport(by lines: Int) {
        setViewportOffset(viewportOffset + lines)
    }

    func snapToBottom() {
        viewportOffset = 0
    }

    func snapToTop() {
        viewportOffset = scrollback.count
    }

    func clearScrollback() {
        scrollback.removeAll()
        viewportOffset = 0
        selection = nil
    }

    /// The combined-buffer line shown at a viewport row: history index in the main screen,
    /// or the visible row itself in the alternate screen.
    func bufferLine(forVisibleRow row: Int) -> Int {
        usingAlternateScreen ? row : scrollback.count - viewportOffset + row
    }

    /// A cell in the combined buffer (scrollback + live grid).
    func bufferCellAt(line: Int, col: Int) -> TerminalCell? {
        guard col >= 0, col < cols else { return nil }
        if usingAlternateScreen { return cellAt(row: line, col: col) }
        guard line >= 0 else { return nil }
        if line < scrollback.count {
            let row = scrollback[line]
            return col < row.count ? row[col] : TerminalCell()
        }
        return cellAt(row: line - scrollback.count, col: col)
    }

    /// The cell shown at a viewport row, combining history above the live grid.
    func visibleCellAt(row: Int, col: Int) -> TerminalCell? {
        guard row >= 0, row < rows else { return nil }
        return bufferCellAt(line: bufferLine(forVisibleRow: row), col: col)
    }

    func insertLines(_ n: Int) {
        let count = max(1, n)
        let blankRow = Array(repeating: eraseCell(), count: cols)
        for _ in 0..<count {
            guard cursor.row <= scrollBottom else { break }
            cells.insert(blankRow, at: cursor.row)
            cells.remove(at: scrollBottom + 1)
        }
    }

    func deleteLines(_ n: Int) {
        let count = max(1, n)
        let blankRow = Array(repeating: eraseCell(), count: cols)
        for _ in 0..<count {
            guard cursor.row <= scrollBottom else { break }
            cells.remove(at: cursor.row)
            cells.insert(blankRow, at: scrollBottom)
        }
    }

    func insertCharacters(_ n: Int) {
        let count = max(1, n)
        let blank = eraseCell()
        var row = cells[cursor.row]
        for _ in 0..<count {
            row.insert(blank, at: cursor.col)
            row.removeLast()
        }
        cells[cursor.row] = row
    }

    func deleteCharacters(_ n: Int) {
        let count = max(1, n)
        let blank = eraseCell()
        var row = cells[cursor.row]
        for _ in 0..<count {
            guard cursor.col < row.count else { break }
            row.remove(at: cursor.col)
            row.append(blank)
        }
        cells[cursor.row] = row
    }

    // MARK: - Style and color

    func resetStyle() {
        style = TerminalStyle()
    }

    func setForeground(_ color: TerminalColor) {
        style.foreground = color
    }

    func setBackground(_ color: TerminalColor) {
        style.background = color
    }

    func setBold(_ bold: Bool) {
        style.bold = bold
    }

    func setDim(_ dim: Bool) {
        style.dim = dim
    }

    func setItalic(_ italic: Bool) {
        style.italic = italic
    }

    func setUnderline(_ underline: Bool) {
        style.underline = underline
    }

    func setInverse(_ inverse: Bool) {
        style.inverse = inverse
    }

    // MARK: - Modes

    func setCursorVisible(_ visible: Bool) {
        cursorVisible = visible
    }

    func setApplicationCursor(_ app: Bool) {
        applicationCursor = app
    }

    func setBracketedPaste(_ enabled: Bool) {
        bracketedPaste = enabled
    }

    /// Mouse reporting is a union of modes (1000 press, 1002 drag, 1003 motion).
    func setMouseMode(_ mode: Int, enabled: Bool) {
        if enabled {
            mouseModes.insert(mode)
        } else {
            mouseModes.remove(mode)
        }
    }

    func setSGRMouse(_ enabled: Bool) {
        sgrMouseEncoding = enabled
    }

    func setAutoWrap(_ wrap: Bool) {
        autoWrap = wrap
    }

    // MARK: - Alternate screen

    func useAlternateScreen(_ use: Bool) {
        selection = nil
        if use && !usingAlternateScreen {
            viewportOffset = 0
            altCells = TerminalScreen.blankCells(cols: cols, rows: rows)
            altCursor = TerminalCursor()
            altStyle = TerminalStyle()
            swapToAlternate()
        } else if !use && usingAlternateScreen {
            swapToMain()
            altCells = nil
            altCursor = nil
            altStyle = nil
        }
    }

    private func swapToAlternate() {
        mainCells = cells
        mainCursor = cursor
        mainStyle = style
        cells = altCells!
        cursor = altCursor!
        style = altStyle!
        scrollTop = 0
        scrollBottom = rows - 1
    }

    private func swapToMain() {
        altCells = cells
        altCursor = cursor
        altStyle = style
        cells = mainCells
        cursor = mainCursor
        style = mainStyle
        scrollTop = 0
        scrollBottom = rows - 1
    }

    // MARK: - Resize

    /// OSC 0/2: the running program names its window. The bottom bar shows it when it's set.
    func setTitle(_ next: String) {
        title = next
    }

    /// OSC 133;D: shell integration reported the last command's exit status.
    func setLastExitStatus(_ code: Int) {
        lastExitStatus = code
    }

    func resize(cols newCols: Int, rows newRows: Int) {
        selection = nil
        let nc = max(1, newCols)
        let nr = max(1, newRows)
        func resized(_ original: [[TerminalCell]]) -> [[TerminalCell]] {
            var result = [[TerminalCell]]()
            for r in 0..<nr {
                var row = [TerminalCell]()
                for c in 0..<nc {
                    if r < original.count && c < original[r].count {
                        row.append(original[r][c])
                    } else {
                        row.append(TerminalCell())
                    }
                }
                result.append(row)
            }
            return result
        }
        if usingAlternateScreen {
            mainCells = resized(mainCells)
            cells = resized(cells)
            altCells = cells
        } else {
            cells = resized(cells)
            mainCells = cells
        }
        // History rows follow the grid width so they stay safe to render.
        scrollback = scrollback.map { row in
            var result = [TerminalCell]()
            result.reserveCapacity(nc)
            for c in 0..<nc {
                result.append(c < row.count ? row[c] : TerminalCell())
            }
            return result
        }
        viewportOffset = min(viewportOffset, scrollback.count)
        self.cols = nc
        self.rows = nr
        cursor.row = min(cursor.row, nr - 1)
        cursor.col = min(cursor.col, nc - 1)
        scrollTop = 0
        scrollBottom = nr - 1
    }

    // MARK: - Queries

    func cursorPositionReport() -> Data {
        Data("\u{001B}[\(cursor.row + 1);\(cursor.col + 1)R".utf8)
    }

    func deviceAttributes() -> Data {
        Data("\u{001B}[?1;2c".utf8)
    }

    func statusReport() -> Data {
        Data("\u{001B}[0n".utf8)
    }

    // MARK: - Access

    func cellAt(row: Int, col: Int) -> TerminalCell? {
        guard row >= 0, row < rows, col >= 0, col < cols else { return nil }
        return cells[row][col]
    }

    // MARK: - Helpers

    private func eraseCell() -> TerminalCell {
        TerminalCell(char: "", style: TerminalStyle(background: style.background))
    }

    private static func blankCells(cols: Int, rows: Int) -> [[TerminalCell]] {
        Array(repeating: Array(repeating: TerminalCell(), count: cols), count: rows)
    }
}

struct TerminalCursor: Equatable {
    var row = 0
    var col = 0
}
