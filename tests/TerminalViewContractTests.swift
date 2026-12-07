import Foundation

let terminalViewContractTests: [(String, () throws -> Void)] = [
    ("testTerminalViewObservesSession", testTerminalViewObservesSession),
    ("testTerminalDrawingSharesNerdFont", testTerminalDrawingSharesNerdFont),
    ("testTerminalCellSizeSnapsToPixels", testTerminalCellSizeSnapsToPixels),
    ("testTerminalDrawingUsesPixelSnappedCells", testTerminalDrawingUsesPixelSnappedCells),
    ("testTerminalFrameUsesDebriefDesign", testTerminalFrameUsesDebriefDesign),
    ("testTerminalPanelInsetsMatchDebriefSections", testTerminalPanelInsetsMatchDebriefSections),
    ("testTerminalGridSizingMatchesSnappedCells", testTerminalGridSizingMatchesSnappedCells),
    ("testTuiButtonMinimizesWhileOpen", testTuiButtonMinimizesWhileOpen),
    ("testMinimizeKeepsTheSession", testMinimizeKeepsTheSession),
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
    check(session.contains("NSFont(name: \"0xProto Nerd Font Mono\", size: 12)"),
          "the font is 0xProto Nerd Font Mono Regular at size 12")
    check(session.contains("monospacedSystemFont(ofSize: 12"),
          "the fallback matches the chosen size")
    check(live.contains("let font = TerminalSession.font"), "live drawing uses the grid sizing font")
    check(offline.contains("let font = TerminalSession.font"), "offline drawing uses the grid sizing font")
}

/// A cell size off the pixel grid puts every colored background fill on a subpixel boundary,
/// which antialiases into a faint line between each letter of a prompt segment.
func testTerminalCellSizeSnapsToPixels() {
    // 0xProto Nerd Font Mono at 13pt measures 8.06 × 18.304 — fractional at every scale.
    let raw = CGSize(width: 8.06, height: 18.304)
    for scale in [CGFloat(1), 2, 3] {
        let cell = CGSize(width: TerminalMetrics.snapToPixels(raw.width, screenScale: scale),
                          height: TerminalMetrics.snapToPixels(raw.height, screenScale: scale))
        for (name, value, rawValue) in [("width", cell.width, raw.width), ("height", cell.height, raw.height)] {
            check((value * scale).truncatingRemainder(dividingBy: 1) == 0,
                  "cell \(name) \(value) lands on whole pixels at \(scale)x")
            check(value >= rawValue && value < rawValue + 1 / scale,
                  "cell \(name) \(value) is the nearest pixel step at or above the font's \(rawValue)")
        }
    }
}

func testTerminalDrawingUsesPixelSnappedCells() throws {
    let live = try String(contentsOfFile: "Sources/TerminalView.swift", encoding: .utf8)
    let offline = try String(contentsOfFile: "Sources/TerminalOfflineRenderer.swift", encoding: .utf8)
    check(live.contains("TerminalSession.cellSize(for:"), "live drawing asks the session for the snapped cell size")
    check(!live.contains("static func cellSize"), "live drawing keeps no private cell-size math")
    check(offline.contains("TerminalSession.cellSize(for:"), "offline drawing shares the snapped cell size")
}

/// The terminal panel is framed the way the debrief display is: RSection bars and rail, LCARS elbows, glass backdrop.
func testTerminalFrameUsesDebriefDesign() throws {
    let frame = try String(contentsOfFile: "Sources/TerminalFlyoutViews.swift", encoding: .utf8)
    check(frame.contains("RSection(theme:"), "the frame is built from the shared LCARS sections")
    check(frame.contains("LCARSMetrics.elbow"), "the glass is cut to the same 38pt elbows as the debrief")
    check(frame.contains("legacyRadius: 40"), "the non-glass backdrop matches the debrief card")
    check(frame.contains("cfg.railWidth"), "the rail follows the configured width, like the debrief rail")
    check(frame.contains("HIDE ✕"), "the close button is the debrief's bar cap")
    check(!frame.contains("private func topBar") && !frame.contains("private func bottomBar"),
          "no hand-rolled bars remain")
}

func testTerminalPanelInsetsMatchDebriefSections() {
    let insets = TerminalMetrics.contentInsets(rail: 64)
    check(insets.top == 30, "grid starts below the 20pt bar plus the section's 10pt content padding")
    check(insets.left == 4, "grid starts at the section's leading content padding")
    check(insets.bottom == 46, "grid ends above the 4pt section gap, the 36pt bottom section and its padding")
    check(insets.right == 64 + 14, "grid stops at the configured rail plus the section's trailing padding")
    check(TerminalMetrics.bottomSectionHeight == 36, "the bottom section is bar (20) plus padding (6 + 10)")
    check(TerminalMetrics.sectionSpacing == 4, "sections separate by the debrief's 4pt gap")
}

func testTerminalGridSizingMatchesSnappedCells() throws {
    let session = try String(contentsOfFile: "Sources/TerminalSession.swift", encoding: .utf8)
    check(session.contains("static func cellSize(for screenScale: CGFloat)"), "the session snaps the cell to the pixel grid")
    check(session.contains("TerminalMetrics.snapToPixels"), "snapping is shared with the pure metrics")
    check(session.contains("gridSize(for panelSize: CGSize, rail: CGFloat"),
          "grid sizing knows the configured rail")
    check(session.contains("TerminalMetrics.contentInsets(rail: rail)"),
          "grid sizing uses the section insets, so the text grid fits inside the frame")
}

private extension String {
    /// The source between two markers, exclusive of the second.
    func slice(from: String, to: String) -> String? {
        guard let start = range(of: from)?.lowerBound,
              let end = range(of: to, range: start..<endIndex)?.lowerBound else { return nil }
        return String(self[start..<end])
    }
}

/// Clicking the TUI button while the flyout is showing shrinks the panel back into the sidebar
/// instead of focusing it: the shell keeps running and the next tap continues the same session.
func testTuiButtonMinimizesWhileOpen() throws {
    let controller = try String(contentsOfFile: "Sources/CommsController.swift", encoding: .utf8)
    let openTerminal = controller.slice(from: "private func openTerminal()", to: "private func makeTerminalFlyout()")
    check(openTerminal != nil, "openTerminal exists")
    check(openTerminal?.contains("flyout.isOpen") == true,
          "a TUI tap first asks whether the flyout is showing")
    check(openTerminal?.contains("flyout.minimize()") == true,
          "a tap while showing shrinks the panel back into the sidebar")
}

func testMinimizeKeepsTheSession() throws {
    let flyout = try String(contentsOfFile: "Sources/TerminalFlyout.swift", encoding: .utf8)
    let minimize = flyout.slice(from: "func minimize()", to: "func close()")
    check(minimize != nil, "TerminalFlyoutWindow.minimize exists")
    check(minimize?.contains("session.close") == false, "minimizing never ends the session")
    check(minimize?.contains("window.close") == true, "minimizing plays the same shrink animation as closing")
    // The shell can exit while the panel is minimized; the owner must still learn, so the next tap starts fresh.
    let close = flyout.slice(from: "func close()", to: "func relayout(")
    check(close?.contains("onClose?()") == true, "close still notifies the owner when the window is already hidden")
    check(close?.contains("isOpen else") == true, "the hidden case is handled distinctly from the showing one")
}
