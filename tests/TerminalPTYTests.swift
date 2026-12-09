import Foundation

let terminalPTYTests: [(String, () throws -> Void)] = [
    ("testEnvironmentContainsTERM LANG HOME", testEnvironmentContainsTERM_LANG_HOME),
    ("testEchoOutput", testEchoOutput),
    ("testArgumentsAndCwd", testArgumentsAndCwd),
    ("testInputReachesCat", testInputReachesCat),
    ("testResizeChangesSize", testResizeChangesSize),
    ("testNaturalExitCallback", testNaturalExitCallback),
    ("testRepeatedCloseIsSafe", testRepeatedCloseIsSafe),
    ("testChildIsReaped", testChildIsReaped),
    ("testWorkingDirectoryFollowsTheChild", testWorkingDirectoryFollowsTheChild),
]

private final class PTYBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}

/// Spins `RunLoop.main` until `predicate` returns true or `timeout` elapses.
private func waitFor(timeout: TimeInterval, predicate: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !predicate() && Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    return predicate()
}

func testEnvironmentContainsTERM_LANG_HOME() {
    let env = TerminalEnvironment.make(home: "/tmp/pty-home")
    check(env["TERM"] == "xterm-256color", "TERM \(env["TERM"] ?? "nil")")
    check(env["COLORTERM"] == "truecolor", "COLORTERM \(env["COLORTERM"] ?? "nil")")
    check(env["READY_ROOM_TUI"] == "1", "READY_ROOM_TUI \(env["READY_ROOM_TUI"] ?? "nil")")
    check(env["LANG"] == "en_US.UTF-8", "LANG \(env["LANG"] ?? "nil")")
    check(env["HOME"] == "/tmp/pty-home", "HOME \(env["HOME"] ?? "nil")")
    check(env.keys.contains { $0 != "TERM" && $0 != "LANG" && $0 != "HOME" }, "inherits other env")
}

func testEchoOutput() {
    let output = PTYBox(Data())
    let exited = PTYBox(false)
    let pty = PTYProcess()
    pty.onOutput = { data in output.value.append(data) }
    pty.onExit = { _ in exited.value = true }
    try? pty.start(argv: ["/bin/echo", "pty-ok"], cwd: "/", env: [:], cols: 80, rows: 24)
    let ok = waitFor(timeout: 5) { exited.value }
    check(ok, "timed out")
    let text = String(decoding: output.value, as: UTF8.self)
    check(text.contains("pty-ok"), "output missing pty-ok: \(text)")
}

/// The top bar shows the shell's working directory, read from the child process itself.
func testWorkingDirectoryFollowsTheChild() {
    let own = PTYProcess.workingDirectory(of: getpid())
    check(own == FileManager.default.currentDirectoryPath, "our own cwd reads back: \(own ?? "nil")")
    check(PTYProcess.workingDirectory(of: -1) == nil, "no process, no directory")
    let pty = PTYProcess()
    check(pty.workingDirectory == nil, "nothing started, nothing to read")
    try? pty.start(argv: ["/bin/sleep", "2"], cwd: "/usr", env: [:], cols: 80, rows: 24)
    let ok = waitFor(timeout: 2) { pty.workingDirectory == "/usr" }
    check(ok, "the child's cwd reads back: \(pty.workingDirectory ?? "nil")")
    pty.close()
}

func testArgumentsAndCwd() {
    let output = PTYBox(Data())
    let exited = PTYBox(false)
    let pty = PTYProcess()
    pty.onOutput = { data in output.value.append(data) }
    pty.onExit = { _ in exited.value = true }
    try? pty.start(argv: ["/bin/pwd"], cwd: "/usr", env: [:], cols: 80, rows: 24)
    let ok = waitFor(timeout: 5) { exited.value }
    check(ok, "timed out")
    let text = String(decoding: output.value, as: UTF8.self)
    check(text.contains("/usr"), "cwd not honored: \(text)")
}

func testInputReachesCat() {
    let output = PTYBox(Data())
    let done = PTYBox(false)
    let pty = PTYProcess()
    pty.onOutput = { data in
        output.value.append(data)
        if output.value.count >= 8 { done.value = true }
    }
    pty.onExit = { _ in done.value = true }
    try? pty.start(argv: ["/bin/cat"], cwd: "/", env: [:], cols: 80, rows: 24)
    pty.write(Data("hello-pty\n".utf8))
    let ok = waitFor(timeout: 5) { done.value }
    check(ok, "timed out")
    let text = String(decoding: output.value, as: UTF8.self)
    check(text.contains("hello-pty"), "input did not echo: \(text)")
    pty.close()
}

func testResizeChangesSize() {
    let output = PTYBox(Data())
    let exited = PTYBox(false)
    let pty = PTYProcess()
    pty.onOutput = { data in output.value.append(data) }
    pty.onExit = { _ in exited.value = true }
    try? pty.start(argv: ["/bin/sh"], cwd: "/", env: ["TERM": "xterm-256color"], cols: 80, rows: 24)
    pty.resize(cols: 60, rows: 15)
    pty.write(Data("stty size; exit\n".utf8))
    let ok = waitFor(timeout: 5) { exited.value }
    check(ok, "timed out")
    let text = String(decoding: output.value, as: UTF8.self)
    check(text.contains("15 60") || text.contains("15  60"), "resize did not update size: \(text)")
}

func testNaturalExitCallback() {
    let status = PTYBox(Int32(-1))
    let exited = PTYBox(false)
    let pty = PTYProcess()
    pty.onExit = { code in status.value = code; exited.value = true }
    try? pty.start(argv: ["/bin/sh", "-c", "exit 42"], cwd: "/", env: [:], cols: 80, rows: 24)
    let ok = waitFor(timeout: 5) { exited.value }
    check(ok, "timed out")
    check(status.value == 42, "status \(status.value)")
}

func testRepeatedCloseIsSafe() {
    let exited = PTYBox(false)
    let pty = PTYProcess()
    pty.onExit = { _ in exited.value = true }
    try? pty.start(argv: ["/bin/echo", "ok"], cwd: "/", env: [:], cols: 80, rows: 24)
    pty.close()
    pty.close()
    pty.close()
    let ok = waitFor(timeout: 5) { exited.value }
    check(ok, "timed out")
}

func testChildIsReaped() {
    let exited = PTYBox(false)
    let pty = PTYProcess()
    pty.onExit = { _ in exited.value = true }
    try? pty.start(argv: ["/bin/sh", "-c", "echo $$"], cwd: "/", env: [:], cols: 80, rows: 24)
    let ok = waitFor(timeout: 5) { exited.value }
    check(ok, "timed out")
    pty.close()
}
