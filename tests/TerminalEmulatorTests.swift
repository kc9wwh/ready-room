import Foundation

let terminalEmulatorTests: [(String, () throws -> Void)] = [
    ("testStartFailureThrows", testTerminalEmulatorStartFailureThrows),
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
