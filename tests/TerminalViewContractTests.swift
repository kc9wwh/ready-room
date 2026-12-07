import Foundation

let terminalViewContractTests: [(String, () throws -> Void)] = [
    ("testTerminalViewObservesSession", testTerminalViewObservesSession),
    ("testTerminalDrawingSharesNerdFont", testTerminalDrawingSharesNerdFont),
]

func testTerminalViewObservesSession() throws {
    let source = try String(contentsOfFile: "Sources/TerminalView.swift", encoding: .utf8)
    check(source.contains("@ObservedObject var session: TerminalSession"),
          "the representable must redraw when the PTY publishes new screen contents")
}

func testTerminalDrawingSharesNerdFont() throws {
    let session = try String(contentsOfFile: "Sources/TerminalSession.swift", encoding: .utf8)
    let live = try String(contentsOfFile: "Sources/TerminalView.swift", encoding: .utf8)
    let offline = try String(contentsOfFile: "Sources/TerminalOfflineRenderer.swift", encoding: .utf8)
    check(session.contains("0xProto Nerd Font Mono"), "prefer the installed monospace Nerd Font for prompt glyphs")
    check(live.contains("let font = TerminalSession.font"), "live drawing uses the grid sizing font")
    check(offline.contains("let font = TerminalSession.font"), "offline drawing uses the grid sizing font")
}
