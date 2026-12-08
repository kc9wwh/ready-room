import AppKit
import CoreText
import SwiftUI

struct TerminalOfflineView: View {
    let screen: TerminalScreen

    var body: some View {
        Canvas { ctx, size in
            let font = TerminalSession.font
            let ctBase = font as CTFont
            let lineHeight = CTFontGetAscent(ctBase) + CTFontGetDescent(ctBase)
            let cell = TerminalSession.cellSize(for: 2)
            let topPad = max(0, (cell.height - lineHeight) / 2)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))

            // Pass 1: coalesce contiguous horizontal background runs per row.
            for row in 0..<screen.rows {
                var runStart: Int?
                var runColor: Color?
                func flushRun(endCol: Int) {
                    guard let start = runStart, let color = runColor else { return }
                    let first = TerminalGeometry.contentCellRect(row: row, col: start, cellSize: cell,
                                                                 contentHeight: size.height, topDown: true)
                    let rect = CGRect(x: first.minX, y: first.minY,
                                      width: CGFloat(endCol - start) * cell.width, height: cell.height)
                    ctx.fill(Path(rect), with: .color(color))
                    runStart = nil
                    runColor = nil
                }
                for col in 0..<screen.cols {
                    let bg = screen.cellAt(row: row, col: col).flatMap { TerminalOfflineRenderer.resolvedColors(for: $0).bg }
                    if bg == runColor { continue }
                    flushRun(endCol: col)
                    if let bg {
                        runStart = col
                        runColor = bg
                    }
                }
                flushRun(endCol: screen.cols)
            }

            // Pass 2: glyphs, built-in Powerline triangles, and underlines.
            for row in 0..<screen.rows {
                for col in 0..<screen.cols {
                    guard let cellData = screen.cellAt(row: row, col: col) else { continue }
                    let hasChar = !cellData.char.isEmpty && cellData.char != " "
                    guard hasChar || cellData.underline else { continue }
                    let rect = TerminalGeometry.contentCellRect(row: row, col: col, cellSize: cell,
                                                                contentHeight: size.height, topDown: true)
                    let fg = TerminalOfflineRenderer.resolvedColors(for: cellData).fg
                    if hasChar {
                        if !drawPowerline(cellData.char, in: rect, fg: fg, ctx: &ctx) {
                            let drawFont = TerminalSession.font(bold: cellData.bold, italic: cellData.italic)
                            let resolved = ctx.resolve(Text(cellData.char).font(Font(drawFont)).foregroundColor(fg))
                            ctx.draw(resolved, at: CGPoint(x: rect.minX, y: rect.minY + topPad), anchor: .topLeading)
                        }
                    }
                    if cellData.underline {
                        let y = rect.maxY - max(1, CTFontGetDescent(ctBase) * 0.45)
                        ctx.fill(Path(CGRect(x: rect.minX, y: y, width: rect.width, height: 1)), with: .color(fg))
                    }
                }
            }

            if screen.cursorVisible {
                let c = screen.cursor
                let rect = TerminalGeometry.contentCellRect(row: c.row, col: c.col, cellSize: cell,
                                                            contentHeight: size.height, topDown: true)
                ctx.fill(Path(rect), with: .color(TerminalOfflineRenderer.defaultForeground.opacity(0.55)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func drawPowerline(_ char: String, in rect: CGRect, fg: Color, ctx: inout GraphicsContext) -> Bool {
        guard let scalar = char.unicodeScalars.first, char.unicodeScalars.count == 1 else { return false }
        var p = Path()
        switch scalar.value {
        case 0xE0B0:
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
            ctx.fill(p, with: .color(fg))
            return true
        case 0xE0B2:
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.closeSubpath()
            ctx.fill(p, with: .color(fg))
            return true
        case 0xE0B1:
            p.move(to: CGPoint(x: rect.minX + 0.5, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.minX + 0.5, y: rect.maxY))
            ctx.stroke(p, with: .color(fg), lineWidth: 1)
            return true
        case 0xE0B3:
            p.move(to: CGPoint(x: rect.maxX - 0.5, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX + 0.5, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.maxY))
            ctx.stroke(p, with: .color(fg), lineWidth: 1)
            return true
        default:
            return false
        }
    }
}

enum TerminalOfflineRenderer {
    static let defaultForeground: Color = {
        let (r, g, b) = TerminalPalette.defaultForegroundRGBA
        return Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b))
    }()

    static func resolvedColors(for cellData: TerminalCell) -> (fg: Color, bg: Color?) {
        let baseFg = swiftUIColor(cellData.foreground) ?? defaultForeground
        let baseBg = swiftUIColor(cellData.background)
        var fg = cellData.inverse ? (baseBg ?? .black) : baseFg
        let bg = cellData.inverse ? baseFg : baseBg
        if cellData.dim { fg = fg.opacity(0.6) }
        return (fg, bg)
    }

    static func swiftUIColor(_ color: TerminalColor) -> Color? {
        switch color {
        case .default: return nil
        case .indexed16(let idx):
            let (r, g, b) = TerminalPalette.ansi16RGB[Int(idx) % TerminalPalette.ansi16RGB.count]
            return Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b))
        case .indexed256(let idx):
            let (r, g, b) = TerminalPalette.rgb256(Int(idx))
            return Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b))
        case .trueColor(let r, let g, let b):
            return Color(.sRGB, red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255)
        }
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

    init(model: Model, pinned: Bool = false) {
        self.model = model
        session = TerminalSession()
        TerminalDemo.load(session.screen)
        state = TerminalFlyoutState()
        state.pinned = pinned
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
