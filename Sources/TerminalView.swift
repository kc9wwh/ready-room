import AppKit
import SwiftUI

/// AppKit first-responder view that draws the terminal grid and forwards typed bytes to the session.
final class TerminalKeyView: NSView {
    var screen: TerminalScreen?
    var send: ((Data) -> Void)?
    var close: (() -> Void)?
    var bracketedPaste = false

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        guard let keyEvent = TerminalKeyEvent(event) else {
            interpretKeyEvents([event])
            return
        }
        if let data = TerminalKeys.bytes(for: keyEvent) {
            send?(data)
        }
    }

    override func insertText(_ insertString: Any) {
        if let s = insertString as? String {
            send?(Data(s.utf8))
        }
    }

    override func flagsChanged(with event: NSEvent) { /* ignore */ }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        if event.modifierFlags.contains(.command) {
            switch event.keyCode {
            case 0x0D: // ⌘W
                close?()
                return true
            case 0x08: // ⌘C - not supported yet
                return true
            case 0x09: // ⌘V
                sendPaste()
                return true
            default:
                break
            }
        }
        return false
    }

    private func sendPaste() {
        guard let string = NSPasteboard.general.string(forType: .string) else { return }
        send?(TerminalKeys.pasteBytes(string, bracketedPaste: bracketedPaste))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let screen else { return }
        let context = NSGraphicsContext.current?.cgContext
        context?.saveGState()
        defer { context?.restoreGState() }
        // Halo expands dirtyRect beyond this view; never let the terminal's black fill cover the LCARS frame.
        context?.clip(to: bounds)

        let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let cell = TerminalKeyView.cellSize(for: font)
        let bg = NSColor.black
        bg.setFill()
        bounds.fill()

        for row in 0..<screen.rows {
            for col in 0..<screen.cols {
                guard let cellData = screen.cellAt(row: row, col: col) else { continue }
                let rect = TerminalGeometry.contentCellRect(row: row, col: col, cellSize: cell,
                                                            contentHeight: bounds.height, topDown: false)
                if let color = nsColor(cellData.background) {
                    color.setFill()
                    rect.fill()
                }
                if !cellData.char.isEmpty {
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: nsColor(cellData.foreground) ?? NSColor.textColor
                    ]
                    (cellData.char as NSString).draw(at: rect.origin, withAttributes: attrs)
                }
            }
        }

        // Cursor block.
        if screen.cursorVisible {
            let c = screen.cursor
            let rect = TerminalGeometry.contentCellRect(row: c.row, col: c.col, cellSize: cell,
                                                        contentHeight: bounds.height, topDown: false)
            NSColor.textColor.withAlphaComponent(0.5).setFill()
            rect.fill()
        }
    }

    static func cellSize(for font: NSFont) -> CGSize {
        let attr = [NSAttributedString.Key.font: font]
        let m = ("M" as NSString).size(withAttributes: attr)
        let h = font.boundingRectForFont.height
        return CGSize(width: m.width, height: max(h, m.height))
    }
}

extension TerminalKeyView {
    private static func color256(_ idx: Int) -> NSColor {
        if idx < 16 { return color16(idx) }
        if idx < 232 {
            let i = idx - 16
            let r = CGFloat((i / 36) * 40 + (i / 36 == 0 ? 0 : 55)) / 255
            let g = CGFloat(((i % 36) / 6) * 40 + ((i % 36) / 6 == 0 ? 0 : 55)) / 255
            let b = CGFloat((i % 6) * 40 + (i % 6 == 0 ? 0 : 55)) / 255
            return NSColor(calibratedRed: r, green: g, blue: b, alpha: 1)
        }
        let gray = CGFloat(8 + (idx - 232) * 10) / 255
        return NSColor(calibratedWhite: gray, alpha: 1)
    }

    private static func color16(_ idx: Int) -> NSColor {
        let ansi: [NSColor] = [
            .black, .red, .green, .yellow, .blue, .magenta, .orange, .lightGray,
            .darkGray, .red, .green, .yellow, .blue, .magenta, .orange, .white
        ]
        return ansi[idx % 16]
    }

    private func nsColor(_ color: TerminalColor) -> NSColor? {
        switch color {
        case .default: return nil
        case .indexed16(let idx):
            return TerminalKeyView.color16(Int(idx))
        case .indexed256(let idx):
            return TerminalKeyView.color256(Int(idx))
        case .trueColor(let r, let g, let b):
            return NSColor(calibratedRed: CGFloat(r)/255, green: CGFloat(g)/255, blue: CGFloat(b)/255, alpha: 1)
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
    let session: TerminalSession
    var bracketedPaste = false
    var onClose: (() -> Void)?

    func makeNSView(context: Context) -> TerminalKeyView {
        let view = TerminalKeyView()
        view.screen = session.screen
        view.bracketedPaste = bracketedPaste
        view.send = { [weak session] in session?.send($0) }
        view.close = onClose
        session.flyout?.setViewRef(view)
        return view
    }

    func updateNSView(_ nsView: TerminalKeyView, context: Context) {
        nsView.screen = session.screen
        nsView.bracketedPaste = bracketedPaste
        nsView.setNeedsDisplay(nsView.bounds)
    }
}
