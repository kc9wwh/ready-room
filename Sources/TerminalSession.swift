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
    static let contentInsets = TerminalMetrics.contentInsets

    static func cellSize() -> CGSize {
        let font = TerminalSession.font
        let attr = [NSAttributedString.Key.font: font]
        let m = ("M" as NSString).size(withAttributes: attr)
        let h = font.boundingRectForFont.height
        return CGSize(width: m.width, height: max(h, m.height))
    }

    /// Compute grid size for the usable content area inside the LCARS frame.
    static func gridSize(for panelSize: CGSize) -> (cols: UInt16, rows: UInt16) {
        let cell = cellSize()
        let content = CGSize(width: max(0, panelSize.width - contentInsets.left - contentInsets.right),
                             height: max(0, panelSize.height - contentInsets.top - contentInsets.bottom))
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

    func resize(to size: CGSize) {
        let grid = TerminalSession.gridSize(for: size)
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
