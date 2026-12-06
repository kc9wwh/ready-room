import Foundation
import CoreGraphics

// The math behind Dax's voice visualizers. No drawing here: the views read a `VizFrame` and draw it.

/// What the visualizer is showing, boiled down from `CommsState`.
enum VizMode: Equatable {
    case speaking, listening, working, standby, approval, error

    init(_ state: CommsState) {
        switch state {
        case .standby: self = .standby
        case .listening: self = .listening
        case .transcribing, .working: self = .working
        case .speaking: self = .speaking
        case .awaitingApproval, .needsApproval: self = .approval
        case .error: self = .error
        }
    }

    init(_ state: DebriefState) {
        switch state {
        case .standby: self = .standby
        case .listening: self = .listening
        case .transcribing, .working: self = .working
        case .speaking: self = .speaking
        case .error: self = .error
        }
    }

    /// Whether anything moves; only these modes need a timer.
    var animates: Bool {
        switch self {
        case .speaking, .listening, .working: return true
        case .standby, .approval, .error: return false
        }
    }

    var label: String {
        switch self {
        case .speaking: return "SPEAKING"
        case .listening: return "LISTENING"
        case .working: return "WORKING"
        case .standby: return "STANDBY"
        case .approval: return "APPROVAL"
        case .error: return "FAULT"
        }
    }

    /// Theme role names for the main, hot and third colours.
    var roles: (main: String, hot: String, third: String) {
        switch self {
        case .speaking: return ("info", "accent", "warn")
        case .listening: return ("accent", "warn", "cap")
        case .working: return ("pillNext", "info", "railTop")
        case .standby, .approval: return ("railCore", "railTop", "pillAllDay")
        case .error: return ("alert", "railTop", "pillAllDay")
        }
    }

    var labelRole: String {
        switch self {
        case .standby: return "dim"
        case .approval: return "warn"
        case .error: return "alert"
        case .working: return "info"
        case .speaking, .listening: return roles.main
        }
    }
}

struct VizEnergies: Equatable { var low: Float; var mid: Float; var high: Float }

/// One tick of input. `bands` is the speaking spectrum; `level` is the mic, 0-1.
struct VizInput { var mode: VizMode; var bands: [Float]; var level: Float }

struct VizFrame: Equatable {
    var mode: VizMode
    var t: Double
    /// 28 smoothed band levels.
    var bands: [Float]
    /// Mean of `bands`.
    var loudness: Float
    /// 80 loudness values, newest first; while working, a frame on a pulse holds the pulse instead.
    var history: [Float]
    var energies: VizEnergies

    /// The frame drawn for standby, approval and error.
    static func still(_ mode: VizMode) -> VizFrame {
        VizFrame(mode: mode, t: 0,
                 bands: [Float](repeating: 0, count: VizSignal.bands), loudness: 0,
                 history: [Float](repeating: 0, count: VizSignal.historyLength),
                 energies: VizEnergies(low: 0, mid: 0, high: 0))
    }
}

enum VizSignal {
    static let bands = 28, historyLength = 80
    static let miniHeight: CGFloat = 58, miniBelow: CGFloat = 120, labelFrom: CGFloat = 150

    static let meshColumns = 41, meshRows = 24

    /// Bar `bar` of `count` reads this band: bass at the top, highs at the bottom, mirrored left and right.
    static func mirroredBand(bar: Int, of count: Int) -> Int {
        let k = Int((Double(bar) / Double(count) * 56).rounded(.down))
        return k < 28 ? k : 55 - k
    }

    /// Fast rise, slow fall.
    static func smooth(_ new: [Float], previous: [Float], decay: Float) -> [Float] {
        new.enumerated().map { i, v in max(v, (i < previous.count ? previous[i] : 0) * decay) }
    }

    /// A flat shape that is lower at the ends, for a mic that has no analyzer.
    static func listeningBands(level: Float) -> [Float] {
        (0..<bands).map { i in level * (1 - Float(abs(Double(i) - 13.5) / 13.5 * 0.6)) }
    }

    /// Responsive shape for mic input without a spectrum analyzer: loud speech fills the bands and ripples across frequencies.
    static func reactiveListeningBands(level: Float, t: Double) -> [Float] {
        guard level > 0.01 else { return [Float](repeating: 0, count: bands) }
        let base = min(Float(1), pow(level, 0.72) * 1.15)
        return (0..<bands).map { i in
            let u = abs(Double(i) - 13.5) / 13.5
            let envelope = 1.0 - 0.35 * u
            let wave = abs(sin(Double(i) * 0.47 + t * 11.5) * 0.55 + sin(Double(i) * 1.13 - t * 17.0) * 0.45)
            return min(1, base * Float(envelope * (0.28 + 0.92 * wave)))
        }
    }

    static func energies(_ b: [Float]) -> VizEnergies {
        func mean(_ r: ClosedRange<Int>) -> Float {
            let vals = r.compactMap { $0 < b.count ? b[$0] : nil }
            return vals.isEmpty ? 0 : vals.reduce(0, +) / Float(vals.count)
        }
        return VizEnergies(low: mean(0...6), mid: mean(7...17), high: mean(18...27))
    }

    /// sin²(πu): zero at both ends, one in the middle.
    static func taper(_ u: Double) -> Double {
        let s = sin(Double.pi * u)
        return s * s
    }

    static func historyIndex(distance d: Double) -> Int { min(historyLength - 1, Int((d * 5).rounded(.down))) }

    /// A fixed table of per-point factors in 0.5...1.3, so the mesh is stable between frames.
    static func meshNoise(count: Int) -> [Double] {
        var x = 7
        return (0..<count).map { _ in
            x = x * 16807 % 2147483647
            return 0.5 + Double(x) / 2147483647 * 0.8
        }
    }

    /// Heights for the 41 x 24 ripple grid, row-major (row = z, column = x).
    static func meshHeights(_ frame: VizFrame, noise: [Double]) -> [Double] {
        var out = [Double](repeating: 0, count: meshColumns * meshRows)
        for iz in 0..<meshRows {
            let z = 1.6 + 0.37 * Double(iz)
            for ix in 0..<meshColumns {
                let x = -6 + 0.3 * Double(ix)
                let d = hypot(x, z - 5.2)
                let past = Double(frame.history[historyIndex(distance: d)])
                var h = past * 1.45 * exp(-0.26 * d) * (0.55 + 0.45 * cos(4 * d - 7 * frame.t))
                if d < 1.35 { h += Double(frame.loudness) * (1 - d / 1.35) * 1.35 }
                let i = iz * meshColumns + ix
                h *= i < noise.count ? noise[i] : 1
                h += 0.04 * sin(1.3 * x + frame.t) * cos(0.9 * z)
                out[i] = min(1.65, h)
            }
        }
        return out
    }

    /// Perspective projection into the mockup's 600 x 470 space.
    static func project(x: Double, y: Double, z: Double) -> CGPoint {
        CGPoint(x: 300 + x * 430 / z, y: 95 + (1.5 - y) * 430 / z)
    }

    static func size(of kind: DaxVisualizerKind, height: CGFloat) -> CGSize {
        let aspect: CGFloat
        switch kind {
        case .ring, .bloom: aspect = 1
        case .mesh: aspect = 1.5
        case .scope: aspect = 1.8
        }
        return CGSize(width: height * aspect, height: height)
    }

    static func panelHeight(_ kind: DaxVisualizerKind) -> CGFloat {
        switch kind {
        case .ring, .bloom: return 260
        case .mesh: return 204
        case .scope: return 170
        }
    }
}

/// Turns inputs into frames, 1/30 s at a time. Holds the smoothing and history between steps.
final class VizEngine {
    private static let dt = 1.0 / 30
    private static let decay: Float = 0.68
    private static let noiseFloor: Float = 0.04
    private static let minPeakEnv: Float = 0.28
    private static let peakDecay: Float = 0.985
    private var t = 0.0
    private var peakEnv: Float = 0.38
    private var prevGated = [Float](repeating: 0, count: VizSignal.bands)
    private var bands = [Float](repeating: 0, count: VizSignal.bands)
    private var history = [Float](repeating: 0, count: VizSignal.historyLength)

    init() {}

    func step(_ input: VizInput) -> VizFrame {
        t += Self.dt
        let boosted: [Float]
        switch input.mode {
        case .speaking:
            // Always exactly 28 entries, whatever the caller handed over: pad with zeros or truncate.
            let fitted = Array((input.bands + [Float](repeating: 0, count: VizSignal.bands)).prefix(VizSignal.bands))
            peakEnv = max(Self.minPeakEnv, max(fitted.max() ?? 0, peakEnv * Self.peakDecay))
            let denom = max(Float(0.15), peakEnv - Self.noiseFloor)
            var gated = [Float](repeating: 0, count: VizSignal.bands)
            var out = [Float](repeating: 0, count: VizSignal.bands)
            for i in 0..<VizSignal.bands {
                let g = min(Float(1), max(0, (fitted[i] - Self.noiseFloor) / denom))
                let kick = max(0, g - prevGated[i]) * 0.45
                gated[i] = g
                out[i] = min(1, pow(g, 0.80) + kick)
            }
            prevGated = gated
            boosted = out
        case .listening:
            prevGated = [Float](repeating: 0, count: VizSignal.bands)
            boosted = VizSignal.reactiveListeningBands(level: input.level, t: t)
        default:
            prevGated = [Float](repeating: 0, count: VizSignal.bands)
            boosted = [Float](repeating: 0, count: VizSignal.bands)
        }
        bands = VizSignal.smooth(boosted, previous: bands, decay: Self.decay)
        let mean = bands.reduce(0, +) / Float(bands.count)
        let top = bands.max() ?? 0
        let loudness = top > 0 ? min(1, mean * 0.55 + top * 0.55) : 0
        // Working: a pulse goes into the history every 1.4 s, for the mesh's travelling ring. Loudness stays the band
        // mean, so the ring's loudness arc doesn't flash with it.
        let pulse = input.mode == .working && t.truncatingRemainder(dividingBy: 1.4) < 0.12
        history = Array(([pulse ? 0.55 : loudness] + history).prefix(VizSignal.historyLength))
        return VizFrame(mode: input.mode, t: t, bands: bands, loudness: loudness, history: history,
                        energies: VizSignal.energies(bands))
    }
}
