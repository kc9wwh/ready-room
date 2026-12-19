import Foundation

let terminalViewContractTests: [(String, () throws -> Void)] = [
    ("testTerminalViewObservesSession", testTerminalViewObservesSession),
    ("testTerminalDrawingSharesNerdFont", testTerminalDrawingSharesNerdFont),
    ("testTerminalCellSizeSnapsToPixels", testTerminalCellSizeSnapsToPixels),
    ("testTerminalDrawingUsesPixelSnappedCells", testTerminalDrawingUsesPixelSnappedCells),
    ("testTerminalFrameUsesR2Shell", testTerminalFrameUsesR2Shell),
    ("testTerminalPanelInsetsClearTheFrame", testTerminalPanelInsetsClearTheFrame),
    ("testTerminalGridSizingMatchesSnappedCells", testTerminalGridSizingMatchesSnappedCells),
    ("testTerminalViewIsUnscaledAndCrisp", testTerminalViewIsUnscaledAndCrisp),
    ("testTerminalDrawsOnGlass", testTerminalDrawsOnGlass),
    ("testTerminalSessionUsesTypographicLineHeight", testTerminalSessionUsesTypographicLineHeight),
    ("testTerminalFocusTakesKeyWindowAndFirstResponder", testTerminalFocusTakesKeyWindowAndFirstResponder),
    ("testInstallScriptHandsOffInsideTUI", testInstallScriptHandsOffInsideTUI),
    ("testTuiButtonMinimizesWhileOpen", testTuiButtonMinimizesWhileOpen),
    ("testTerminalRailHasSessionTabs", testTerminalRailHasSessionTabs),
    ("testMinimizeKeepsTheSession", testMinimizeKeepsTheSession),
    ("testTerminalKeysAndPasteAreWired", testTerminalKeysAndPasteAreWired),
    ("testTerminalSelectionIsWired", testTerminalSelectionIsWired),
    ("testOpenConfigRunsAnEditorInTheTUI", testOpenConfigRunsAnEditorInTheTUI),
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

/// The terminal's views, split across files: the flyout root, its R2 frame and the session rail.
private func terminalFrameSource() throws -> String {
    try ["TerminalFlyoutViews", "TerminalFrameViews", "TerminalRailViews"]
        .map { try String(contentsOfFile: "Sources/\($0).swift", encoding: .utf8) }
        .joined(separator: "\n")
}

/// The terminal panel is an R2 frame on a 40 right rail: each elbow ONE mirrored path in one color, a CLOSE
/// cap, one unified Raised shadow, and darker glass behind the grid. No slabs, no xmarks, no InnerCorner.
func testTerminalFrameUsesR2Shell() throws {
    let frame = try terminalFrameSource()
    check(frame.contains("LElbowView(") && frame.contains("mirrored: true"), "elbows are LElbowView, mirrored right")
    check(!frame.contains("InnerCorner("), "no rail rect + bar rect + InnerCorner elbows")
    check(frame.contains("TerminalRailLayout.rail"), "the rail is the 40-pt flyout rail")
    check(frame.contains("LCARSSpec.outerElbow(rail: TerminalRailLayout.rail)"),
          "the glass is cut to the flyout rail's own elbows")
    check(frame.contains("legacyRadius: 40"), "the non-glass backdrop matches the other pop-outs")
    check(frame.contains("word: \"CLOSE\"") && !frame.contains("HIDE"), "the close cap is the word CLOSE")
    check(!frame.contains("xmark") && !frame.contains("✕"), "no xmark icons")
    check(frame.contains("compositingGroup().modifier(Raised())"), "shell pieces share one unified shadow")
    check(!frame.contains(".modifier(Halo())"), "no drop-shadow Halo on terminal text")
    check(!frame.contains("RSection(theme:"), "terminal uses its own LCARS shell")
    check(frame.contains(".padding(.leading, LCARSMetrics.capRadius)"),
          "black TUI and glass inset past the curved cap tips so caps extend cleanly")
    check(frame.contains("TerminalMetrics.gridShade"), "darker glass behind the grid keeps text readable")
}

func testTerminalPanelInsetsClearTheFrame() {
    let rail = TerminalRailLayout.rail
    check(rail == LCARSSpec.railFlyout, "the terminal is a flyout: 40 rail")
    let insets = TerminalMetrics.contentInsets(rail: rail)
    check(insets.top == LCARSSpec.bar + 12, "grid starts 12 below the top bar")
    check(insets.left == LCARSSpec.capRadius + 8, "grid starts past the cap curve plus 8pt padding")
    check(insets.bottom == LCARSSpec.bar + 14, "grid ends 14 above the bottom bar")
    check(insets.right == LCARSElbow.armEnd(rail: rail) + 18, "grid stops short of the elbows' arms")
}

func testTerminalGridSizingMatchesSnappedCells() throws {
    let session = try String(contentsOfFile: "Sources/TerminalSession.swift", encoding: .utf8)
    check(session.contains("static func cellSize(for screenScale: CGFloat)"), "the session snaps the cell to the pixel grid")
    check(session.contains("TerminalMetrics.snapToPixels"), "snapping is shared with the pure metrics")
    check(session.contains("gridSize(forViewport"), "grid sizing measures the unscaled viewport directly")
}

func testTerminalViewIsUnscaledAndCrisp() throws {
    let flyoutViews = try terminalFrameSource()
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
    let frame = try terminalFrameSource()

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

/// One TUI pane holds every shell tab. Clicking its pill while the pane shows shrinks it back into the
/// sidebar; the tabs keep running and the next tap continues them. Only closing a tab, its shell exiting,
/// CLOSE or shutdown ends one.
func testTuiButtonMinimizesWhileOpen() throws {
    let controller = try String(contentsOfFile: "Sources/CommsController.swift", encoding: .utf8)
    let openTerminal = controller.slice(from: "private func openTerminal(", to: "/// The pane is made once")
    check(openTerminal != nil, "openTerminal exists")
    check(openTerminal?.contains("terminalSessions.tap()") == true,
          "a pill tap first asks the pane's state")
    check(openTerminal?.contains("terminalFlyout?.minimize()") == true,
          "a tap while showing shrinks the panel back into the sidebar")
    check(openTerminal?.contains("terminalFlyout?.open(") == true,
          "a minimized pane reopens the same flyout")
    check(openTerminal?.contains("terminate") == false,
          "a pill tap never ends the tabs")
    check(controller.contains("private var terminalFlyout: TerminalFlyoutWindow?"),
          "one pane, not one flyout per tab")
}

/// Shell tabs are rail panels down the right rail, with a + for another shell. The
/// lowest panel takes the QUICK pill's color and receives the bridge. Bars read title · cwd and status · size.
func testTerminalRailHasSessionTabs() throws {
    let frame = try terminalFrameSource()
    check(!frame.contains("TerminalTabStrip(") && !frame.contains("TerminalTabPill("), "no tab strip over the grid")
    check(frame.contains("tabs.railItems"), "the rail lists the pane's tabs")
    check(frame.contains("tabs.activate(") && frame.contains("tabs.openTab()"),
          "a panel switches tabs and the + opens another shell")
    check(frame.contains("onNewTab: { tabs.openTab() }"), "⌘T is the same path as the +")
    check(frame.contains("tabs.close("), "a panel's menu closes its tab")
    check(frame.contains("onClose: { tabs.closePane() }"), "CLOSE asks the pane to close, not just the tabs")
    check(frame.contains("onClose: { tabs.closeActive() }"), "the terminal's close (⌘W) ends only the active tab")
    check(frame.contains("TerminalMetrics.quickRole"), "the lowest panel and the bridge share the QUICK pill's color")
    check(frame.contains("TerminalBarText.title(") && frame.contains("TerminalBarText.status(")
          && frame.contains("TerminalBarText.size("), "the bars read title · cwd and status · size")
}

func testMinimizeKeepsTheSession() throws {
    let flyout = try String(contentsOfFile: "Sources/TerminalFlyout.swift", encoding: .utf8)
    let minimize = flyout.slice(from: "func minimize()", to: "func close()")
    check(minimize != nil, "TerminalFlyoutWindow.minimize exists")
    check(minimize?.contains("tabs.closeAll") == false, "minimizing never ends the tabs")
    check(minimize?.contains("window.close") == true, "minimizing plays the same shrink animation as closing")
    check(minimize?.contains("pinned") == false, "minimizing keeps the pin for the restore")
    check(flyout.contains("window.floatsUnfocused = state.pinned"), "the pin controls floating above other apps")
    // The last shell can exit while the pane is minimized; the owner must still learn, so the next tap starts fresh.
    let close = flyout.slice(from: "func close()", to: "func relayout(")
    check(close?.contains("onClose?()") == true, "close still notifies the owner when the window is already hidden")
    check(close?.contains("isOpen else") == true, "the hidden case is handled distinctly from the showing one")
    check(close?.contains("tabs.closeAll()") == true, "CLOSE ends every tab")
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
    check(keyEquivalent?.contains("close?()") == true, "⌘W closes the active tab")
    check(keyEquivalent?.contains("newTab?()") == true, "⌘T opens a tab")
    check(keyEquivalent?.contains("selectTab?(") == true, "⌘1-9 select tabs")
    check(keyEquivalent?.contains("cycleTab?(") == true, "⌘⇧[ and ⌘⇧] cycle tabs")
}

/// "Open Config…" types an editor command into the built-in TUI: the first of nvim, vim, nano a
/// login shell finds, in its own tab. The TextEdit open survives only as the no-editor fallback.
func testOpenConfigRunsAnEditorInTheTUI() throws {
    let app = try String(contentsOfFile: "Sources/main.swift", encoding: .utf8)
    check(!app.contains("com.apple.TextEdit"), "the menu bar no longer opens config.json in TextEdit")
    let openConfig = app.slice(from: "@objc private func openConfig()", to: "@objc private func reload()")
    check(openConfig?.contains("comms.openConfigInTerminal()") == true,
          "the menu action hands off to the COMMS controller")

    let controller = try String(contentsOfFile: "Sources/CommsController.swift", encoding: .utf8)
    check(controller.contains("func openConfigInTerminal()"), "the controller opens the config in the TUI")
    check(controller.contains("ConfigEditor.firstPath(in: ConfigEditor.loginShellLookup())"),
          "the editor is the first of nvim, vim, nano a login shell finds, resolved once")
    check(controller.contains("revealTerminal(command:"), "the editor command is typed into the revealed pane")
    check(controller.contains("private func openConfigInTextEdit()") && controller.contains("com.apple.TextEdit"),
          "TextEdit stays only as the fallback when no editor is installed")

    let reveal = controller.slice(from: "private func revealTerminal(", to: "/// The pane is made once")
    check(reveal?.contains("tabs.openTab()") == true && reveal?.contains("TerminalRail.canOpen") == true,
          "a showing pane gets a fresh tab for the command while the rail has room")
    check(reveal?.contains("tabs.run(command)") == true, "the command runs in that tab")

    let tabsModel = try String(contentsOfFile: "Sources/TerminalTabsModel.swift", encoding: .utf8)
    let run = tabsModel.slice(from: "func run(_ command: String)", to: "/// Adds an already-prepared session")
    check(run?.contains("session.send(Data(") == true && run?.contains("\\n") == true,
          "a tab runs a line by typing it, newline included, into its PTY")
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
