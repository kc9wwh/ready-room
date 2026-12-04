import Accelerate
import Foundation

/// Band levels and falling peak markers, each 0–1, lowest frequency first.
struct SpectrumFrame: Equatable, Sendable {
    let levels: [Float]
    let peaks: [Float]

    static func silent(_ bands: Int = SpectrumAnalyzer.bandCount) -> SpectrumFrame {
        SpectrumFrame(levels: [Float](repeating: 0, count: bands), peaks: [Float](repeating: 0, count: bands))
    }

    var isSilent: Bool { levels.allSatisfy { $0 <= 0 } && peaks.allSatisfy { $0 <= 0 } }

    /// One step of the same fall the analyzer uses, for settling to zero after the tap stops.
    func decayed() -> SpectrumFrame {
        SpectrumFrame(levels: levels.map { max(0, $0 - SpectrumAnalyzer.fall) },
                      peaks: peaks.map { max(0, $0 - SpectrumAnalyzer.peakFall) })
    }
}

/// Turns a stream of mono samples into ~30 log-spaced band levels per second.
/// Not thread-safe: feed it from one queue.
final class SpectrumAnalyzer {
    static let bandCount = 28
    static let framesPerSecond = 30.0
    static let fall: Float = 0.05
    static let peakFall: Float = 0.015

    private static let log2n = vDSP_Length(12)
    private static let size = 1 << 12           // 4096: ~12 Hz bins at 48 kHz, so the bass bands stay distinct
    private static let lowHz = 50.0
    private static let highHz = 16_000.0
    /// dBFS mapped to an empty and a full bar, after the tilt below.
    private static let floorDB: Float = -72
    private static let ceilingDB: Float = -12
    /// Music loses about 3 dB per octave; adding it back keeps the treble bars from sitting flat.
    private static let tiltPerOctave: Float = 3
    private static let peakHoldFrames = 15

    private let setup: FFTSetup
    private let window: [Float]
    private var history: [Float] = []
    private var sinceLastFrame = 0
    private var rate: Double = 0
    private var bandBins: [(low: Int, high: Int, tilt: Float)] = []
    private var levels = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var peaks = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var holds = [Int](repeating: 0, count: SpectrumAnalyzer.bandCount)

    init?() {
        guard let setup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2)) else { return nil }
        self.setup = setup
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: Self.size, isHalfWindow: false)
        history.reserveCapacity(Self.size * 2)
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    /// Returns a new frame about 30 times a second, nil in between.
    func feed(_ samples: UnsafeBufferPointer<Float>, rate: Double) -> SpectrumFrame? {
        if rate != self.rate { configure(rate: rate) }
        history.append(contentsOf: samples)
        if history.count > Self.size { history.removeFirst(history.count - Self.size) }
        sinceLastFrame += samples.count
        let hop = Int(rate / Self.framesPerSecond)
        guard history.count == Self.size, sinceLastFrame >= hop else { return nil }
        sinceLastFrame = 0
        return analyze()
    }

    private func configure(rate: Double) {
        self.rate = rate
        let binHz = rate / Double(Self.size)
        let high = min(Self.highHz, rate / 2 * 0.95)
        let ratio = pow(high / Self.lowHz, 1 / Double(Self.bandCount))
        bandBins = (0..<Self.bandCount).map { i in
            let lo = Self.lowHz * pow(ratio, Double(i))
            let hi = lo * ratio
            let low = max(1, Int(lo / binHz))
            let center = sqrt(lo * hi)
            return (low, max(low + 1, Int(hi / binHz)), Self.tiltPerOctave * Float(log2(center / 1000)))
        }
    }

    private func analyze() -> SpectrumFrame {
        let half = Self.size / 2
        let windowed = vDSP.multiply(history, window)
        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        var power = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(half))
            }
        }

        // zrip returns twice the DFT, and a Hann window halves a full-scale sine: amplitude = sqrt(power) / (N/2).
        let reference = 20 * log10(Float(half))
        for (i, band) in bandBins.enumerated() {
            let top = min(band.high, half)
            let loudest = band.low < top ? power[band.low..<top].max() ?? 0 : 0
            let db = 10 * log10(max(loudest, 1e-12)) - reference + band.tilt
            let target = max(0, min(1, (db - Self.floorDB) / (Self.ceilingDB - Self.floorDB)))
            // Quick to rise, slow to fall, like a hardware analyzer.
            levels[i] = target > levels[i] ? levels[i] + (target - levels[i]) * 0.6 : max(target, levels[i] - Self.fall)
            if levels[i] >= peaks[i] {
                peaks[i] = levels[i]
                holds[i] = Self.peakHoldFrames
            } else if holds[i] > 0 {
                holds[i] -= 1
            } else {
                peaks[i] = max(levels[i], peaks[i] - Self.peakFall)
            }
        }
        return SpectrumFrame(levels: levels, peaks: peaks)
    }
}
