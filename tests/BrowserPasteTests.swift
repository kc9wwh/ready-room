import AppKit

let browserPasteTests: [(String, () throws -> Void)] = [
    ("testPasteboardAddsHTML", testPasteboardAddsHTML),
    ("testPasteboardLeavesOthersAlone", testPasteboardLeavesOthersAlone),
    ("testPasteTargetOnlyDocs", testPasteTargetOnlyDocs),
]

private func testBoard() -> NSPasteboard {
    NSPasteboard(name: NSPasteboard.Name("ready-room-tests-\(UUID().uuidString)"))
}

func testPasteboardAddsHTML() {
    let board = testBoard()
    board.clearContents()
    board.setString("# Head\n\n**bold**", forType: .string)
    guard let saved = BrowserPasteboard.addMarkdownHTML(to: board) else {
        check(false, "markdown wasn't converted")
        return
    }
    check(board.types?.contains(.html) == true, "types \(board.types ?? [])")
    check(board.string(forType: .html)?.contains("<h1>Head</h1>") == true,
          "html \(board.string(forType: .html) ?? "nil")")
    check(board.string(forType: .string) == "# Head\n\n**bold**", "plain text kept")
    BrowserPasteboard.restore(saved, on: board)
    check(board.string(forType: .string) == "# Head\n\n**bold**", "restored \(board.string(forType: .string) ?? "nil")")
    check(board.types?.contains(.html) != true, "html gone after restore")
}

func testPasteTargetOnlyDocs() {
    check(BrowserPasteTarget.allows(URL(string: "https://docs.google.com/document/d/abc/edit")), "docs")
    check(!BrowserPasteTarget.allows(URL(string: "https://mail.google.com/")), "other google site")
    check(!BrowserPasteTarget.allows(URL(string: "https://docs.google.com.example.com/")), "lookalike host")
    check(!BrowserPasteTarget.allows(URL(string: "http://docs.google.com/")), "not https")
    check(!BrowserPasteTarget.allows(nil), "no url")
}

func testPasteboardLeavesOthersAlone() {
    let board = testBoard()
    board.clearContents()
    board.setString("plain words", forType: .string)
    check(BrowserPasteboard.addMarkdownHTML(to: board) == nil, "plain text converted")
    check(board.string(forType: .string) == "plain words", "plain text changed")

    board.clearContents()
    board.setString("# already rich", forType: .string)
    board.setString("<h1>already rich</h1>", forType: .html)
    check(BrowserPasteboard.addMarkdownHTML(to: board) == nil, "existing html converted")
}
