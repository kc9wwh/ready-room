import SwiftUI

/// The signal trace: low, mid and high energy as three tapered waves over a scope grid, each with a
/// mirrored copy below the centre line. Drawn in mockup units (view box 30 85 540 300).
struct VizScope: View {
    let frame: VizFrame
    let theme: Theme
    /// The height; the width comes from `VizSignal.size`.
    let size: CGFloat

    private static let boxWidth: CGFloat = 540
    private static let origin = CGPoint(x: 30, y: 85)
    private static let left: CGFloat = 40, right: CGFloat = 560
    private static let top: CGFloat = 95, middle: CGFloat = 235, bottom: CGFloat = 375
    private static let step: CGFloat = 5

    /// One wave: gain, cycles, speed, stroke width.
    private struct Wave { let gain, cycles, speed: Double; let stroke: CGFloat }
    private static let waves = [
        Wave(gain: 138, cycles: 2.2, speed: 6.5, stroke: 2.6),
        Wave(gain: 112, cycles: 3.6, speed: 9.0, stroke: 1.9),
        Wave(gain: 84, cycles: 6.2, speed: 12.0, stroke: 1.3),
    ]

    var body: some View {
        let width = VizSignal.size(of: .scope, height: size).width
        Canvas { ctx, canvasSize in
            let scale = canvasSize.width / Self.boxWidth
            var g = ctx
            g.scaleBy(x: scale, y: scale)
            g.translateBy(x: -Self.origin.x, y: -Self.origin.y)
            draw(&g, scale: scale, mini: size < VizSignal.miniBelow)
        }
        .frame(width: width, height: size)
    }

    /// Low, mid and high. Working is one low, slow wave; standby, approval and error are flat lines.
    private var levels: [Double] {
        switch frame.mode {
        case .speaking, .listening:
            return [Double(frame.energies.low), Double(frame.energies.mid), Double(frame.energies.high)]
        case .working: return [0.18 + 0.12 * sin(3 * frame.t), 0, 0]
        case .standby, .approval, .error: return [0, 0, 0]
        }
    }

    private func wave(_ spec: Wave, level: Double, time: Double, sign: Double) -> Path {
        var p = Path()
        var x = Self.left
        while x <= Self.right {
            let u = Double(x - Self.left) / Double(Self.right - Self.left)
            let shape = sin(2 * .pi * spec.cycles * u + spec.speed * time) * 0.7
                + sin(2 * .pi * 1.9 * spec.cycles * u - 0.6 * spec.speed * time) * 0.3
            let y = min(Self.bottom, max(Self.top, Self.middle - CGFloat(sign * spec.gain * level * VizSignal.taper(u) * shape)))
            p.addLine(to: CGPoint(x: x, y: y), startingNew: x == Self.left)
            x += Self.step
        }
        return p
    }

    private func draw(_ g: inout GraphicsContext, scale: CGFloat, mini: Bool) {
        let roles = frame.mode.roles
        let colors = [theme(roles.main), theme(roles.hot), theme(roles.third)]
        let k: CGFloat = mini ? 0.6 : 1

        func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ opacity: Double) {
            var p = Path()
            p.move(to: CGPoint(x: x0, y: y0))
            p.addLine(to: CGPoint(x: x1, y: y1))
            g.stroke(p, with: .color(theme("text").opacity(opacity)), style: StrokeStyle(lineWidth: 1 / scale))
        }
        for i in 0..<14 {
            let x = Self.left + CGFloat(i) * 40
            line(x, Self.top, x, Self.bottom, 0.07)
        }
        line(Self.left, Self.top, Self.right, Self.top, 0.07)
        line(Self.left, Self.bottom, Self.right, Self.bottom, 0.07)
        line(Self.left, Self.middle, Self.right, Self.middle, 0.18)

        // The glow lives in a layer so it lights only the waves, not the grid.
        g.drawLayer { l in
            l.addFilter(.shadow(color: colors[0], radius: (mini ? 1.5 : 3) / scale))
            for (i, spec) in Self.waves.enumerated() {
                let style = StrokeStyle(lineWidth: spec.stroke * k / scale, lineJoin: .round)
                l.stroke(wave(spec, level: levels[i], time: frame.t, sign: 1),
                         with: .color(colors[i].opacity(0.95)), style: style)
                l.stroke(wave(spec, level: levels[i] * 0.6, time: frame.t + 0.4, sign: -1),
                         with: .color(colors[i].opacity(0.35)), style: style)
            }
        }
    }
}

private extension Path {
    /// Starts a new subpath or extends the current one.
    mutating func addLine(to point: CGPoint, startingNew: Bool) {
        startingNew ? move(to: point) : addLine(to: point)
    }
}
