import AppKit
import CoreText
import SwiftUI

/// Shared ANSI 16-color + default foreground palette matching crisp modern dark terminals.
enum TerminalPalette {
    static let defaultForegroundRGBA: (CGFloat, CGFloat, CGFloat) = (0.90, 0.90, 0.90)

    static let ansi16RGB: [(CGFloat, CGFloat, CGFloat)] = [
        (0.114, 0.122, 0.129), // 0 black   #1D1F21
        (0.878, 0.424, 0.459), // 1 red     #E06C75
        (0.596, 0.765, 0.475), // 2 green   #98C379
        (0.898, 0.753, 0.482), // 3 yellow  #E5C07B
        (0.380, 0.686, 0.937), // 4 blue    #61AFEF
        (0.776, 0.471, 0.867), // 5 magenta #C678DD
        (0.337, 0.714, 0.761), // 6 cyan    #56B6C2
        (0.816, 0.816, 0.816), // 7 white   #D0D0D0
        (0.388, 0.427, 0.514), // 8 brightBlack   #636D83
        (1.000, 0.431, 0.431), // 9 brightRed     #FF6E6E
        (0.412, 1.000, 0.580), // 10 brightGreen  #69FF94
        (1.000, 1.000, 0.647), // 11 brightYellow #FFFFA5
        (0.478, 0.635, 0.969), // 12 brightBlue   #7AA2F7
        (1.000, 0.573, 0.875), // 13 brightMagenta #FF92DF
        (0.545, 0.914, 0.992), // 14 brightCyan   #8BE9FD
        (1.000, 1.000, 1.000), // 15 brightWhite  #FFFFFF
    ]

    static func rgb256(_ idx: Int) -> (CGFloat, CGFloat, CGFloat) {
        if idx < 16 { return ansi16RGB[idx] }
        if idx < 232 {
            let i = idx - 16
            let r = CGFloat((i / 36) * 40 + (i / 36 == 0 ? 0 : 55)) / 255
            let g = CGFloat(((i % 36) / 6) * 40 + ((i % 36) / 6 == 0 ? 0 : 55)) / 255
            let b = CGFloat((i % 6) * 40 + (i % 6 == 0 ? 0 : 55)) / 255
            return (r, g, b)
        }
        let gray = CGFloat(8 + (idx - 232) * 10) / 255
        return (gray, gray, gray)
    }

    static func nsColor(_ color: TerminalColor) -> NSColor? {
        switch color {
        case .default: return nil
        case .indexed16(let idx):
            let (r, g, b) = ansi16RGB[Int(idx) % ansi16RGB.count]
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
        case .indexed256(let idx):
            let (r, g, b) = rgb256(Int(idx))
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
        case .trueColor(let r, let g, let b):
            return NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        }
    }

    static var defaultForeground: NSColor {
        let (r, g, b) = defaultForegroundRGBA
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    /// Dark ink on a light pill, light ink on a dark one: inverse cells with no background of their own.
    static func ink(on color: NSColor) -> NSColor {
        guard let c = color.usingColorSpace(.sRGB) else { return .black }
        let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        return luminance > 0.55 ? .black : .white
    }
}

/// AppKit first-responder view that draws the terminal grid and forwards typed bytes to the session.
final class TerminalKeyView: NSView {
    var screen: TerminalScreen?
    var send: ((Data) -> Void)?
    var close: (() -> Void)?
    var newTab: (() -> Void)?
    var selectTab: ((Int) -> Void)?
    var cycleTab: ((Int) -> Void)?
    var bracketedPaste = false
    /// Draw over the glass underlay. Off: paint a dark backing so text stays readable.
    var overGlass = true

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.initialFirstResponder = self
        if window.isKeyWindow && window.firstResponder !== self {
            window.makeFirstResponder(self)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let keyEvent = TerminalKeyEvent(event) else {
            interpretKeyEvents([event])
            return
        }
        if handleViewportKey(event) { return }
        screen?.snapToBottom()
        if let data = TerminalKeys.bytes(for: keyEvent, applicationCursor: screen?.applicationCursor ?? false) {
            send?(data)
        }
    }

    /// PageUp/PageDown/Home/End browse local scrollback; a full-screen app gets the real keys instead.
    private func handleViewportKey(_ event: NSEvent) -> Bool {
        guard let screen, !screen.usingAlternateScreen else { return false }
        switch event.keyCode {
        case 0x74: screen.scrollViewport(by: screen.rows) // Page Up
        case 0x79: screen.scrollViewport(by: -screen.rows) // Page Down
        case 0x73: screen.snapToTop() // Home
        case 0x77: screen.snapToBottom() // End
        default: return false
        }
        setNeedsDisplay(bounds)
        return true
    }

    private var wheelAccumulator = WheelAccumulator()

    override func scrollWheel(with event: NSEvent) {
        guard let screen else { return }
        let cell = TerminalSession.cellSize(for: window?.backingScaleFactor ?? 2)
        let step = max(1, cell.height)
        // Precise trackpad deltas are points; a classic wheel reports line units.
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * step
        let lines = wheelAccumulator.lines(delta: delta, step: step)
        if event.phase == .ended || event.phase == .cancelled
            || event.momentumPhase == .ended || event.momentumPhase == .cancelled {
            wheelAccumulator.reset()
        }
        guard lines != 0 else { return }
        if screen.usingAlternateScreen {
            sendWheelToAlternateScreen(lines: lines, screen: screen, event: event)
        } else {
            screen.scrollViewport(by: lines)
            setNeedsDisplay(bounds)
        }
    }

    /// A full-screen TUI gets SGR wheel events when it asked for mouse input, else arrow keys.
    private func sendWheelToAlternateScreen(lines: Int, screen: TerminalScreen, event: NSEvent) {
        let up = lines > 0
        if screen.mouseReporting && screen.sgrMouseEncoding {
            let cell = TerminalSession.cellSize(for: window?.backingScaleFactor ?? 2)
            let point = convert(event.locationInWindow, from: nil)
            let col = max(1, min(screen.cols, Int(point.x / cell.width) + 1))
            // This view is not flipped, so y grows upward from the bottom row.
            let fromBottom = max(0, min(screen.rows - 1, Int(point.y / cell.height)))
            let row = screen.rows - fromBottom
            let button = up ? 64 : 65
            for _ in 0..<abs(lines) {
                send?(TerminalKeys.sgrMouse(button: button, col: col, row: row))
            }
        } else if let arrow = TerminalKeys.bytes(for: TerminalKeyEvent(keyCode: up ? 0x7E : 0x7D,
                                                                    characters: "", modifierFlags: []),
                                              applicationCursor: screen.applicationCursor) {
            for _ in 0..<abs(lines) {
                send?(arrow)
            }
        }
    }

    override func insertText(_ insertString: Any) {
        if let s = insertString as? String {
            screen?.snapToBottom()
            send?(Data(s.utf8))
        }
    }

    override func flagsChanged(with event: NSEvent) { /* ignore */ }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        guard event.modifierFlags.contains(.command) else { return false }
        switch event.keyCode {
        case 0x0D: // ⌘W: the current tab, not the whole pane
            close?()
            return true
        case 0x11: // ⌘T
            newTab?()
            return true
        case 0x21: // ⌘⇧[ previous tab
            guard event.modifierFlags.contains(.shift) else { return false }
            cycleTab?(-1)
            return true
        case 0x1E: // ⌘⇧] next tab
            guard event.modifierFlags.contains(.shift) else { return false }
            cycleTab?(1)
            return true
        default:
            break
        }
        // ⌘1-9: the nth tab from the left.
        if let characters = event.charactersIgnoringModifiers, let n = Int(characters), (1...9).contains(n) {
            selectTab?(n)
            return true
        }
        return false
    }

    /// Routed here by the Edit menu's ⌘V item.
    @objc func paste(_ sender: Any?) {
        sendPaste()
    }

    /// Routed here by the Edit menu's ⌘C item; an empty selection leaves the clipboard alone.
    @objc func copy(_ sender: Any?) {
        guard let screen, let selection = screen.selection else { return }
        let text = selection.selectedText(from: screen)
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Routed here by the Edit menu's ⌘A item: everything visible at the current viewport.
    @objc override func selectAll(_ sender: Any?) {
        guard let screen else { return }
        let start = screen.bufferLine(forVisibleRow: 0)
        screen.selection = TerminalSelection(anchor: TerminalSelection.Point(line: start, col: 0),
                                            head: TerminalSelection.Point(line: start + screen.rows - 1,
                                                                          col: screen.cols - 1))
        setNeedsDisplay(bounds)
    }

    private func sendPaste() {
        guard let string = NSPasteboard.general.string(forType: .string) else { return }
        send?(TerminalKeys.pasteBytes(string, bracketedPaste: bracketedPaste))
    }

    private var dragAnchor: TerminalSelection.Point?

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let screen else { return }
        let point = selectionPoint(for: event, screen: screen)
        switch event.clickCount {
        case 2:
            screen.selection = TerminalSelection.word(at: point, in: screen)
        case 3...:
            screen.selection = TerminalSelection.fullLine(point.line, cols: screen.cols)
        default:
            // A plain click clears; the selection appears only once the drag moves.
            dragAnchor = point
            screen.selection = nil
        }
        setNeedsDisplay(bounds)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let screen, let anchor = dragAnchor else { return }
        screen.selection = TerminalSelection(anchor: anchor, head: selectionPoint(for: event, screen: screen))
        setNeedsDisplay(bounds)
    }

    override func mouseUp(with event: NSEvent) {
        // Keep the selection visible so ⌘C can copy it.
        dragAnchor = nil
    }

    private func selectionPoint(for event: NSEvent, screen: TerminalScreen) -> TerminalSelection.Point {
        let cell = TerminalSession.cellSize(for: window?.backingScaleFactor ?? 2)
        return TerminalSelection.point(at: convert(event.locationInWindow, from: nil),
                                       boundsHeight: bounds.height, cellSize: cell, in: screen)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let screen, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        // Halo or shadow margins can expand dirtyRect beyond bounds; stay inside the viewport.
        context.clip(to: bounds)
        if overGlass {
            // Transparent over the glass underlay: clear instead of painting a background.
            context.clear(bounds)
        } else {
            // No glass: keep a dark backing so text stays readable.
            context.setFillColor(NSColor.black.cgColor)
            context.fill(bounds)
        }

        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        // Disable subpixel/dilation font smoothing so thin strokes stay crisp on glass or black.
        context.setAllowsFontSmoothing(false)
        context.setShouldSmoothFonts(false)
        context.setAllowsFontSubpixelPositioning(true)
        context.setShouldSubpixelPositionFonts(true)
        context.textMatrix = .identity

        let scale = window?.backingScaleFactor ?? 2
        let cell = TerminalSession.cellSize(for: scale)
        let ctBase = TerminalSession.font as CTFont
        let ascent = CTFontGetAscent(ctBase)
        let descent = CTFontGetDescent(ctBase)
        let baselineOffset = floor((descent + max(0, cell.height - (ascent + descent)) / 2) * scale) / scale

        // Pass 1: coalesce contiguous horizontal background runs per row so pills have zero subpixel seams
        // and glyphs in pass 2 can overhang cleanly without being clipped by adjacent cells.
        for row in 0..<screen.rows {
            var runStart: Int?
            var runColor: NSColor?
            func flushRun(endCol: Int) {
                guard let start = runStart, let color = runColor else { return }
                let first = TerminalGeometry.contentCellRect(row: row, col: start, cellSize: cell,
                                                             contentHeight: bounds.height, topDown: false)
                let rect = CGRect(x: first.minX, y: first.minY,
                                  width: CGFloat(endCol - start) * cell.width, height: cell.height)
                context.setFillColor(color.cgColor)
                context.fill(rect)
                runStart = nil
                runColor = nil
            }
            for col in 0..<screen.cols {
                let bg = screen.visibleCellAt(row: row, col: col).flatMap { resolvedColors(for: $0).bg }
                if bg == runColor { continue }
                flushRun(endCol: col)
                if let bg {
                    runStart = col
                    runColor = bg
                }
            }
            flushRun(endCol: screen.cols)
        }

        // Pass 1.5: translucent selection highlight, coalesced into horizontal runs per row.
        if let selection = screen.selection {
            let highlight = NSColor.selectedTextBackgroundColor.withAlphaComponent(0.45)
            for row in 0..<screen.rows {
                let line = screen.bufferLine(forVisibleRow: row)
                var runStart: Int?
                func flushSelection(endCol: Int) {
                    guard let start = runStart else { return }
                    let first = TerminalGeometry.contentCellRect(row: row, col: start, cellSize: cell,
                                                                 contentHeight: bounds.height, topDown: false)
                    context.setFillColor(highlight.cgColor)
                    context.fill(CGRect(x: first.minX, y: first.minY,
                                        width: CGFloat(endCol - start) * cell.width, height: cell.height))
                    runStart = nil
                }
                for col in 0..<screen.cols {
                    if selection.contains(line: line, col: col) {
                        if runStart == nil { runStart = col }
                    } else {
                        flushSelection(endCol: col)
                    }
                }
                flushSelection(endCol: screen.cols)
            }
        }

        // Pass 2: glyphs, built-in pixel-exact Powerline separators, and underlines.
        for row in 0..<screen.rows {
            for col in 0..<screen.cols {
                guard let cellData = screen.visibleCellAt(row: row, col: col) else { continue }
                let hasChar = !cellData.char.isEmpty && cellData.char != " "
                guard hasChar || cellData.underline else { continue }
                let rect = TerminalGeometry.contentCellRect(row: row, col: col, cellSize: cell,
                                                            contentHeight: bounds.height, topDown: false)
                let colors = resolvedColors(for: cellData)
                let fg = colors.fg
                if hasChar {
                    if !drawPowerline(cellData.char, in: rect, fg: fg, scale: scale, context: context) {
                        let font = TerminalSession.font(bold: cellData.bold, italic: cellData.italic)
                        let attrs = [
                            kCTFontAttributeName as NSAttributedString.Key: font,
                            kCTForegroundColorAttributeName as NSAttributedString.Key: fg.cgColor,
                        ] as CFDictionary
                        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, cellData.char as CFString, attrs)!
                        let line = CTLineCreateWithAttributedString(attrStr)
                        context.textPosition = CGPoint(x: rect.minX, y: rect.minY + baselineOffset)
                        if colors.bg == nil {
                            // Transparent cell over glass: a dark halo keeps the glyph crisp on a bright
                            // wallpaper. Solid ANSI fills and Powerline pills draw without it.
                            context.saveGState()
                            context.setShadow(offset: CGSize(width: 0, height: -1), blur: 2.5,
                                              color: NSColor.black.withAlphaComponent(0.85).cgColor)
                            CTLineDraw(line, context)
                            context.restoreGState()
                        } else {
                            CTLineDraw(line, context)
                        }
                    }
                }
                if cellData.underline {
                    let lineH = max(1 / scale, 1)
                    let y = rect.minY + max(1, descent * 0.45)
                    context.setFillColor(fg.cgColor)
                    context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: lineH))
                }
            }
        }

        // Pass 3: cursor block, hidden while the viewport is scrolled back into history.
        if screen.cursorVisible && screen.viewportOffset == 0 {
            let c = screen.cursor
            let rect = TerminalGeometry.contentCellRect(row: c.row, col: c.col, cellSize: cell,
                                                        contentHeight: bounds.height, topDown: false)
            context.setFillColor(TerminalPalette.defaultForeground.withAlphaComponent(0.55).cgColor)
            context.fill(rect)
        }
    }

    private func resolvedColors(for cellData: TerminalCell) -> (fg: NSColor, bg: NSColor?) {
        let baseFg = TerminalPalette.nsColor(cellData.foreground) ?? TerminalPalette.defaultForeground
        let baseBg = TerminalPalette.nsColor(cellData.background)
        var fg: NSColor
        let bg: NSColor?
        if cellData.inverse {
            // No background of its own: the pill is the foreground color, so pick ink that reads on it.
            fg = baseBg ?? TerminalPalette.ink(on: baseFg)
            bg = baseFg
        } else {
            fg = baseFg
            bg = baseBg
        }
        if cellData.dim {
            fg = fg.withAlphaComponent(0.6)
        }
        return (fg, bg)
    }

    /// Draws Powerline separators (`U+E0B0`..`U+E0B3`) with exact cell-filling geometry so pills join seamlessly.
    private func drawPowerline(_ char: String, in rect: CGRect, fg: NSColor, scale: CGFloat, context: CGContext) -> Bool {
        guard let scalar = char.unicodeScalars.first, char.unicodeScalars.count == 1 else { return false }
        switch scalar.value {
        case 0xE0B0: // Right-pointing solid triangle
            context.saveGState()
            context.setFillColor(fg.cgColor)
            context.beginPath()
            context.move(to: CGPoint(x: rect.minX, y: rect.minY))
            context.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            context.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            context.closePath()
            context.fillPath()
            context.restoreGState()
            return true
        case 0xE0B2: // Left-pointing solid triangle
            context.saveGState()
            context.setFillColor(fg.cgColor)
            context.beginPath()
            context.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            context.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            context.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            context.closePath()
            context.fillPath()
            context.restoreGState()
            return true
        case 0xE0B1: // Right-pointing thin chevron
            context.saveGState()
            context.setStrokeColor(fg.cgColor)
            context.setLineWidth(max(1, 2 / scale))
            context.beginPath()
            context.move(to: CGPoint(x: rect.minX + 0.5, y: rect.minY))
            context.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.midY))
            context.addLine(to: CGPoint(x: rect.minX + 0.5, y: rect.maxY))
            context.strokePath()
            context.restoreGState()
            return true
        case 0xE0B3: // Left-pointing thin chevron
            context.saveGState()
            context.setStrokeColor(fg.cgColor)
            context.setLineWidth(max(1, 2 / scale))
            context.beginPath()
            context.move(to: CGPoint(x: rect.maxX - 0.5, y: rect.minY))
            context.addLine(to: CGPoint(x: rect.minX + 0.5, y: rect.midY))
            context.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.maxY))
            context.strokePath()
            context.restoreGState()
            return true
        default:
            return false
        }
    }
}

/// Converts an `NSEvent` into the platform-agnostic `TerminalKeyEvent` used by `TerminalKeys`.
private extension TerminalKeyEvent {
    init?(_ event: NSEvent) {
        guard let chars = event.characters else { return nil }
        self.keyCode = event.keyCode
        self.characters = chars
        var flags: TerminalModifierFlags = []
        if event.modifierFlags.contains(.control) { flags.insert(.control) }
        if event.modifierFlags.contains(.option) { flags.insert(.option) }
        if event.modifierFlags.contains(.command) { flags.insert(.command) }
        if event.modifierFlags.contains(.shift) { flags.insert(.shift) }
        self.modifierFlags = flags
    }
}

/// SwiftUI bridge to the AppKit terminal view.
struct TerminalView: NSViewRepresentable {
    @ObservedObject var session: TerminalSession
    var bracketedPaste = false
    /// The terminal sits on the glass underlay; glass off keeps its own dark backing.
    var overGlass = true
    var onClose: (() -> Void)?
    var onNewTab: (() -> Void)?
    var onSelectTab: ((Int) -> Void)?
    var onCycleTab: ((Int) -> Void)?

    func makeNSView(context: Context) -> TerminalKeyView {
        let view = TerminalKeyView()
        view.screen = session.screen
        view.bracketedPaste = bracketedPaste
        view.overGlass = overGlass
        view.send = { [weak session] in session?.send($0) }
        view.close = onClose
        view.newTab = onNewTab
        view.selectTab = onSelectTab
        view.cycleTab = onCycleTab
        session.flyout?.setViewRef(view)
        return view
    }

    func updateNSView(_ nsView: TerminalKeyView, context: Context) {
        nsView.screen = session.screen
        nsView.bracketedPaste = bracketedPaste
        nsView.overGlass = overGlass
        nsView.close = onClose
        nsView.newTab = onNewTab
        nsView.selectTab = onSelectTab
        nsView.cycleTab = onCycleTab
        nsView.setNeedsDisplay(nsView.bounds)
    }
}
