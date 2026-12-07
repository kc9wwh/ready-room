import Foundation

let terminalSelectionTests: [(String, () throws -> Void)] = [
    ("testSelectionNormalizesEndpoints", testSelectionNormalizesEndpoints),
    ("testSelectionContains", testSelectionContains),
    ("testSelectedText", testSelectedText),
    ("testSelectedTextTrimsTrailingSpaces", testSelectedTextTrimsTrailingSpaces),
    ("testSelectedTextInAlternateScreen", testSelectedTextInAlternateScreen),
    ("testWordRange", testWordRange),
    ("testFullLine", testFullLine),
    ("testHitTest", testHitTest),
    ("testScrollbackTrimShiftsSelection", testScrollbackTrimShiftsSelection),
    ("testScrollbackLimitTrimsSelection", testScrollbackLimitTrimsSelection),
    ("testScreenClearsSelection", testScreenClearsSelection),
]

func testSelectionNormalizesEndpoints() {
    let forward = TerminalSelection(anchor: .init(line: 1, col: 2), head: .init(line: 3, col: 4))
    let backward = TerminalSelection(anchor: .init(line: 3, col: 4), head: .init(line: 1, col: 2))
    check(forward.from == .init(line: 1, col: 2) && forward.to == .init(line: 3, col: 4), "forward order")
    check(backward.from == forward.from && backward.to == forward.to, "backward drag normalizes the same")
}

func testSelectionContains() {
    let selection = TerminalSelection(anchor: .init(line: 1, col: 2), head: .init(line: 3, col: 4))
    check(selection.contains(line: 1, col: 2), "start endpoint")
    check(selection.contains(line: 2, col: 0), "middle line from column zero")
    check(selection.contains(line: 3, col: 4), "end endpoint")
    check(!selection.contains(line: 0, col: 9), "before the range")
    check(!selection.contains(line: 1, col: 1), "before the start column")
    check(!selection.contains(line: 3, col: 5), "after the end column")
    check(!selection.contains(line: 4, col: 0), "after the range")
}

func testSelectedText() {
    let screen = TerminalScreen(cols: 8, rows: 3)
    screen.write("hello\r\nworld\r\nlast")
    let selection = TerminalSelection(anchor: .init(line: 0, col: 0), head: .init(line: 1, col: 3))
    let text = selection.selectedText(from: screen)
    check(text == "hello\nworl", "got \(text)")
}

func testSelectedTextTrimsTrailingSpaces() {
    let screen = TerminalScreen(cols: 8, rows: 2)
    screen.write("ab")
    let selection = TerminalSelection(anchor: .init(line: 0, col: 0), head: .init(line: 0, col: 5))
    check(selection.selectedText(from: screen) == "ab", "trailing blanks are trimmed")
}

func testSelectedTextInAlternateScreen() {
    let screen = TerminalScreen(cols: 8, rows: 3)
    screen.write("main\r\nmain2\r\nmain3\r\nmain4")
    check(screen.scrollbackCount == 1, "main history exists")
    screen.useAlternateScreen(true)
    screen.write("ALT")
    let selection = TerminalSelection(anchor: .init(line: 0, col: 0), head: .init(line: 0, col: 2))
    check(selection.selectedText(from: screen) == "ALT", "alt-screen lines are viewport rows, not history")
}

func testWordRange() {
    let screen = TerminalScreen(cols: 20, rows: 2)
    screen.write("foo bar-baz  qux")
    let word = TerminalSelection.word(at: .init(line: 0, col: 5), in: screen)
    check(word?.from == .init(line: 0, col: 4) && word?.to == .init(line: 0, col: 10),
          "selects the whole bar-baz run, got \(String(describing: word))")
    let blank = TerminalSelection.word(at: .init(line: 0, col: 3), in: screen)
    check(blank == nil, "a blank cell has no word")
}

func testFullLine() {
    let line = TerminalSelection.fullLine(2, cols: 6)
    check(line.from == .init(line: 2, col: 0) && line.to == .init(line: 2, col: 5), "spans the line")
}

/// The view is not flipped, so row 0 sits at bounds.height - cell.height.
func testHitTest() {
    let screen = TerminalScreen(cols: 8, rows: 10)
    let cell = CGSize(width: 10, height: 10)
    check(TerminalSelection.point(at: CGPoint(x: 0, y: 0), boundsHeight: 100, cellSize: cell, in: screen)
          == .init(line: 9, col: 0), "bottom-left is the last row")
    check(TerminalSelection.point(at: CGPoint(x: 35, y: 95), boundsHeight: 100, cellSize: cell, in: screen)
          == .init(line: 0, col: 3), "top row, third column")
    check(TerminalSelection.point(at: CGPoint(x: 999, y: -50), boundsHeight: 100, cellSize: cell, in: screen)
          == .init(line: 9, col: 7), "clamped to the grid")

    let scrolled = TerminalScreen(cols: 8, rows: 4)
    scrolled.write("0\r\n1\r\n2\r\n3\r\n4\r\n5")
    scrolled.setViewportOffset(1)
    check(TerminalSelection.point(at: CGPoint(x: 0, y: 39), boundsHeight: 40, cellSize: cell, in: scrolled)
          == .init(line: 1, col: 0), "viewport offset is part of the line")
}

func testScrollbackTrimShiftsSelection() {
    let selection = TerminalSelection(anchor: .init(line: 3, col: 2), head: .init(line: 5, col: 4))
    let shifted = selection.scrollbackTrimmed(2)
    check(shifted?.from == .init(line: 1, col: 2) && shifted?.to == .init(line: 3, col: 4),
          "selection shifts with the buffer")
    let clamped = TerminalSelection(anchor: .init(line: 1, col: 5), head: .init(line: 4, col: 2))
        .scrollbackTrimmed(3)
    check(clamped?.from == .init(line: 0, col: 0) && clamped?.to == .init(line: 1, col: 2),
          "a partially dropped start clamps to the buffer start")
    let gone = TerminalSelection(anchor: .init(line: 0, col: 1), head: .init(line: 2, col: 3))
        .scrollbackTrimmed(3)
    check(gone == nil, "a fully dropped selection is cleared")
}

func testScrollbackLimitTrimsSelection() {
    let screen = TerminalScreen(cols: 4, rows: 2)
    for _ in 0..<TerminalScreen.scrollbackLimit { screen.scrollUp() }
    screen.selection = TerminalSelection(anchor: .init(line: 10, col: 0), head: .init(line: 20, col: 0))
    screen.scrollUp()
    check(screen.selection?.from == .init(line: 9, col: 0) && screen.selection?.to == .init(line: 19, col: 0),
          "the screen shifts the selection when history drops its oldest row")

    screen.selection = TerminalSelection(anchor: .init(line: 0, col: 0), head: .init(line: 0, col: 0))
    screen.scrollUp()
    check(screen.selection == nil, "a selection pushed out is cleared")
}

func testScreenClearsSelection() {
    let screen = TerminalScreen(cols: 8, rows: 3)
    screen.selection = TerminalSelection(anchor: .init(line: 0, col: 0), head: .init(line: 0, col: 2))
    screen.useAlternateScreen(true)
    check(screen.selection == nil, "entering the alternate screen clears")
    screen.selection = TerminalSelection(anchor: .init(line: 0, col: 0), head: .init(line: 0, col: 2))
    screen.useAlternateScreen(false)
    check(screen.selection == nil, "returning clears")
    screen.selection = TerminalSelection(anchor: .init(line: 0, col: 0), head: .init(line: 0, col: 2))
    screen.resize(cols: 6, rows: 2)
    check(screen.selection == nil, "resize clears")
    screen.selection = TerminalSelection(anchor: .init(line: 0, col: 0), head: .init(line: 0, col: 2))
    screen.clearScrollback()
    check(screen.selection == nil, "clearing history clears")
}
