import Foundation

let terminalKeysTests: [(String, () throws -> Void)] = [
    ("testReturn", testReturn),
    ("testBackspace", testBackspace),
    ("testTab", testTab),
    ("testShiftTab", testShiftTab),
    ("testShiftTabBacktabCharacter", testShiftTabBacktabCharacter),
    ("testEscape", testEscape),
    ("testArrowsNormal", testArrowsNormal),
    ("testArrowsApplication", testArrowsApplication),
    ("testHomeEnd", testHomeEnd),
    ("testHomeEndApplication", testHomeEndApplication),
    ("testSpecialKeys", testSpecialKeys),
    ("testCtrlLetter", testCtrlLetter),
    ("testCtrlLetterPreMapped", testCtrlLetterPreMapped),
    ("testCtrlSpace", testCtrlSpace),
    ("testPaste", testPaste),
    ("testBracketedPaste", testBracketedPaste),
    ("testSGRMouse", testSGRMouse),
    ("testWheelAccumulator", testWheelAccumulator),
]

func testReturn() {
    check(TerminalKeys.returnBytes == Data([0x0D]), "return")
}

func testBackspace() {
    check(TerminalKeys.backspaceBytes == Data([0x7F]), "backspace")
}

func testTab() {
    check(TerminalKeys.tabBytes == Data([0x09]), "tab")
}

func testShiftTab() {
    let data = TerminalKeys.bytes(for: TerminalKeyEvent(keyCode: 0x30, characters: "\t", modifierFlags: .shift))
    check(data == Data([0x1B, 0x5B, 0x5A]), "shift+tab sends CSI Z, got \(String(describing: data))")
}

func testShiftTabBacktabCharacter() {
    // AppKit delivers Shift+Tab as the backtab character even when it reports no shift flag.
    let data = TerminalKeys.bytes(for: TerminalKeyEvent(keyCode: 0x30, characters: "\u{19}", modifierFlags: []))
    check(data == Data([0x1B, 0x5B, 0x5A]), "backtab character sends CSI Z")
}

func testEscape() {
    check(TerminalKeys.escapeBytes == Data([0x1B]), "escape")
}

func testArrowsNormal() {
    check(arrow(.left) == Data([0x1B, 0x5B, 0x44]), "left normal")
    check(arrow(.right) == Data([0x1B, 0x5B, 0x43]), "right normal")
    check(arrow(.up) == Data([0x1B, 0x5B, 0x41]), "up normal")
    check(arrow(.down) == Data([0x1B, 0x5B, 0x42]), "down normal")
}

func testArrowsApplication() {
    check(arrow(.left, applicationCursor: true) == Data([0x1B, 0x4F, 0x44]), "left app")
    check(arrow(.right, applicationCursor: true) == Data([0x1B, 0x4F, 0x43]), "right app")
    check(arrow(.up, applicationCursor: true) == Data([0x1B, 0x4F, 0x41]), "up app")
    check(arrow(.down, applicationCursor: true) == Data([0x1B, 0x4F, 0x42]), "down app")
}

func testHomeEnd() {
    check(key(0x73) == Data([0x1B, 0x5B, 0x48]), "home")
    check(key(0x77) == Data([0x1B, 0x5B, 0x46]), "end")
}

func testHomeEndApplication() {
    check(key(0x73, applicationCursor: true) == Data([0x1B, 0x4F, 0x48]), "home app")
    check(key(0x77, applicationCursor: true) == Data([0x1B, 0x4F, 0x46]), "end app")
}

func testSpecialKeys() {
    check(key(0x74) == Data([0x1B, 0x5B, 0x35, 0x7E]), "page up")
    check(key(0x79) == Data([0x1B, 0x5B, 0x36, 0x7E]), "page down")
    check(key(0x75) == Data([0x1B, 0x5B, 0x33, 0x7E]), "forward delete")
    check(key(0x72) == Data([0x1B, 0x5B, 0x32, 0x7E]), "insert")
}

func testCtrlLetter() {
    check(control("a") == Data([0x01]), "ctrl+a")
    check(control("c") == Data([0x03]), "ctrl+c")
    check(control("z") == Data([0x1A]), "ctrl+z")
}

/// AppKit hands Ctrl+letter to keyDown as the control character itself, not as the letter with a flag.
func testCtrlLetterPreMapped() {
    check(control("\u{10}") == Data([0x10]), "ctrl+p")
    check(control("\u{03}") == Data([0x03]), "ctrl+c")
    check(control("\u{0E}") == Data([0x0E]), "ctrl+n")
    check(control("\u{00}") == Data([0x00]), "ctrl+space")
    check(control("\u{7F}") == Data([0x7F]), "ctrl+?")
}

func testCtrlSpace() {
    check(control(" ") == Data([0x00]), "ctrl+space")
}

func testPaste() {
    let data = TerminalKeys.pasteBytes("hello", bracketedPaste: false)
    check(data == Data("hello".utf8), "plain paste")
}

func testBracketedPaste() {
    let data = TerminalKeys.pasteBytes("hello", bracketedPaste: true)
    let expected = Data([0x1B, 0x5B, 0x32, 0x30, 0x30, 0x7E]) + Data("hello".utf8) + Data([0x1B, 0x5B, 0x32, 0x30, 0x31, 0x7E])
    check(data == expected, "bracketed paste")
}

func testSGRMouse() {
    check(TerminalKeys.sgrMouse(button: 64, col: 5, row: 3) == Data("\u{1B}[<64;5;3M".utf8), "wheel up")
    check(TerminalKeys.sgrMouse(button: 65, col: 1, row: 1) == Data("\u{1B}[<65;1;1M".utf8), "wheel down")
}

func testWheelAccumulator() {
    var accumulator = WheelAccumulator()
    check(accumulator.lines(delta: 8, step: 16) == 0, "half a cell accumulates")
    check(accumulator.lines(delta: 8, step: 16) == 1, "second half completes one line")
    check(accumulator.lines(delta: -16, step: 16) == -1, "reverse scroll crosses one line")
    accumulator.reset()
    check(accumulator.lines(delta: -8, step: 16) == 0, "reset drops the remainder")
}

private enum Arrow { case left, right, up, down }

private func arrow(_ arrow: Arrow, applicationCursor: Bool = false) -> Data {
    let code: UInt16
    switch arrow {
    case .left: code = 0x7B
    case .right: code = 0x7C
    case .up: code = 0x7E
    case .down: code = 0x7D
    }
    return key(code, applicationCursor: applicationCursor)
}

private func key(_ code: UInt16, applicationCursor: Bool = false) -> Data {
    return TerminalKeys.bytes(for: TerminalKeyEvent(keyCode: code, characters: "", modifierFlags: []),
                              applicationCursor: applicationCursor) ?? Data()
}

private func control(_ character: String) -> Data {
    return TerminalKeys.bytes(for: TerminalKeyEvent(keyCode: 0, characters: character, modifierFlags: .control)) ?? Data()
}
