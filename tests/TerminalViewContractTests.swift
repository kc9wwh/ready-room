import Foundation

let terminalViewContractTests: [(String, () throws -> Void)] = [
    ("testTerminalViewObservesSession", testTerminalViewObservesSession),
    ("testTerminalDrawingSharesNerdFont", testTerminalDrawingSharesNerdFont),
    ("testTerminalCellSizeSnapsToPixels", testTerminalCellSizeSnapsToPixels),
    ("testTerminalDrawingUsesPixelSnappedCells", testTerminalDrawingUsesPixelSnappedCells),
    ("testTerminalFrameUsesDebriefDesign", testTerminalFrameUsesDebriefDesign),
    ("testTerminalPanelInsetsMatchDebriefSections", testTerminalPanelInsetsMatchDebriefSections),
    ("testTerminalGridSizingMatchesSnappedCells", testTerminalGridSizingMatchesSnappedCells),
    ("testTerminalViewIsUnscaledAndCrisp", testTerminalViewIsUnscaledAndCrisp),
    ("testTerminalDrawsOnGlass", testTerminalDrawsOnGlass),
    ("testTerminalSessionUsesTypographicLineHeight", testTerminalSessionUsesTypographicLineHeight),
    ("testTerminalFocusTakesKeyWindowAndFirstResponder", testTerminalFocusTakesKeyWindowAndFirstResponder),
    ("testInstallScriptHandsOffInsideTUI", testInstallScriptHandsOffInsideTUI),
    ("testTuiButtonMinimizesWhileOpen", testTuiButtonMinimizesWhileOpen),
    ("testTerminalFrameNamesTheLauncher", testTerminalFrameNamesTheLauncher),
    ("testMinimizeKeepsTheSession", testMinimizeKeepsTheSession),
    ("testTerminalKeysAndPasteAreWired", testTerminalKeysAndPasteAreWired),
    ("testTerminalSelectionIsWired", testTerminalSelectionIsWired),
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
    check(session.contains("NSFont(name: \"0xProto Nerd Font Mono\", size: 13)"),
          "the font is 0xProto Nerd Font Mono Regular at 13pt, close to the 15pt COMMS log")
    check(session.contains("monospacedSystemFont(ofSize: 13"),
          "the fallback matches the chosen size")
    check(!session.contains("size: 12") && !session.contains("ofSize: 12"),
          "regular, bold, italic and fallback fonts all use the one size")
    check(live.contains("TerminalSession.font"), "live drawing uses the grid sizing font")
    check(offline.contains("TerminalSession.font"), "offline drawing uses the grid sizing font")
}

/// A cell size off the pixel grid puts every colored background fill on a subpixel boundary,
/// which antialiases into a faint line between each letter of a prompt segment.
func testTerminalCellSizeSnapsToPixels() {
    // 0xProto Nerd Font Mono at 13pt measures 8.06 × 15.60 — fractional at every scale.
    let raw = CGSize(width: 8.06, height: 15.60)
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

/// The terminal panel uses a clean LCARS shell like the other flyouts: unified Raised shadow, CLOSE ✕ cap,
/// sleek 20pt bottom bar without a bottom-left cap, and no solid slab behind the top bar or terminal content.
func testTerminalFrameUsesDebriefDesign() throws {
    let frame = try String(contentsOfFile: "Sources/TerminalFlyoutViews.swift", encoding: .utf8)
    check(frame.contains("LCARSMetrics.elbow"), "the glass is cut to the same 38pt elbows as the other right-rail panels")
    check(frame.contains("legacyRadius: 40"), "the non-glass backdrop matches the other pop-outs")
    check(frame.contains("cfg.railWidth"), "the rail follows the configured width")
    check(frame.contains("CLOSE ✕") && !frame.contains("HIDE ✕"), "the close cap is renamed CLOSE ✕")
    check(frame.contains("compositingGroup().modifier(Raised())"), "shell pieces share one unified shadow")
    check(!frame.contains("Color.clear.surface(t, logHex)"), "no solid slab behind the top bar and CLOSE cap")
    check(!frame.contains(".modifier(Halo())"), "no drop-shadow Halo on terminal text")
    check(!frame.contains("RSection(theme:"), "terminal uses its own clean LCARS shell without a bottom-left end cap")
    check(frame.contains(".padding(.leading, LCARSMetrics.capRadius)"),
          "black TUI and glass inset past the 10pt curved cap tips so caps extend cleanly")
}

func testTerminalPanelInsetsMatchDebriefSections() {
    let insets = TerminalMetrics.contentInsets(rail: 64)
    check(insets.top == 28, "grid starts below the 20pt top bar plus 8pt padding")
    check(insets.left == 18, "grid starts past the 10pt cap curve plus 8pt padding")
    check(insets.bottom == 28, "grid ends above the 20pt bottom bar plus 8pt padding")
    check(insets.right == 64 + 14, "grid stops at the configured rail plus 14pt trailing padding")
    check(TerminalMetrics.bottomRailHeight == 42, "bottom rail fits the 38pt elbow and 22pt inner corner")
    check(TerminalMetrics.sectionSpacing == 4, "rail segments separate by 4pt")
}

func testTerminalGridSizingMatchesSnappedCells() throws {
    let session = try String(contentsOfFile: "Sources/TerminalSession.swift", encoding: .utf8)
    check(session.contains("static func cellSize(for screenScale: CGFloat)"), "the session snaps the cell to the pixel grid")
    check(session.contains("TerminalMetrics.snapToPixels"), "snapping is shared with the pure metrics")
    check(session.contains("gridSize(forViewport"), "grid sizing measures the unscaled viewport directly")
}

func testTerminalViewIsUnscaledAndCrisp() throws {
    let flyoutViews = try String(contentsOfFile: "Sources/TerminalFlyoutViews.swift", encoding: .utf8)
    let live = try String(contentsOfFile: "Sources/TerminalView.swift", encoding: .utf8)
    check(flyoutViews.contains("TerminalGeometry.viewportRect("), "TerminalView is positioned in unscaled viewport coords")
    check(live.contains("override var isOpaque: Bool { false }"), "TerminalKeyView lets the glass underlay show through")
    check(live.contains("setShouldSmoothFonts(false)"), "CoreGraphics font smoothing is disabled so thin strokes stay crisp")
    check(live.contains("CTLineDraw"), "live terminal draws glyphs with CoreText")
    check(live.contains("0xE0B0"), "built-in Powerline triangles are drawn pixel-exact")
    check(live.contains("cellData.inverse") && live.contains("cellData.underline"), "live view renders inverse and underline")
}

/// The viewport is transparent over the glass underlay; only explicit ANSI backgrounds paint, and glyphs
/// on transparent cells get a dark halo so they stay crisp over a bright wallpaper.
func testTerminalDrawsOnGlass() throws {
    let live = try String(contentsOfFile: "Sources/TerminalView.swift", encoding: .utf8)
    let offline = try String(contentsOfFile: "Sources/TerminalOfflineRenderer.swift", encoding: .utf8)
    let frame = try String(contentsOfFile: "Sources/TerminalFlyoutViews.swift", encoding: .utf8)

    let viewport = live.slice(from: "if overGlass", to: "// Pass 1:")
    check(viewport?.contains("context.clear(bounds)") == true,
          "over glass the viewport clears to transparent instead of painting black")
    check(viewport?.contains("context.fill(bounds)") == true,
          "without glass a dark backing keeps terminal text readable")
    check(frame.contains("overGlass: model.cfg.glass.on"), "the viewport follows the glass setting")
    check(live.contains("context.setShadow("), "glyphs on transparent cells cast a dark halo")
    check(live.contains("TerminalPalette.ink(on:"), "inverse cells pick ink that contrasts with their pill")
    check(!offline.contains("ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))"),
          "offline renders match the transparent viewport instead of painting solid black")
    check(frame.contains("if !model.cfg.glass.on"),
          "the opaque backing is kept only when glass is off, so the terminal stays readable")
}

func testTerminalSessionUsesTypographicLineHeight() throws {
    let session = try String(contentsOfFile: "Sources/TerminalSession.swift", encoding: .utf8)
    check(session.contains("CTFontGetAscent") && session.contains("CTFontGetDescent"),
          "cell height uses typographic ascent + descent + leading")
    check(!session.contains("boundingRectForFont"), "cell height does not inflate to boundingRectForFont")
    check(session.contains("0xProtoNFM-Bold") && session.contains("0xProtoNFM-Italic"),
          "session provides bold and italic Nerd Font variants")
}

func testTerminalFocusTakesKeyWindowAndFirstResponder() throws {
    let flyout = try String(contentsOfFile: "Sources/TerminalFlyout.swift", encoding: .utf8)
    let sharedFlyout = try String(contentsOfFile: "Sources/Flyout.swift", encoding: .utf8)
    let terminalView = try String(contentsOfFile: "Sources/TerminalView.swift", encoding: .utf8)
    check(sharedFlyout.contains("makeKeyAndOrderFront"), "FlyoutWindow.takeFocus makes the panel key and orders it front")
    check(sharedFlyout.contains("var onBecomeKey: (() -> Void)?") && sharedFlyout.contains("onBecomeKey?()"),
          "FlyoutWindow notifies its owner when the panel becomes key")
    let focusBody = flyout.slice(from: "func focus()", to: "func minimize()")
    check(focusBody?.contains("window.takeFocus()") == true && focusBody?.contains("makeFirstResponder") == true,
          "TerminalFlyoutWindow.focus takes key-window focus and sets first responder")
    check(focusBody?.contains("firstTerminalView(in:") == true && focusBody?.contains("initialFirstResponder") == true,
          "TerminalFlyoutWindow walks contentView to resolve TerminalKeyView and sets initialFirstResponder")
    check(flyout.contains("window.onBecomeKey"),
          "TerminalFlyoutWindow wires window.onBecomeKey to restore terminal focus")
    let openBody = flyout.slice(from: "func open(", to: "func focus()")
    check(openBody?.contains("DispatchQueue.main.async") == true && openBody?.contains("self.focus()") == true,
          "open schedules immediate focus after sidebar mouse tracking finishes")
    let setViewRef = flyout.range(of: "func setViewRef(").map { String(flyout[$0.lowerBound...]) }
    check(setViewRef?.contains("shown") == true && setViewRef?.contains("focus()") == true,
          "mounting TerminalKeyView focuses it immediately when the flyout is open")
    check(terminalView.contains("func viewDidMoveToWindow()") && terminalView.contains("initialFirstResponder = self"),
          "TerminalKeyView sets initialFirstResponder and takes focus when attached to a key window")
}

func testInstallScriptHandsOffInsideTUI() throws {
    let script = try String(contentsOfFile: "install.sh", encoding: .utf8)
    check(script.contains("--finish-install"), "install.sh supports --finish-install handoff")
    check(script.contains("READY_ROOM_TUI") && script.contains("ReadyRoom"),
          "install.sh detects when it runs inside Ready Room's TUI")
    check(script.contains("$LABEL.installer"),
          "install.sh launches a detached one-shot launchd job before booting out Ready Room")
}

private extension String {
    /// The source between two markers, exclusive of the second.
    func slice(from: String, to: String) -> String? {
        guard let start = range(of: from)?.lowerBound,
              let end = range(of: to, range: start..<endIndex)?.lowerBound else { return nil }
        return String(self[start..<end])
    }
}

/// Each QUICK launcher keeps its own terminal. Clicking a pill while its flyout shows shrinks the panel back
/// into the sidebar; the session keeps running and the next tap continues it. Switching launchers only
/// minimizes the old one: nothing but CLOSE ✕, ⌘W, exit or shutdown ends a session.
func testTuiButtonMinimizesWhileOpen() throws {
    let controller = try String(contentsOfFile: "Sources/CommsController.swift", encoding: .utf8)
    let openTerminal = controller.slice(from: "private func openTerminal(", to: "/// Each launcher's flyout")
    check(openTerminal != nil, "openTerminal exists")
    check(openTerminal?.contains("terminalSessions.tap") == true,
          "a pill tap first asks that launcher's own session state")
    check(openTerminal?.contains("terminalFlyouts[kind]?.minimize()") == true,
          "a tap while showing shrinks the panel back into the sidebar")
    check(openTerminal?.contains("terminalFlyouts[kind]?.open(") == true,
          "a minimized session reopens the same flyout")
    check(openTerminal?.contains("terminate") == false,
          "switching launchers never ends the old session")
    check(controller.contains("private var terminalFlyouts: [QuickTerminalKind: TerminalFlyoutWindow]"),
          "one independent flyout per launcher")
}

/// The terminal frame is parameterized by the launcher: its title in the top bar and its code on the rail.
func testTerminalFrameNamesTheLauncher() throws {
    let frame = try String(contentsOfFile: "Sources/TerminalFlyoutViews.swift", encoding: .utf8)
    check(frame.contains("var title = \"TERMINAL\"") && frame.contains("var railCode = \"ZSH\""),
          "the frame defaults to the plain terminal")
    check(frame.contains("Text(title)") && frame.contains("Text(railCode)"),
          "the top bar and rail draw the launcher's own labels")
    check(frame.contains("title: kind.title, railCode: kind.railCode"),
          "the flyout passes its launcher through")
}

func testMinimizeKeepsTheSession() throws {
    let flyout = try String(contentsOfFile: "Sources/TerminalFlyout.swift", encoding: .utf8)
    let minimize = flyout.slice(from: "func minimize()", to: "func close()")
    check(minimize != nil, "TerminalFlyoutWindow.minimize exists")
    check(minimize?.contains("session.close") == false, "minimizing never ends the session")
    check(minimize?.contains("window.close") == true, "minimizing plays the same shrink animation as closing")
    check(minimize?.contains("pinned") == false, "minimizing keeps the pin for the restore")
    check(flyout.contains("window.floatsUnfocused = state.pinned"), "the pin controls floating above other apps")
    // The shell can exit while the panel is minimized; the owner must still learn, so the next tap starts fresh.
    let close = flyout.slice(from: "func close()", to: "func relayout(")
    check(close?.contains("onClose?()") == true, "close still notifies the owner when the window is already hidden")
    check(close?.contains("isOpen else") == true, "the hidden case is handled distinctly from the showing one")
}

/// The view is outside tests/run.sh, so assert the wiring that makes keys, wheel and paste work.
func testTerminalKeysAndPasteAreWired() throws {
    let live = try String(contentsOfFile: "Sources/TerminalView.swift", encoding: .utf8)
    check(live.contains("override func scrollWheel(with event: NSEvent)"),
          "the terminal view handles the scroll wheel")
    check(live.contains("WheelAccumulator"), "fractional deltas accumulate into whole lines")
    check(live.contains("TerminalKeys.bytes(for: keyEvent, applicationCursor: screen?.applicationCursor ?? false)"),
          "key mapping follows the screen's DECCKM state")
    check(live.contains("@objc func paste(_ sender: Any?)"), "⌘V reaches the view through the Edit menu")
    let keyEquivalent = live.slice(from: "override func performKeyEquivalent", to: "/// Routed here")
    check(keyEquivalent?.contains("sendPaste()") == false, "⌘V is left to the menu's paste: action")
}

/// Selection and copy live in the view, outside tests/run.sh, so assert the wiring.
func testTerminalSelectionIsWired() throws {
    let live = try String(contentsOfFile: "Sources/TerminalView.swift", encoding: .utf8)
    check(live.contains("override func mouseDown(with event: NSEvent)")
          && live.contains("override func mouseDragged(with event: NSEvent)"), "mouse selection handlers exist")
    check(live.contains("TerminalSelection.word(at:") && live.contains("TerminalSelection.fullLine("),
          "double and triple click select word and line")
    check(live.contains("@objc func copy(_ sender: Any?)") && live.contains("func selectAll(_ sender: Any?)"),
          "copy and select all reach the view through the Edit menu")
    check(live.contains("NSPasteboard.general.clearContents()"), "copy writes the pasteboard")
    let keyEquivalent = live.slice(from: "override func performKeyEquivalent", to: "/// Routed here")
    check(keyEquivalent?.contains("0x08") == false, "⌘C is no longer swallowed")
}
