import Foundation

let terminalDemoTests: [(String, () throws -> Void)] = [
    ("testRepresentativeRowsStartAtColumnZero", testRepresentativeRowsStartAtColumnZero),
    ("testRepresentativePromptAndCursorStayTogether", testRepresentativePromptAndCursorStayTogether),
    ("testGitopsDemoReportsStatus", testGitopsDemoReportsStatus),
]

func testRepresentativeRowsStartAtColumnZero() {
    let screen = TerminalDemo.representativeScreen()
    // Row 9 is the oh-my-posh style segment, which starts with its two padding spaces.
    let expected = ["r", "O", "Y", "", "C", " ", "", "", "", " ", "r"]
    for (row, character) in expected.enumerated() {
        check(screen.cellAt(row: row, col: 0)?.char == character,
              "row \(row) starts with \(character): \(screen.cellAt(row: row, col: 0)?.char ?? "nil")")
    }
    check(screen.cellAt(row: 5, col: 2)?.char == "(", "indented help row keeps its leading spaces")
    check(screen.cellAt(row: 6, col: 8)?.char == "n", "first file row keeps its tab indentation")
    check(screen.cellAt(row: 7, col: 8)?.char == "n", "second file row keeps its tab indentation")
    check(screen.cellAt(row: 9, col: 3)?.background == .indexed256(39),
          "the segment row carries the colored background the render checks for seams")
}

/// The flyout render's session: a GitOps dry run whose title and exit feed the bottom bar.
func testGitopsDemoReportsStatus() {
    let screen = TerminalScreen(cols: 89, rows: 28)
    TerminalDemo.loadGitopsDryRun(screen)
    check(screen.title == "gitops dry run", "the run names its window: \(screen.title)")
    check(screen.lastExitStatus == 0, "and reports a clean exit")
    let rows = (0..<screen.rows).map { row in
        (0..<screen.cols).map { screen.cellAt(row: row, col: $0)?.char ?? "" }.joined()
    }
    check(rows.contains { $0.contains("fleetctl gitops") }, "the command shows")
    check(rows.contains { $0.contains("gitops dry run succeeded") }, "and its result")
}

func testRepresentativePromptAndCursorStayTogether() {
    let screen = TerminalDemo.representativeScreen()
    check(screen.cursor.row == 10, "cursor is on the final prompt row: \(screen.cursor)")
    check(screen.cursor.col == 15, "cursor immediately follows the prompt: \(screen.cursor)")
    check(screen.cellAt(row: 10, col: 0)?.char == "r", "final prompt starts at column zero")
    check(screen.cellAt(row: 10, col: 15)?.char.isEmpty != false, "cursor occupies the blank cell after the prompt")
}
