import Foundation

let terminalScreenTests: [(String, () throws -> Void)] = [
    ("testHelloWorldTwoRows", testHelloWorldTwoRows),
    ("testClearDisplay", testClearDisplay),
    ("testCursorPosition", testCursorPosition),
    ("testRedText", testRedText),
    ("testScrollAtBottomRow", testScrollAtBottomRow),
    ("testScrollRegion", testScrollRegion),
    ("testResizePreservesContent", testResizePreservesContent),
    ("testAlternateScreenRestore", testAlternateScreenRestore),
    ("testCursorVisibility", testCursorVisibility),
    ("testResizePreservesAlternateScreenContent", testResizePreservesAlternateScreenContent),
    ("testBackgroundColorErase", testBackgroundColorErase),
    ("testScrollbackKeepsEvictedLines", testScrollbackKeepsEvictedLines),
    ("testViewportOffsetClampsAndSnaps", testViewportOffsetClampsAndSnaps),
    ("testViewportStaysAnchoredWhenNewLinesArrive", testViewportStaysAnchoredWhenNewLinesArrive),
    ("testAlternateScreenNeverFillsScrollback", testAlternateScreenNeverFillsScrollback),
    ("testScrollRegionDoesNotFillScrollback", testScrollRegionDoesNotFillScrollback),
    ("testClearScrollback", testClearScrollback),
    ("testMouseModes", testMouseModes),
]

private func makeScreen(cols: Int = 80, rows: Int = 24) -> TerminalScreen {
    TerminalScreen(cols: cols, rows: rows)
}

func testHelloWorldTwoRows() {
    let screen = makeScreen(cols: 20, rows: 5)
    screen.write("hello")
    screen.lineFeed()
    screen.carriageReturn()
    screen.write("world")
    check(screen.cellAt(row: 0, col: 0)?.char == "h", "row0 col0")
    check(screen.cellAt(row: 1, col: 0)?.char == "w", "row1 col0")
    check(screen.cursor.row == 1 && screen.cursor.col == 5, "cursor \(screen.cursor)")
}

func testClearDisplay() {
    let screen = makeScreen(cols: 20, rows: 5)
    screen.write("hello")
    screen.clearDisplay()
    check(screen.cellAt(row: 0, col: 0)?.char.isEmpty != false, "not cleared")
    check(screen.cursor.row == 0 && screen.cursor.col == 0, "cursor reset")
}

func testCursorPosition() {
    let screen = makeScreen(cols: 20, rows: 5)
    screen.setCursor(row: 2, col: 4)
    check(screen.cursor.row == 2 && screen.cursor.col == 4, "cursor \(screen.cursor)")
    screen.write("x")
    check(screen.cellAt(row: 2, col: 4)?.char == "x", "written at cursor")
}

func testRedText() {
    let screen = makeScreen(cols: 20, rows: 5)
    screen.setForeground(.indexed16(1))
    screen.write("red")
    let cell = screen.cellAt(row: 0, col: 0)
    check(cell?.foreground == .indexed16(1), "foreground \(String(describing: cell?.foreground))")
}

func testScrollAtBottomRow() {
    let screen = makeScreen(cols: 10, rows: 3)
    screen.setCursor(row: 2, col: 0)
    screen.write("bottom")
    screen.lineFeed()
    check(screen.cursor.row == 2, "cursor still on last row")
    check(screen.cellAt(row: 1, col: 0)?.char == "b", "scrolled line at row1")
    check(screen.cellAt(row: 2, col: 0)?.char.isEmpty != false, "new blank line")
}

func testScrollRegion() {
    let screen = makeScreen(cols: 10, rows: 6)
    // 1-based DECSTBM: lines 2-5, which are 0-indexed rows 1-4.
    screen.setScrollRegion(top: 2, bottom: 5)
    for i in 0..<6 {
        screen.setCursor(row: i, col: 0)
        screen.write("\(i)")
    }
    // Cursor on the bottom row of the scroll region so the region scrolls.
    screen.setCursor(row: 4, col: 0)
    screen.lineFeed()
    // Rows outside the region stay fixed.
    check(screen.cellAt(row: 0, col: 0)?.char == "0", "top fixed")
    check(screen.cellAt(row: 5, col: 0)?.char == "5", "bottom fixed")
    // Region rows 1-4 scroll up by one line.
    check(screen.cellAt(row: 1, col: 0)?.char == "2", "region row1 from old row2")
    check(screen.cellAt(row: 2, col: 0)?.char == "3", "region row2 from old row3")
    check(screen.cellAt(row: 3, col: 0)?.char == "4", "region row3 from old row4")
    check(screen.cellAt(row: 4, col: 0)?.char.isEmpty != false, "region row4 new blank")
}

func testResizePreservesContent() {
    let screen = makeScreen(cols: 10, rows: 5)
    screen.write("0123456789")
    screen.resize(cols: 8, rows: 6)
    check(screen.cols == 8 && screen.rows == 6, "dimensions")
    for (i, c) in "01234567".enumerated() {
        check(screen.cellAt(row: 0, col: i)?.char == String(c), "col \(i)")
    }
    check(screen.cellAt(row: 0, col: 8) == nil, "old col 8 gone")
}

func testAlternateScreenRestore() {
    let screen = makeScreen(cols: 10, rows: 5)
    screen.write("main")
    screen.useAlternateScreen(true)
    screen.write("alt")
    check(screen.cellAt(row: 0, col: 0)?.char == "a", "alt content")
    screen.useAlternateScreen(false)
    check(screen.cellAt(row: 0, col: 0)?.char == "m", "main restored")
}

func testCursorVisibility() {
    let screen = makeScreen()
    check(screen.cursorVisible == true, "cursor visible by default")
    screen.setCursorVisible(false)
    check(screen.cursorVisible == false, "cursor hidden")
}

func testResizePreservesAlternateScreenContent() {
    let screen = makeScreen(cols: 20, rows: 6)
    screen.write("shell")
    screen.useAlternateScreen(true)
    screen.write("nvim")
    screen.resize(cols: 12, rows: 6)
    check(screen.cellAt(row: 0, col: 0)?.char == "n" && screen.cellAt(row: 0, col: 3)?.char == "m",
          "alternate screen content preserved on resize")
    screen.useAlternateScreen(false)
    check(screen.cellAt(row: 0, col: 0)?.char == "s", "main screen preserved after resize")
}

func testBackgroundColorErase() {
    let screen = makeScreen(cols: 6, rows: 3)
    screen.setForeground(.indexed16(1))
    screen.setBold(true)
    screen.setBackground(.indexed16(4))
    screen.setCursor(row: 0, col: 2)
    screen.clearToEndOfLine()
    let cell = screen.cellAt(row: 0, col: 4)!
    check(cell.char.isEmpty && cell.background == .indexed16(4) && cell.foreground == .default && !cell.bold,
          "clearToEndOfLine applies BCE: \(cell)")
    screen.clearDisplay()
    check(screen.cellAt(row: 2, col: 5)?.background == .indexed16(4), "clearDisplay applies BCE")
    screen.scrollUp()
    check(screen.cellAt(row: 2, col: 0)?.background == .indexed16(4), "scrollUp applies BCE")
}

func testScrollbackKeepsEvictedLines() {
    let screen = makeScreen(cols: 10, rows: 3)
    screen.write("one\r\ntwo\r\nthree\r\nfour")
    check(screen.scrollbackCount == 1, "one line evicted, got \(screen.scrollbackCount)")
    check(screen.visibleCellAt(row: 0, col: 0)?.char == "t", "live view starts at two")
    screen.setViewportOffset(1)
    check(screen.visibleCellAt(row: 0, col: 0)?.char == "o", "scrolled back to one")
    check(screen.visibleCellAt(row: 1, col: 0)?.char == "t", "two follows")
    check(screen.visibleCellAt(row: 2, col: 0)?.char == "t", "three follows")
    screen.snapToBottom()
    check(screen.visibleCellAt(row: 0, col: 0)?.char == "t", "snapped back to live")
}

func testViewportOffsetClampsAndSnaps() {
    let screen = makeScreen(cols: 10, rows: 3)
    screen.write("one\r\ntwo\r\nthree\r\nfour")
    screen.setViewportOffset(99)
    check(screen.viewportOffset == 1, "clamped to scrollback, got \(screen.viewportOffset)")
    screen.scrollViewport(by: 5)
    check(screen.viewportOffset == 1, "still clamped")
    screen.setViewportOffset(-3)
    check(screen.viewportOffset == 0, "never negative")
    screen.snapToTop()
    check(screen.viewportOffset == 1, "top is the oldest line")
}

func testViewportStaysAnchoredWhenNewLinesArrive() {
    let screen = makeScreen(cols: 10, rows: 3)
    screen.write("one\r\ntwo\r\nthree\r\nfour")
    screen.setViewportOffset(1)
    screen.write("\r\nfive")
    check(screen.scrollbackCount == 2, "another line evicted")
    check(screen.viewportOffset == 2, "viewport follows the same lines")
    check(screen.visibleCellAt(row: 0, col: 0)?.char == "o", "still showing one")
}

func testAlternateScreenNeverFillsScrollback() {
    let screen = makeScreen(cols: 10, rows: 3)
    screen.write("one\r\ntwo\r\nthree\r\nfour")
    screen.setViewportOffset(1)
    screen.useAlternateScreen(true)
    check(screen.viewportOffset == 0, "entering alt-screen snaps to live")
    screen.setCursor(row: 2, col: 0)
    for _ in 0..<4 { screen.lineFeed() }
    check(screen.scrollbackCount == 1, "alt-screen scrolling adds nothing")
    screen.useAlternateScreen(false)
    check(screen.scrollbackCount == 1, "main scrollback survives")
}

func testScrollRegionDoesNotFillScrollback() {
    let screen = makeScreen(cols: 10, rows: 4)
    screen.setScrollRegion(top: 2, bottom: 3)
    screen.setCursor(row: 2, col: 0)
    for _ in 0..<3 { screen.lineFeed() }
    check(screen.scrollbackCount == 0, "DECSTBM sub-region scrolls are not history")
}

func testClearScrollback() {
    let screen = makeScreen(cols: 10, rows: 3)
    screen.write("one\r\ntwo\r\nthree\r\nfour")
    screen.setViewportOffset(1)
    screen.clearScrollback()
    check(screen.scrollbackCount == 0 && screen.viewportOffset == 0, "scrollback cleared and snapped")
}

func testMouseModes() {
    let screen = makeScreen()
    check(!screen.mouseReporting && !screen.sgrMouseEncoding, "off by default")
    screen.setMouseMode(1000, enabled: true)
    check(screen.mouseReporting, "press reporting")
    screen.setMouseMode(1002, enabled: true)
    screen.setMouseMode(1000, enabled: false)
    check(screen.mouseReporting, "drag reporting still active")
    screen.setMouseMode(1002, enabled: false)
    check(!screen.mouseReporting, "all modes off")
    screen.setSGRMouse(true)
    check(screen.sgrMouseEncoding, "SGR encoding on")
    screen.setSGRMouse(false)
    check(!screen.sgrMouseEncoding, "SGR encoding off")
}
