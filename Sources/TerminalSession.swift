import AppKit
import CoreText
import Foundation

/// Owns the PTY/emulator pair for one terminal session and exposes a screen the view can draw.
@MainActor
final class TerminalSession: ObservableObject {
    private let emulator: TerminalEmulator
    private var state = TerminalSessionState()
    private var pendingCols: UInt16 = 96
    private var pendingRows: UInt16 = 32

    var onClose: (() -> Void)?
    var onFocusRequest: (() -> Void)?
    weak var flyout: TerminalFlyoutWindow?
    /// What this tab runs, and so its rail panel and bar labels.
    let launcher: TerminalLauncher
    /// The child's working directory, for the top bar. Renders may set it; the live one reads the process.
    var cwd: String?

    var isRunning: Bool { state.isRunning }

    init(launcher: TerminalLauncher = .zsh) {
        self.launcher = launcher
        let screen = TerminalScreen(cols: 96, rows: 32)
        screen.setCursorVisible(true)
        let emulator = TerminalEmulator(screen: screen)
        self.emulator = emulator
        // The bars read the screen's title and exit status directly; this publish redraws them.
        emulator.onScreenUpdate = { [weak self] in
            guard let self else { return }
            // Output follows every `cd`'s prompt redraw, so reading the cwd here keeps the top bar current.
            if let dir = self.emulator.workingDirectory, dir != self.cwd { self.cwd = dir }
            self.objectWillChange.send()
        }
        emulator.setOnClose { [weak self] in
            guard let self, self.state.close() else { return }
            self.onClose?()
        }
    }

    var screen: TerminalScreen { emulator.screen }

    static let font = NSFont(name: "0xProto Nerd Font Mono", size: 13)
        ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    static let boldFont = NSFont(name: "0xProtoNFM-Bold", size: 13)
        ?? NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
    static let italicFont = NSFont(name: "0xProtoNFM-Italic", size: 13)
        ?? NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
    static let boldItalicFont = NSFontManager.shared.convert(boldFont, toHaveTrait: .italicFontMask)

    static func font(bold: Bool, italic: Bool) -> NSFont {
        switch (bold, italic) {
        case (true, true): return boldItalicFont
        case (true, false): return boldFont
        case (false, true): return italicFont
        case (false, false): return font
        }
    }

    /// The font's typographic cell, before pixel-grid snapping. Uses `ascent + descent + leading`
    /// so tall Nerd Font ornament glyphs don't inflate the row height.
    static func rawCellSize() -> CGSize {
        let ct = font as CTFont
        let m = ("M" as NSString).size(withAttributes: [.font: font])
        let lineHeight = CTFontGetAscent(ct) + CTFontGetDescent(ct) + CTFontGetLeading(ct)
        return CGSize(width: m.width, height: max(lineHeight, m.height))
    }

    /// The cell size snapped up to the nearest whole pixel at the display's backing scale. A cell off the
    /// pixel grid puts every colored background fill on a subpixel boundary, which antialiases into a
    /// faint line between each letter of a prompt segment.
    static func cellSize(for screenScale: CGFloat) -> CGSize {
        let raw = rawCellSize()
        return CGSize(width: max(1, TerminalMetrics.snapToPixels(raw.width, screenScale: screenScale)),
                      height: max(1, TerminalMetrics.snapToPixels(raw.height, screenScale: screenScale)))
    }

    /// Compute grid size for an unscaled viewport size in display points.
    static func gridSize(forViewport size: CGSize, screenScale: CGFloat = 2) -> (cols: UInt16, rows: UInt16) {
        let cell = cellSize(for: screenScale)
        let cols = max(1, Int(size.width / cell.width))
        let rows = max(1, Int(size.height / cell.height))
        return (UInt16(min(cols, 999)), UInt16(min(rows, 999)))
    }

    /// Compute grid size for the usable content area inside the LCARS frame.
    static func gridSize(for panelSize: CGSize, rail: CGFloat, screenScale: CGFloat = 2) -> (cols: UInt16, rows: UInt16) {
        let insets = TerminalMetrics.contentInsets(rail: rail)
        let content = CGSize(width: max(0, panelSize.width - insets.left - insets.right),
                             height: max(0, panelSize.height - insets.top - insets.bottom))
        return gridSize(forViewport: content, screenScale: screenScale)
    }

    /// Starts the launcher's program, or `argv` when given.
    func start(home: String, argv: [String]? = nil) {
        guard state.start() else { return }
        do {
            try emulator.start(home: home, cols: pendingCols, rows: pendingRows, argv: argv ?? launcher.argv)
            cwd = home
        } catch {
            NSLog("Ready Room: terminal startup failed: %@", String(describing: error))
            close()
        }
    }

    func resize(viewportSize: CGSize, screenScale: CGFloat = 2) {
        let grid = TerminalSession.gridSize(forViewport: viewportSize, screenScale: screenScale)
        if state.isRunning && grid.cols == pendingCols && grid.rows == pendingRows { return }
        pendingCols = grid.cols
        pendingRows = grid.rows
        if state.isRunning {
            emulator.resize(cols: grid.cols, rows: grid.rows)
        }
    }

    func resize(to size: CGSize, rail: CGFloat, screenScale: CGFloat = 2) {
        let grid = TerminalSession.gridSize(for: size, rail: rail, screenScale: screenScale)
        if state.isRunning && grid.cols == pendingCols && grid.rows == pendingRows { return }
        pendingCols = grid.cols
        pendingRows = grid.rows
        if state.isRunning {
            emulator.resize(cols: grid.cols, rows: grid.rows)
        }
    }

    func send(_ data: Data) {
        emulator.send(data)
    }

    func close() {
        guard state.close() else { return }
        emulator.close()
        onClose?()
    }

    func requestFocus() {
        onFocusRequest?()
    }
}
