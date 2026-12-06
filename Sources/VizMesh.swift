import SwiftUI

/// The ripple field: a 41 x 24 wireframe in perspective, ripples travelling out from the centre as the
/// loudness history ages. Drawn in mockup units (view box 0 70 600 400).
struct VizMesh: View {
    let frame: VizFrame
    let theme: Theme
    /// The height; the width comes from `VizSignal.size`.
    let size: CGFloat

    private static let boxWidth: CGFloat = 600
    private static let origin = CGPoint(x: 0, y: 70)
    private static let horizon: CGFloat = 95
    private static let hotAbove = 0.35
    private static let noise = VizSignal.meshNoise(count: VizSignal.meshColumns * VizSignal.meshRows)

    var body: some View {
        let width = VizSignal.size(of: .mesh, height: size).width
        Canvas { ctx, canvasSize in
            let scale = canvasSize.width / Self.boxWidth
            var g = ctx
            g.scaleBy(x: scale, y: scale)
            g.translateBy(x: -Self.origin.x, y: -Self.origin.y)
            draw(&g, scale: scale, mini: size < VizSignal.miniBelow)
        }
        .frame(width: width, height: size)
    }

    private func draw(_ g: inout GraphicsContext, scale: CGFloat, mini: Bool) {
        let roles = frame.mode.roles
        let main = theme(roles.main), hot = theme(roles.hot)
        let lineWidth = (mini ? 0.5 : 1) / scale
        let cols = VizSignal.meshColumns, rows = VizSignal.meshRows
        let heights = VizSignal.meshHeights(frame, noise: Self.noise)

        var horizon = Path()
        horizon.move(to: CGPoint(x: 0, y: Self.horizon))
        horizon.addLine(to: CGPoint(x: Self.boxWidth, y: Self.horizon))
        g.stroke(horizon, with: .color(theme("text").opacity(0.15)), style: StrokeStyle(lineWidth: 1 / scale))

        func stroke(_ ids: [Int]) {
            var p = Path()
            var peak = 0.0
            for (n, i) in ids.enumerated() {
                let x = -6 + 0.3 * Double(i % cols), z = 1.6 + 0.37 * Double(i / cols)
                peak = max(peak, heights[i])
                let pt = VizSignal.project(x: x, y: heights[i], z: z)
                n == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
            let isHot = peak > Self.hotAbove
            g.stroke(p, with: .color((isHot ? hot : main).opacity(isHot ? 0.95 : 0.6)),
                     style: StrokeStyle(lineWidth: lineWidth))
        }
        // Rows back to front, then columns.
        for iz in stride(from: rows - 1, through: 0, by: -1) { stroke((0..<cols).map { iz * cols + $0 }) }
        for ix in 0..<cols { stroke((0..<rows).map { $0 * cols + ix }) }
    }
}
