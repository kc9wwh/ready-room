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
                    let colors = TerminalOfflineRenderer.resolvedColors(for: cellData)
                    let fg = colors.fg
                    if hasChar {
                        if !drawPowerline(cellData.char, in: rect, fg: fg, ctx: &ctx) {
                            let drawFont = TerminalSession.font(bold: cellData.bold, italic: cellData.italic)
                            let resolved = ctx.resolve(Text(cellData.char).font(Font(drawFont)).foregroundColor(fg))
                            var glyph = ctx
                            if colors.bg == nil {
                                // Same halo as the live view: crisp glyphs over bright glass.
                                glyph.addFilter(.shadow(color: .black.opacity(0.85), radius: 2.5, x: 0, y: 1))
                            }
                            glyph.draw(resolved, at: CGPoint(x: rect.minX, y: rect.minY + topPad), anchor: .topLeading)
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
        var fg = baseFg
        let bg: Color?
        if cellData.inverse {
            // No background of its own: the pill is the foreground color, so pick ink that reads on it.
            fg = baseBg ?? Color(nsColor: TerminalPalette.ink(on: NSColor(baseFg)))
            bg = baseFg
        } else {
            bg = baseBg
        }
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

/// A bright stand-in desktop behind the terminal renders, so glass translucency and text contrast
/// are judged against the hard case instead of a black rectangle.
struct TerminalRenderWallpaper: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: "#C9D6E3"), Color(hex: "#E8E1D3")],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Stand-in sessions for the renders: no process starts and no user files are read.
@MainActor
enum TerminalOfflineSessions {
    /// A fixed home, so the top bar reads the same on every machine.
    static let home = "/Users/ready-room"

    /// Live tabs for `launchers`, the first holding `load`'s screen sized to the default panel's grid.
    static func tabs(_ launchers: [TerminalLauncher], load: (TerminalScreen) -> Void) -> TerminalTabsModel {
        let tabs = TerminalTabsModel(home: home)
        let size = TerminalMetrics.defaultSize
        let viewport = TerminalGeometry.viewportRect(in: CGRect(origin: .zero, size: size), rail: TerminalRailLayout.rail,
                                                     inset: 0, scale: 1)
        let grid = TerminalSession.gridSize(forViewport: viewport.size, screenScale: 2)
        var first: Int?
        for launcher in launchers {
            let session = TerminalSession(launcher: launcher)
            session.cwd = home + "/repos/it-and-security"
            session.screen.resize(cols: Int(grid.cols), rows: Int(grid.rows))
            if first == nil { load(session.screen) }
            tabs.adopt(session)
            if first == nil { first = tabs.activeID }
        }
        if let first { tabs.activate(first) }
        return tabs
    }
}

struct TerminalOfflineScene: View {
    let model: Model
    private let tabs: TerminalTabsModel

    @MainActor
    init(model: Model) {
        self.model = model
        tabs = TerminalOfflineSessions.tabs([.zsh]) { TerminalDemo.load($0) }
    }

    var body: some View {
        let size = TerminalMetrics.defaultSize
        let screen = tabs.activeTab?.session.screen ?? TerminalDemo.representativeScreen()
        ZStack(alignment: .topLeading) {
            TerminalRenderWallpaper()
            TerminalPanelFrame(model: model, tabs: tabs, onClose: nil,
                               arm: TodoArm(y: TerminalRailLayout.bridgeY(frameHeight: size.height),
                                            length: TerminalMetrics.connector),
                               contentShown: true, onTogglePin: {}) {
                TerminalOfflineView(screen: screen)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width + TerminalMetrics.connector, height: size.height)
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, .inline)
    }
}

/// The real open flyout and left-growing mask, with shadow room around the crop: three live sessions with a
/// GitOps dry run in the open one, as in the R2 desk. No shell is started.
@MainActor
struct TerminalFlyoutOfflineScene: View {
    static var size: CGSize {
        CGSize(width: TerminalMetrics.defaultSize.width + TerminalMetrics.connector + 2 * Reveal.margin,
               height: TerminalMetrics.defaultSize.height + 2 * Reveal.margin)
    }

    let model: Model
    /// `.underlay` draws just the glass, `.content` the frame and terminal; the renderer composites them.
    var layer = GlassLayer.content
    private let state: TerminalFlyoutState
    private let tabs: TerminalTabsModel

    init(model: Model, layer: GlassLayer = .content, pinned: Bool = false) {
        self.model = model
        self.layer = layer
        tabs = TerminalOfflineSessions.tabs([.zsh, .claude, .gemini]) { TerminalDemo.loadGitopsDryRun($0) }
        state = TerminalFlyoutState()
        state.pinned = pinned
        state.phase = .open
        state.scale = 1
        state.panelRect = CGRect(x: Reveal.margin, y: Reveal.margin,
                                 width: TerminalMetrics.defaultSize.width, height: TerminalMetrics.defaultSize.height)
        state.anchorY = state.panelRect.minY + TerminalRailLayout.bridgeY(frameHeight: state.panelRect.height)
    }

    var body: some View {
        TerminalFlyoutRoot(model: model, state: state, tabs: tabs, layer: layer)
            .frame(width: Self.size.width, height: Self.size.height)
            .background { if layer == .underlay { TerminalRenderWallpaper() } }
    }
}
