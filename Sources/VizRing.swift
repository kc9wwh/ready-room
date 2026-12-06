import SwiftUI

/// The sensor ring: 112 mirrored radial bars around concentric rings, drawn in mockup units
/// (view box 62 -3 476 476, centre 300 235) and scaled to `size`.
struct VizRing: View {
    let frame: VizFrame
    let theme: Theme
    let size: CGFloat
    let label: String

    private static let box: CGFloat = 476
    private static let origin = CGPoint(x: 62, y: -3)
    private static let center = CGPoint(x: 300, y: 235)
    private static let standbyLevel: Float = 0.05
    private static let sweepRate = 1.6, sweepHalfWidth = 0.6

    var body: some View {
        Canvas { ctx, canvasSize in
            let scale = canvasSize.width / Self.box
            let mini = size < VizSignal.miniBelow
            // Text is drawn unscaled, so take the context before it is scaled.
            let overlay = ctx
            var g = ctx
            g.scaleBy(x: scale, y: scale)
            g.translateBy(x: -Self.origin.x, y: -Self.origin.y)
            draw(&g, scale: scale, mini: mini)
            if size >= VizSignal.labelFrom {
                let c = CGPoint(x: (Self.center.x - Self.origin.x) * scale, y: (Self.center.y - Self.origin.y) * scale)
                let text = overlay.resolve(Text(label).font(lfont(16, 600)).foregroundColor(theme(frame.mode.labelRole)))
                overlay.draw(text, at: c, anchor: .center)
            }
        }
        .frame(width: size, height: size)
    }

    private func levels(count: Int) -> [Float] {
        let mode = frame.mode
        return (0..<count).map { i in
            guard mode.animates else { return Self.standbyLevel }
            let angle = Double(i) / Double(count) * 2 * .pi
            var v = frame.bands[VizSignal.mirroredBand(bar: i, of: count)]
            if mode == .working {
                var d = abs((angle - frame.t * Self.sweepRate).truncatingRemainder(dividingBy: 2 * .pi))
                if d > .pi { d = 2 * .pi - d }
                if d < Self.sweepHalfWidth { v = max(v, Float(0.45 * (1 - d / Self.sweepHalfWidth))) }
            }
            return max(v, Self.standbyLevel)
        }
    }

    private func draw(_ g: inout GraphicsContext, scale: CGFloat, mini: Bool) {
        let roles = frame.mode.roles
        let main = theme(roles.main), hot = theme(roles.hot), third = theme(roles.third)
        let k: CGFloat = mini ? 0.6 : 1
        func width(_ points: CGFloat) -> CGFloat { points * k / scale }
        let c = Self.center

        func ring(_ r: CGFloat, _ color: Color, _ w: CGFloat, dash: [CGFloat] = [], phase: CGFloat = 0) {
            let path = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            g.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width(w), lineCap: dash.isEmpty ? .butt : .round,
                                                                    dash: dash, dashPhase: phase))
        }

        ring(222, theme("text").opacity(0.12), 1)
        ring(206, theme("text").opacity(0.3), 1.4, dash: [0.1, 7])
        ring(112, theme("text").opacity(0.85), 1.2)
        ring(90, main.opacity(0.7), 1.2, dash: [5, 7], phase: CGFloat(frame.t * 14))
        ring(70, third.opacity(0.6), 1.6, dash: [0.1, 6])

        let count = mini ? 40 : 112
        let barWidth = width(2)
        for (i, v) in levels(count: count).enumerated() {
            let a = Double(i) / Double(count) * 2 * .pi
            let (s, co) = (CGFloat(sin(a)), CGFloat(cos(a)))
            let r0: CGFloat = 122, r1 = r0 + 4 + CGFloat(v) * 94
            var p = Path()
            p.move(to: CGPoint(x: c.x + s * r0, y: c.y - co * r0))
            p.addLine(to: CGPoint(x: c.x + s * r1, y: c.y - co * r1))
            g.stroke(p, with: .color((v > 0.60 ? hot : main).opacity(0.35 + 0.65 * Double(v))),
                     style: StrokeStyle(lineWidth: barWidth, lineCap: .round))
        }

        if frame.loudness > 0 {
            let sweep = Double(frame.loudness) * 0.92 * 2 * .pi
            let steps = max(2, Int(sweep / 0.04))
            var p = Path()
            for n in 0...steps {
                let a = sweep * Double(n) / Double(steps)
                let pt = CGPoint(x: c.x + CGFloat(sin(a)) * 232, y: c.y - CGFloat(cos(a)) * 232)
                n == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
            g.stroke(p, with: .color(hot), style: StrokeStyle(lineWidth: width(2.4), lineCap: .round))
        }
    }
}
