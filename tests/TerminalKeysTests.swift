import Foundation

let terminalKeysTests: [(String, () throws -> Void)] = [
    ("testReturn", testReturn),
    ("testBackspace", testBackspace),
    ("testTab", testTab),
    ("testEscape", testEscape),
    ("testArrowsNormal", testArrowsNormal),
    ("testArrowsApplication", testArrowsApplication),
    ("testCtrlLetter", testCtrlLetter),
    ("testCtrlSpace", testCtrlSpace),
    ("testPaste", testPaste),
    ("testBracketedPaste", testBracketedPaste),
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

func testEscape() {
    check(TerminalKeys.escapeBytes == Data([0x1B]), "escape")
}

func testArrowsNormal() {
    TerminalKeys.applicationCursor = false
    check(arrow(.left) == Data([0x1B, 0x5B, 0x44]), "left normal")
    check(arrow(.right) == Data([0x1B, 0x5B, 0x43]), "right normal")
    check(arrow(.up) == Data([0x1B, 0x5B, 0x41]), "up normal")
    check(arrow(.down) == Data([0x1B, 0x5B, 0x42]), "down normal")
}

func testArrowsApplication() {
    TerminalKeys.applicationCursor = true
    check(arrow(.left) == Data([0x1B, 0x4F, 0x44]), "left app")
    check(arrow(.right) == Data([0x1B, 0x4F, 0x43]), "right app")
    check(arrow(.up) == Data([0x1B, 0x4F, 0x41]), "up app")
    check(arrow(.down) == Data([0x1B, 0x4F, 0x42]), "down app")
    TerminalKeys.applicationCursor = false
}

func testCtrlLetter() {
    check(control("a") == Data([0x01]), "ctrl+a")
    check(control("c") == Data([0x03]), "ctrl+c")
    check(control("z") == Data([0x1A]), "ctrl+z")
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

private enum Arrow { case left, right, up, down }

private func arrow(_ arrow: Arrow) -> Data {
    let code: UInt16
    switch arrow {
    case .left: code = 0x7B
    case .right: code = 0x7C
    case .up: code = 0x7D
    case .down: code = 0x7E
    }
    return TerminalKeys.bytes(for: TerminalKeyEvent(keyCode: code, characters: "", modifierFlags: [])) ?? Data()
}

private func control(_ character: String) -> Data {
    return TerminalKeys.bytes(for: TerminalKeyEvent(keyCode: 0, characters: character, modifierFlags: .control)) ?? Data()
}
