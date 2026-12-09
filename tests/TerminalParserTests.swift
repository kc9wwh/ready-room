import Foundation

let terminalParserTests: [(String, () throws -> Void)] = [
    ("testHelloWorld", testParserHelloWorld),
    ("testClearScreen", testParserClearScreen),
    ("testCursorPosition", testParserCursorPosition),
    ("testRedText", testParserRedText),
    ("testSplitUTF8", testParserSplitUTF8),
    ("testSplitCSI", testParserSplitCSI),
    ("testSplitOSC", testParserSplitOSC),
    ("testOSCTitles", testParserOSCTitles),
    ("testOSCTitleSplitAndST", testParserOSCTitleSplitAndST),
    ("testOSC133ExitStatus", testParserOSC133ExitStatus),
    ("testScrollRegion", testParserScrollRegion),
    ("testAlternateScreen", testParserAlternateScreen),
    ("testCursorVisibility", testParserCursorVisibility),
    ("testApplicationCursor", testParserApplicationCursor),
    ("testBracketedPaste", testParserBracketedPaste),
    ("testDeviceAttributes", testParserDeviceAttributes),
    ("testDeviceAttributesResponseDoesNotLoop", testParserDeviceAttributesResponseDoesNotLoop),
    ("testCursorPositionReport", testParserCursorPositionReport),
    ("testUnknownSequenceDoesNotLeak", testParserUnknownSequenceDoesNotLeak),
    ("testLargePromptOutputIsNotQuadratic", testParserLargePromptOutputIsNotQuadratic),
    ("testParserReplaysRealTUIStream", testParserReplaysRealTUIStream),
    ("testParserSGRReverseAndStyles", testParserSGRReverseAndStyles),
    ("testParserConsumesCharsetDesignations", testParserConsumesCharsetDesignations),
    ("testParserPrivateCSIDoesNotTriggerSGR", testParserPrivateCSIDoesNotTriggerSGR),
    ("testParserHandlesREPAndVPAAndBCE", testParserHandlesREPAndVPAAndBCE),
    ("testParserTwoJKeepsScrollback", testParserTwoJKeepsScrollback),
    ("testParserThreeJClearsScrollback", testParserThreeJClearsScrollback),
    ("testParserScrollRepeat", testParserScrollRepeat),
    ("testParserMouseModes", testParserMouseModes),
]

private func parse(_ string: String) -> TerminalScreen {
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data(string.utf8))
    return screen
}

func testParserHelloWorld() {
    let screen = parse("hello\r\nworld")
    check(screen.cellAt(row: 0, col: 0)?.char == "h", "row0")
    check(screen.cellAt(row: 1, col: 0)?.char == "w", "row1")
}

func testParserClearScreen() {
    let screen = parse("hello\u{001B}[2Jx")
    check(screen.cellAt(row: 0, col: 0)?.char == "x", "only x remains")
    check(screen.cursor.row == 0 && screen.cursor.col == 1, "cursor after x")
}

func testParserCursorPosition() {
    let screen = parse("\u{001B}[3;5Hx")
    check(screen.cursor.row == 2 && screen.cursor.col == 5, "cursor \(screen.cursor)")
    check(screen.cellAt(row: 2, col: 4)?.char == "x", "x at 3,5")
}

func testParserRedText() {
    let screen = parse("\u{001B}[31mred")
    check(screen.cellAt(row: 0, col: 0)?.foreground == .indexed16(1), "red foreground")
}

func testParserSplitUTF8() {
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen)
    let bytes = Data("é".utf8)
    parser.feed(Data([bytes[0]]))
    parser.feed(Data([bytes[1]]))
    check(screen.cellAt(row: 0, col: 0)?.char == "é", "split utf-8")
}

func testParserSplitCSI() {
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("\u{001B}[".utf8))
    parser.feed(Data("2J".utf8))
    check(screen.cellAt(row: 0, col: 0)?.char.isEmpty != false, "clear applied")
}

func testParserSplitOSC() {
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("\u{001B}]0;".utf8))
    parser.feed(Data("title\u{0007}".utf8))
    parser.feed(Data("x".utf8))
    check(screen.cellAt(row: 0, col: 0)?.char == "x", "osc consumed")
}

/// OSC 0 and 2 name the window; the tab strip shows it. OSC 1 is icon-only and everything else is ignored.
func testParserOSCTitles() {
    let named = parse("\u{001B}]0;claude\u{0007}x")
    check(named.title == "claude", "OSC 0 sets the title: \(named.title)")
    check(named.cellAt(row: 0, col: 0)?.char == "x", "the payload is consumed")
    let titled = parse("\u{001B}]2;zsh\u{0007}")
    check(titled.title == "zsh", "OSC 2 sets the title: \(titled.title)")
    let iconOnly = parse("\u{001B}]1;icon\u{0007}y")
    check(iconOnly.title == "", "OSC 1 is icon-only and ignored: \(iconOnly.title)")
    let other = parse("\u{001B}]7;file:///tmp\u{0007}z")
    check(other.title == "", "other OSC commands don't rename the tab: \(other.title)")
    let noisy = parse("\u{001B}]2;  hi\u{0001} there  \u{0007}")
    check(noisy.title == "hi there", "control characters are stripped and the title trimmed: \(noisy.title)")
}

/// Shell integration's OSC 133;D reports the last command's exit, for the bottom bar. Other marks don't.
func testParserOSC133ExitStatus() {
    check(parse("x").lastExitStatus == nil, "no report, no status")
    let ok = parse("\u{001B}]133;D;0\u{0007}")
    check(ok.lastExitStatus == 0, "D;0 is a clean exit: \(String(describing: ok.lastExitStatus))")
    let failed = parse("\u{001B}]133;D;0\u{0007}\u{001B}]133;D;127\u{001B}\\")
    check(failed.lastExitStatus == 127, "the newest report wins, ST-terminated too")
    let marks = parse("\u{001B}]133;D;2\u{0007}\u{001B}]133;A\u{0007}\u{001B}]133;B\u{0007}")
    check(marks.lastExitStatus == 2, "prompt marks keep the last status")
    check(marks.title == "", "133 never renames the tab")
    let bare = parse("\u{001B}]133;D\u{0007}")
    check(bare.lastExitStatus == nil, "D without a code reports nothing")
}

func testParserOSCTitleSplitAndST() {
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("\u{001B}]2;josh@ho".utf8))
    parser.feed(Data("st: ~\u{001B}\\".utf8))
    check(screen.title == "josh@host: ~", "a split OSC title with an ST terminator lands whole: \(screen.title)")
}

func testParserScrollRegion() {
    let screen = parse("\u{001B}[2;5r\u{001B}[5;1Ha\n")
    check(screen.cellAt(row: 3, col: 0)?.char == "a", "scrolled within region")
}

func testParserAlternateScreen() {
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("main".utf8))
    parser.feed(Data("\u{001B}[?1049h".utf8))
    parser.feed(Data("alt".utf8))
    check(screen.cellAt(row: 0, col: 0)?.char == "a", "alt")
    parser.feed(Data("\u{001B}[?1049l".utf8))
    check(screen.cellAt(row: 0, col: 0)?.char == "m", "main restored")
}

func testParserCursorVisibility() {
    let screen = parse("\u{001B}[?25l")
    check(screen.cursorVisible == false, "hidden")
}

func testParserApplicationCursor() {
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("\u{001B}[?1h".utf8))
    parser.feed(Data("\u{001B}[?1l".utf8))
    check(screen.applicationCursor == false, "app cursor off")
}

func testParserBracketedPaste() {
    let screen = parse("\u{001B}[?2004h")
    check(screen.bracketedPaste == true, "bracketed paste on")
}

func testParserDeviceAttributes() {
    var response: Data?
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen) { data in response = data }
    parser.feed(Data("\u{001B}[c".utf8))
    let text = String(decoding: response ?? Data(), as: UTF8.self)
    check(text.contains("\u{001B}[?1;2c"), "device attributes response \(text)")
}

func testParserDeviceAttributesResponseDoesNotLoop() {
    var responses = [Data]()
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen) { data in responses.append(data) }
    parser.feed(Data("\u{001B}[?1;2c".utf8))
    check(responses.isEmpty, "a device attributes response must not trigger another response")
}

func testParserCursorPositionReport() {
    var response: Data?
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen) { data in response = data }
    parser.feed(Data("\u{001B}[6n".utf8))
    let text = String(decoding: response ?? Data(), as: UTF8.self)
    check(text.hasPrefix("\u{001B}[1;1R"), "cursor position response \(text)")
}

func testParserUnknownSequenceDoesNotLeak() {
    let screen = parse("\u{001B}[99z\u{001B}[?9999h\u{001B}]99;xx\u{0007}visible")
    check(screen.cellAt(row: 0, col: 0)?.char == "v", "unknown sequences consumed")
}

/// oh-my-posh and nvm write hundreds of KB of SGR/OSC/glyph output in one burst at startup.
/// The parser must not shift its whole buffer per token, which made startup take 20-30 seconds.
func testParserLargePromptOutputIsNotQuadratic() {
    let line = "\u{001B}]0;~/repos/ready-room — zsh\u{0007}\u{001B}[38;5;39m~/repos/ready-room \u{001B}[38;5;213m on \u{001B}[38;5;119m✗2 \u{001B}[38;5;75m❯ \u{001B}[0m\r\n"
    let payload = String(repeating: line, count: 8_000)
    let screen = TerminalScreen(cols: 80, rows: 24)
    let parser = TerminalParser(screen: screen)
    let start = Date()
    parser.feed(Data(payload.utf8))
    let elapsed = Date().timeIntervalSince(start)
    // A generous bound: shared CI runners are slow, and the quadratic parser this guards against took 20-30s.
    check(elapsed < 5.0, "\(payload.utf8.count) bytes of prompt output parsed in \(String(format: "%.2f", elapsed))s, expected under 5s")
}

/// Replays a captured OpenCode TUI frame (full absolute-position repaints, per-cell color gradients,
/// synchronized output, alt screen) through the parser in flush-sized chunks. A real TUI must land
/// intact on the screen: content rows where the app put them, no stacked frames, cursor at the composer.
func testParserReplaysRealTUIStream() throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: "tests/fixtures/opencode-frame.bin"))
    check(data.count > 7000, "fixture is the full first frame (\(data.count) bytes)")
    let screen = TerminalScreen(cols: 89, rows: 27)
    let parser = TerminalParser(screen: screen) { _ in }
    var i = 0
    while i < data.count {
        let n = min(4096, data.count - i)
        parser.feed(data.subdata(in: i..<(i + n)))
        i += n
    }
    func rowText(_ r: Int) -> String {
        (0..<89).compactMap { screen.cellAt(row: r, col: $0)?.char }.joined()
    }
    let status = rowText(0)
    check(status.contains("New session") && status.range(of: "New session", options: .backwards) == status.range(of: "New session"),
          "the status row shows one clean header, not stacked frames: \(status)")
    check(rowText(9).contains("█▀▀█"), "the logo row lands where the app painted it")
    check(rowText(15).contains("Ask anything"), "the composer row lands where the app painted it")
    check(rowText(19).contains("ctrl+p commands"), "the footer row lands where the app painted it")
    check(screen.cursor.row == 15 && screen.cursor.col == 10, "the cursor rests in the composer: \(screen.cursor)")
    check(screen.cellAt(row: 0, col: 0)?.underline == false, "OpenCode >4;1m must not underline top rows")
}

func testParserSGRReverseAndStyles() {
    let screen = parse("\u{001B}[1;2;3;4;7mA\u{001B}[22mB\u{001B}[23mC\u{001B}[24mD\u{001B}[27mE\u{001B}[0mF")
    let a = screen.cellAt(row: 0, col: 0)!
    check(a.bold && a.dim && a.italic && a.underline && a.inverse, "SGR 1;2;3;4;7 sets all styles: \(a.style)")
    let b = screen.cellAt(row: 0, col: 1)!
    check(!b.bold && !b.dim && b.italic && b.underline && b.inverse, "SGR 22 clears bold and dim: \(b.style)")
    let c = screen.cellAt(row: 0, col: 2)!
    check(!c.italic && c.underline && c.inverse, "SGR 23 clears italic: \(c.style)")
    let d = screen.cellAt(row: 0, col: 3)!
    check(!d.underline && d.inverse, "SGR 24 clears underline: \(d.style)")
    let e = screen.cellAt(row: 0, col: 4)!
    check(!e.inverse, "SGR 27 clears inverse: \(e.style)")
    let f = screen.cellAt(row: 0, col: 5)!
    check(f.style == TerminalStyle(), "SGR 0 resets all styles: \(f.style)")
}

func testParserConsumesCharsetDesignations() {
    let screen = TerminalScreen(cols: 40, rows: 5)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("\u{001B}(".utf8))
    parser.feed(Data("BHello\u{001B})0World".utf8))
    let text = (0..<10).compactMap { screen.cellAt(row: 0, col: $0)?.char }.joined()
    check(text == "HelloWorld", "charset designation leaked bytes: \(text)")
}

func testParserPrivateCSIDoesNotTriggerSGR() {
    let screen = parse("\u{001B}[>4;1m   \u{001B}[?2026$pX")
    for col in 0..<3 {
        let cell = screen.cellAt(row: 0, col: col)!
        check(!cell.underline && !cell.bold, "private CSI >4;1m leaked SGR at col \(col): \(cell.style)")
    }
    check(screen.cellAt(row: 0, col: 3)?.char == "X", "DECRQM with $ intermediate consumed cleanly")
}

func testParserHandlesREPAndVPAAndBCE() {
    let screen = parse("a\u{001B}[3b\u{001B}[4dX\u{001B}[44m\u{001B}[K\u{001B}[4:3mU\u{001B}[4:0mN")
    let rep = (0..<4).compactMap { screen.cellAt(row: 0, col: $0)?.char }.joined()
    check(rep == "aaaa", "CSI b repeats last scalar: \(rep)")
    check(screen.cellAt(row: 3, col: 4)?.char == "X", "CSI d moves row keeping column: \(screen.cursor)")
    check(screen.cellAt(row: 3, col: 5)?.background == .indexed16(4), "BCE fills erased cells with active background")
    let u = screen.cellAt(row: 3, col: 5)!
    let n = screen.cellAt(row: 3, col: 6)!
    check(u.underline && !n.underline && n.background == .indexed16(4),
          "colon SGR 4:3/4:0 toggles underline without resetting background: u=\(u.style) n=\(n.style)")
}

func testParserTwoJKeepsScrollback() {
    let screen = TerminalScreen(cols: 10, rows: 3)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("one\r\ntwo\r\nthree\r\nfour".utf8))
    check(screen.scrollbackCount == 1, "history exists")
    parser.feed(Data("\u{001B}[2J".utf8))
    check(screen.scrollbackCount == 1, "CSI 2J clears only the display")
}

func testParserThreeJClearsScrollback() {
    let screen = TerminalScreen(cols: 10, rows: 3)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("one\r\ntwo\r\nthree\r\nfour".utf8))
    parser.feed(Data("\u{001B}[3J".utf8))
    check(screen.scrollbackCount == 0, "CSI 3J clears the display and scrollback")
}

func testParserScrollRepeat() {
    let screen = TerminalScreen(cols: 10, rows: 3)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("a\r\nb\r\nc".utf8))
    parser.feed(Data("\u{001B}[2S".utf8))
    check(screen.cellAt(row: 0, col: 0)?.char == "c", "CSI 2S scrolls two lines")
    check(screen.cellAt(row: 1, col: 0)?.char.isEmpty != false, "row 1 is blank")
}

func testParserMouseModes() {
    let screen = TerminalScreen(cols: 10, rows: 3)
    let parser = TerminalParser(screen: screen)
    parser.feed(Data("\u{001B}[?1000h\u{001B}[?1006h".utf8))
    check(screen.mouseReporting && screen.sgrMouseEncoding, "mouse press + SGR on")
    parser.feed(Data("\u{001B}[?1000l".utf8))
    check(!screen.mouseReporting, "mouse reporting off")
    parser.feed(Data("\u{001B}[?1006l".utf8))
    check(!screen.sgrMouseEncoding, "SGR off")
}
