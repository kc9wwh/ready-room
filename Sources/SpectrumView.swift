import SwiftUI

/// Runs the Spotify audio tap while it should, and publishes the analyzer's frames on the main thread.
/// Kept apart from Model so 30 updates a second redraw only the bars, not the whole panel.
@MainActor
final class SpectrumMonitor: ObservableObject {
    @Published private(set) var frame = SpectrumFrame.silent()

    private var active = false
    private var tap: AnyObject?
    private var retry: Timer?
    private var settle: Timer?

    /// Shows a fixed frame without tapping any audio; for offline renders (tools/promo).
    func showStill(_ still: SpectrumFrame) { frame = still }

    /// A frame from another source: COMMS's own monitor shows Dax's voice as VoicePlayer plays it.
    func show(_ next: SpectrumFrame) {
        settle?.invalidate()
        settle = nil
        frame = next
    }

    /// True while Spotify is playing and the analyzer is enabled.
    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        on ? begin() : end()
    }

    private func begin() {
        settle?.invalidate()
        settle = nil
        guard #available(macOS 14.2, *) else { return }
        guard let analyzer = SpectrumAnalyzer() else { return }
        do {
            tap = try SpotifyAudioTap { [weak self] samples, rate in
                guard let frame = analyzer.feed(samples, rate: rate) else { return }
                DispatchQueue.main.async { if self?.active == true { self?.frame = frame } }
            }
        } catch {
            // Spotify only gets an audio process once it starts playing; look again shortly.
            retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.active, self.tap == nil else { return }
                    self.begin()
                }
            }
        }
    }

    private func end() {
        retry?.invalidate()
        retry = nil
        if #available(macOS 14.2, *) { (tap as? SpotifyAudioTap)?.stop() }
        tap = nil
        settleToSilence()
    }

    /// Lets the bars fall the way they would on silence instead of blinking out.
    func settleToSilence() {
        settle?.invalidate()
        settle = Timer.scheduledTimer(withTimeInterval: 1 / SpectrumAnalyzer.framesPerSecond, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else { return timer.invalidate() }
                self.frame = self.frame.decayed()
                if self.frame.isSilent { timer.invalidate() }
            }
        }
    }
}

/// Segmented LCARS spectrum columns: steel blue body, warm top two rows, and a floating peak cap.
/// Paused, it draws one flat dim row instead of an empty grid, so the section keeps its height.
struct SpectrumBars: View {
    @ObservedObject var spectrum: SpectrumMonitor
    let theme: Theme
    var paused = false

    static let rows = 8
    static let height: CGFloat = 30

    var body: some View {
        let lit = theme("meterOk")
        let hot = theme("warn")
        let cap = theme("accent")
        let off = theme("dim").opacity(0.16)
        let info = theme("info")
        let dimGrid = theme("lineDim")
        let frame = spectrum.frame
        Canvas { ctx, size in
            let count = frame.levels.count
            guard count > 0 else { return }
            let rows = Self.rows
            let gap: CGFloat = 2
            let rowGap: CGFloat = 1.5
            let w = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            let h = (size.height - rowGap * CGFloat(rows - 1)) / CGFloat(rows)
            for i in 0..<count {
                let x = CGFloat(i) * (w + gap)
                if paused {
                    // The whole grid stays, dim, with its floor row lit faintly: paused, not empty.
                    for r in 0..<rows {
                        let y = size.height - CGFloat(r + 1) * h - CGFloat(r) * rowGap
                        let color: Color = r == 0 ? info.opacity(0.4) : dimGrid
                        ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 1),
                                 with: .color(color))
                    }
                    continue
                }
                let on = Int((frame.levels[i] * Float(rows)).rounded())
                let peak = Int((frame.peaks[i] * Float(rows)).rounded()) - 1
                for r in 0..<rows {
                    let y = size.height - CGFloat(r + 1) * h - CGFloat(r) * rowGap
                    let color: Color = r < on ? (r >= rows - 2 ? hot : lit) : (r == peak ? cap : off)
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 1), with: .color(color))
                }
            }
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }
}
