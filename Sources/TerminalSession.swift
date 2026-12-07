import AppKit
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

    init() {
        let screen = TerminalScreen(cols: 96, rows: 32)
        screen.setCursorVisible(true)
        let emulator = TerminalEmulator(screen: screen)
        self.emulator = emulator
        emulator.onScreenUpdate = { [weak self] in self?.objectWillChange.send() }
        emulator.setOnClose { [weak self] in
            guard let self, self.state.close() else { return }
            self.onClose?()
        }
    }

    var screen: TerminalScreen { emulator.screen }

    static let font = NSFont(name: "0xProto Nerd Font Mono", size: 13)
        ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    /// The font's natural cell, before pixel-grid snapping.
    static func rawCellSize() -> CGSize {
        let attr = [NSAttributedString.Key.font: font]
        let m = ("M" as NSString).size(withAttributes: attr)
        let h = font.boundingRectForFont.height
        return CGSize(width: m.width, height: max(h, m.height))
    }

    /// The cell size snapped up to the nearest whole pixel at the display's backing scale. A cell off the
    /// pixel grid puts every colored background fill on a subpixel boundary, which antialiases into a
    /// faint line between each letter of a prompt segment.
    static func cellSize(for screenScale: CGFloat) -> CGSize {
        let raw = rawCellSize()
        return CGSize(width: max(1, TerminalMetrics.snapToPixels(raw.width, screenScale: screenScale)),
                      height: max(1, TerminalMetrics.snapToPixels(raw.height, screenScale: screenScale)))
    }

    /// Compute grid size for the usable content area inside the LCARS frame.
    static func gridSize(for panelSize: CGSize, rail: CGFloat, screenScale: CGFloat = 2) -> (cols: UInt16, rows: UInt16) {
        let cell = cellSize(for: screenScale)
        let insets = TerminalMetrics.contentInsets(rail: rail)
        let content = CGSize(width: max(0, panelSize.width - insets.left - insets.right),
                             height: max(0, panelSize.height - insets.top - insets.bottom))
        let cols = max(1, Int(content.width / cell.width))
        let rows = max(1, Int(content.height / cell.height))
        return (UInt16(min(cols, 999)), UInt16(min(rows, 999)))
    }

    func start(home: String) {
        guard state.start() else { return }
        do {
            try emulator.start(home: home, cols: pendingCols, rows: pendingRows)
        } catch {
            NSLog("Ready Room: terminal startup failed: %@", String(describing: error))
            close()
        }
    }

    func resize(to size: CGSize, rail: CGFloat, screenScale: CGFloat = 2) {
        let grid = TerminalSession.gridSize(for: size, rail: rail, screenScale: screenScale)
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
