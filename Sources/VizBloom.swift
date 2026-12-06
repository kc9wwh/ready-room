import SwiftUI

/// The bloom: three closed traces around a ring that spike with the sound, with flares on the peaks.
/// Drawn in mockup units (view box 40 -25 520 520, centre 300 235) and scaled to `size`.
struct VizBloom: View {
    let frame: VizFrame
    let theme: Theme
    let size: CGFloat
    let label: String

    private static let box: CGFloat = 520
    private static let origin = CGPoint(x: 40, y: -25)
    private static let center = CGPoint(x: 300, y: 235)
    private static let points = 112
    private static let standbyLevel: Float = 0.12
    private static let turnRate = 6.0 * Double.pi / 180
    private static let flareHalfWidth = 0.035

    /// One trace: base radius, gain, point offset, wobble amplitude, time offset, stroke width.
    private struct Trace { let base, gain: Double; let shift: Int; let wobble, phase: Double; let stroke: CGFloat }
    private static let traces = [
        Trace(base: 124, gain: 92, shift: 0, wobble: 2.5, phase: 0, stroke: 2.4),
        Trace(base: 118, gain: 64, shift: 7, wobble: 3.5, phase: 1, stroke: 1.5),
        Trace(base: 132, gain: 42, shift: -11, wobble: 3.0, phase: 2, stroke: 1.1),
    ]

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

    /// The level at each of the 112 points. Working and standby are synthesized here.
    private func levels() -> [Float] {
        let n = Self.points
        return (0..<n).map { i in
            switch frame.mode {
            case .speaking, .listening: return frame.bands[VizSignal.mirroredBand(bar: i, of: n)]
            case .working:
                let theta = Double(i) / Double(n) * 2 * .pi
                return Float(0.25 + 0.2 * sin(3 * theta - 3 * frame.t))
            case .standby, .approval, .error: return Self.standbyLevel
            }
        }
    }

    /// Angle of point `i`, with the slow turn of the whole figure.
    private func angle(_ i: Int) -> Double { Double(i) / Double(Self.points) * 2 * .pi - .pi / 2 + frame.t * Self.turnRate }

    private func point(_ angle: Double, _ r: Double) -> CGPoint {
        CGPoint(x: Self.center.x + CGFloat(cos(angle) * r), y: Self.center.y + CGFloat(sin(angle) * r))
    }

    private func trace(_ spec: Trace, _ vals: [Float]) -> Path {
        let n = Self.points
        var p = Path()
        for i in 0..<n {
            let v = Double(vals[((i + spec.shift) % n + n) % n])
            let r = spec.base + pow(v, 1.35) * spec.gain + spec.wobble * sin(0.9 * Double(i) + 4 * (frame.t + spec.phase))
            let pt = point(angle(i), r)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }

    /// Up to 6 triangles, at the strongest of every 9th point, for v >= 0.38.
    private func flares(_ vals: [Float]) -> [(path: Path, v: Float)] {
        guard frame.mode == .speaking || frame.mode == .listening else { return [] }
        let ranked = stride(from: 0, to: Self.points, by: 9).map { (i: $0, v: vals[$0]) }
            .sorted { $0.v > $1.v }.prefix(6).filter { $0.v >= 0.38 }
        return ranked.map { f in
            let a = angle(f.i), tip = 148 + Double(f.v) * 102
            var p = Path()
            p.move(to: point(a - Self.flareHalfWidth, 122))
            p.addLine(to: point(a, tip))
            p.addLine(to: point(a + Self.flareHalfWidth, 122))
            p.closeSubpath()
            return (p, f.v)
        }
    }

    private func draw(_ g: inout GraphicsContext, scale: CGFloat, mini: Bool) {
        let roles = frame.mode.roles
        let main = theme(roles.main), hot = theme(roles.hot)
        let k: CGFloat = mini ? 0.6 : 1
        func width(_ points: CGFloat) -> CGFloat { points * k / scale }
        let c = Self.center
        let vals = levels()

        let guide = Path(ellipseIn: CGRect(x: c.x - 104, y: c.y - 104, width: 208, height: 208))
        g.stroke(guide, with: .color(theme("text").opacity(0.15)), style: StrokeStyle(lineWidth: 1 / scale))

        // The glow lives in a layer so it lights only the traces and flares, not the guide ring.
        g.drawLayer { l in
            l.addFilter(.shadow(color: main, radius: (mini ? 2 : 4) / scale))
            for f in flares(vals) {
                l.fill(f.path, with: .color((f.v > 0.60 ? hot : main).opacity(0.5 + 0.5 * Double(f.v))))
            }
            let colors = [main, hot.opacity(0.8), theme("warn").opacity(0.55)]
            // Back to front: the outer third trace first, the main trace on top.
            for (spec, color) in zip(Self.traces, colors).reversed() {
                l.stroke(trace(spec, vals), with: .color(color),
                         style: StrokeStyle(lineWidth: width(spec.stroke), lineJoin: .round))
            }
        }
    }
}
