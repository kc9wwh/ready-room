import Foundation

let terminalEmulatorTests: [(String, () throws -> Void)] = [
    ("testStartFailureThrows", testTerminalEmulatorStartFailureThrows),
    ("testStartMatchesRequestedGrid", testTerminalEmulatorStartMatchesRequestedGrid),
]

func testTerminalEmulatorStartFailureThrows() {
    let emulator = TerminalEmulator(screen: TerminalScreen(cols: 80, rows: 24))
    do {
        try emulator.start(home: "/", cols: 80, rows: 24, argv: [])
        check(false, "an empty executable must report startup failure")
    } catch PTYError.noExecutable {
        check(true, "empty executable")
    } catch {
        check(false, "unexpected error: \(error)")
    }
    emulator.close()
}

/// The view draws the screen grid, and the shell wraps at the PTY grid. A caller may set the wanted
/// size while the session is stopped (the flyout does this before opening), so start must apply it:
/// a screen still at its 96×32 default draws rows the viewport cannot show, under the LCARS bar.
func testTerminalEmulatorStartMatchesRequestedGrid() {
    let screen = TerminalScreen(cols: 96, rows: 32)
    let emulator = TerminalEmulator(screen: screen)
    do {
        try emulator.start(home: "/", cols: 80, rows: 24, argv: ["/bin/cat"])
    } catch {
        check(false, "start failed: \(error)")
    }
    check(screen.cols == 80 && screen.rows == 24,
          "the drawing grid matches the shell's grid from the first prompt: \(screen.cols)×\(screen.rows)")
    emulator.close()
}
