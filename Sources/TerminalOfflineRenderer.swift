import AppKit
import SwiftUI

struct TerminalOfflineView: View {
    let screen: TerminalScreen

    var body: some View {
        Canvas { ctx, size in
            let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            let cell = TerminalOfflineRenderer.cellSize(for: font)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            for row in 0..<screen.rows {
                for col in 0..<screen.cols {
                    guard let cellData = screen.cellAt(row: row, col: col) else { continue }
                    let rect = TerminalGeometry.contentCellRect(row: row, col: col, cellSize: cell,
                                                                contentHeight: size.height, topDown: true)
                    if let color = TerminalOfflineRenderer.swiftUIColor(cellData.background) {
                        ctx.fill(Path(rect), with: .color(color))
                    }
                    if !cellData.char.isEmpty {
                        let fg = TerminalOfflineRenderer.swiftUIColor(cellData.foreground) ?? Color.primary
                        let resolved = ctx.resolve(Text(cellData.char).font(Font(font)).foregroundColor(fg))
                        ctx.draw(resolved, at: rect.origin, anchor: .topLeading)
                    }
                }
            }
            if screen.cursorVisible {
                let c = screen.cursor
                let rect = TerminalGeometry.contentCellRect(row: c.row, col: c.col, cellSize: cell,
                                                            contentHeight: size.height, topDown: true)
                ctx.fill(Path(rect), with: .color(.white.opacity(0.5)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum TerminalOfflineRenderer {
    static func cellSize(for font: NSFont) -> CGSize {
        let attr = [NSAttributedString.Key.font: font]
        let m = ("M" as NSString).size(withAttributes: attr)
        let h = font.boundingRectForFont.height
        return CGSize(width: m.width, height: max(h, m.height))
    }

    static func swiftUIColor(_ color: TerminalColor) -> Color? {
        switch color {
        case .default: return nil
        case .indexed16(let idx):
            let ansi: [Color] = [
                .black, .red, .green, .yellow, .blue, .purple, .orange, .gray,
                .gray, .red, .green, .yellow, .blue, .purple, .orange, .white
            ]
            return ansi[Int(idx) % ansi.count]
        case .indexed256(let idx):
            return color256(Int(idx))
        case .trueColor(let r, let g, let b):
            return Color(red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255)
        }
    }

    private static func color256(_ idx: Int) -> Color {
        if idx < 16 {
            return swiftUIColor(.indexed16(UInt8(idx))) ?? Color.primary
        }
        if idx < 232 {
            let i = idx - 16
            let r = Double((i / 36) * 40 + (i / 36 == 0 ? 0 : 55)) / 255
            let g = Double(((i % 36) / 6) * 40 + ((i % 36) / 6 == 0 ? 0 : 55)) / 255
            let b = Double((i % 6) * 40 + (i % 6 == 0 ? 0 : 55)) / 255
            return Color(red: r, green: g, blue: b)
        }
        let gray = Double(8 + (idx - 232) * 10) / 255
        return Color(white: gray)
    }

}

struct TerminalOfflineScene: View {
    let model: Model

    var body: some View {
        let screen = TerminalDemo.representativeScreen()
        let size = CGSize(width: TerminalMetrics.defaultSize.width, height: TerminalMetrics.defaultSize.height)
        ZStack(alignment: .topLeading) {
            TerminalPanelFrame(model: model, onClose: nil, arm: TodoArm(y: size.height / 2, length: TerminalMetrics.connector), contentShown: true) {
                TerminalOfflineView(screen: screen)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width + TerminalMetrics.connector, height: size.height)
        .environment(\.colorScheme, .dark)
    }
}

/// The real open flyout and left-growing mask, with shadow room around the crop. No shell is started.
@MainActor
struct TerminalFlyoutOfflineScene: View {
    static var size: CGSize {
        CGSize(width: TerminalMetrics.defaultSize.width + TerminalMetrics.connector + 2 * Reveal.margin,
               height: TerminalMetrics.defaultSize.height + 2 * Reveal.margin)
    }

    let model: Model
    private let state: TerminalFlyoutState
    private let session: TerminalSession

    init(model: Model) {
        self.model = model
        session = TerminalSession()
        TerminalDemo.load(session.screen)
        state = TerminalFlyoutState()
        state.phase = .open
        state.scale = 1
        state.panelRect = CGRect(x: Reveal.margin, y: Reveal.margin,
                                 width: TerminalMetrics.defaultSize.width, height: TerminalMetrics.defaultSize.height)
        state.anchorY = state.panelRect.midY
    }

    var body: some View {
        TerminalFlyoutRoot(model: model, state: state, session: session)
            .frame(width: Self.size.width, height: Self.size.height)
    }
}
