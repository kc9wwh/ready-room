import AppKit

let browserPasteTests: [(String, () throws -> Void)] = [
    ("testPasteboardAddsHTML", testPasteboardAddsHTML),
    ("testPasteboardLeavesOthersAlone", testPasteboardLeavesOthersAlone),
    ("testPasteTargetOnlyDocs", testPasteTargetOnlyDocs),
    ("testPasteboardHTMLUsesFontSize", testPasteboardHTMLUsesFontSize),
    ("testPasteTargetFontSize", testPasteTargetFontSize),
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

/// WebKit stamps pasted blocks with its default font-size (medium, 12pt) unless the HTML sets one,
/// so the HTML carries the size at the Docs caret.
func testPasteboardHTMLUsesFontSize() {
    for (size, css) in [(8.0, "8pt"), (10.5, "10.5pt")] {
        let board = testBoard()
        board.clearContents()
        board.setString("- **bold** item", forType: .string)
        guard BrowserPasteboard.addMarkdownHTML(to: board, fontSize: size) != nil,
              let html = board.string(forType: .html) else {
            check(false, "markdown wasn't converted at \(size)")
            continue
        }
        check(html.hasPrefix("<div style=\"font-size:\(css)\">") && html.hasSuffix("</div>"), "wrapped \(html)")
    }
}

/// The Docs toolbar's font-size box, as the page script returns it.
func testPasteTargetFontSize() {
    check(BrowserPasteTarget.fontSize(from: "8") == 8, "whole")
    check(BrowserPasteTarget.fontSize(from: " 10.5 ") == 10.5, "fraction")
    check(BrowserPasteTarget.fontSize(from: "") == nil, "empty, e.g. mixed sizes selected")
    check(BrowserPasteTarget.fontSize(from: "abc") == nil, "not a number")
    check(BrowserPasteTarget.fontSize(from: "0") == nil, "zero")
    check(BrowserPasteTarget.fontSize(from: "900") == nil, "past Docs' 400 max")
    check(BrowserPasteTarget.fontSize(from: nil) == nil, "script failed")
    check(BrowserPasteTarget.fontSize(from: 8) == nil, "not a string")
}
