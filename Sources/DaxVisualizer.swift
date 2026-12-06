import SwiftUI
import Combine

/// Turns COMMS state and audio into `VizFrame`s. The 30 fps timer runs only while a surface shows a
/// visualizer and Dax is speaking, listening or working; every other time it publishes one still frame and stops.
@MainActor
final class VizDriver: ObservableObject {
    @Published private(set) var frame: VizFrame

    private let level: () -> Float
    private let spectrum: SpectrumMonitor
    private var engine = VizEngine()
    private var mode: VizMode
    private var active = false
    private var timer: Timer?
    private var watch: AnyCancellable?

    init(mode: AnyPublisher<VizMode, Never>, initial: VizMode, level: @escaping () -> Float, spectrum: SpectrumMonitor) {
        self.level = level
        self.spectrum = spectrum
        self.mode = initial
        self.frame = .still(initial)
        // @Published fires before the value is stored: use the value handed over.
        watch = mode.removeDuplicates().sink { [weak self] next in
            DispatchQueue.main.async { self?.modeChanged(next) }
        }
    }

    convenience init(comms: CommsModel, spectrum: SpectrumMonitor) {
        self.init(mode: comms.$state.map(VizMode.init).eraseToAnyPublisher(),
                  initial: VizMode(comms.state),
                  level: { [weak comms] in comms?.level ?? 0 },
                  spectrum: spectrum)
    }

    /// True while a surface shows a visualizer.
    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        reconcile()
    }

    /// Shows a fixed frame with no timer; for offline renders.
    func showStill(_ still: VizFrame) {
        stopTimer()
        frame = still
    }

    private func modeChanged(_ next: VizMode) {
        mode = next
        reconcile()
    }

    private func reconcile() {
        if active && mode.animates {
            guard timer == nil else { return }
            engine = VizEngine()
            let timer = Timer(timeInterval: 1 / SpectrumAnalyzer.framesPerSecond, repeats: true) { [weak self] t in
                MainActor.assumeIsolated {
                    guard let self else { return t.invalidate() }
                    self.tick()
                }
            }
            // Common modes, so it keeps going while LOG scrolls or a menu is open.
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else {
            stopTimer()
            let still = VizFrame.still(mode)
            if frame != still { frame = still }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let input: VizInput
        switch mode {
        case .speaking: input = VizInput(mode: mode, bands: spectrum.frame.levels, level: 0)
        case .listening: input = VizInput(mode: mode, bands: VizSignal.listeningBands(level: level()), level: level())
        default: input = VizInput(mode: mode, bands: [], level: 0)
        }
        frame = engine.step(input)
    }
}

/// Picks the visualizer for a kind and sizes it.
struct DaxVisualizer: View {
    let kind: DaxVisualizerKind
    let frame: VizFrame
    let theme: Theme
    let height: CGFloat
    var label: String? = nil

    var body: some View {
        let size = VizSignal.size(of: kind, height: height)
        let text = label ?? frame.mode.label
        Group {
            switch kind {
            case .ring: VizRing(frame: frame, theme: theme, size: size.height, label: text)
            case .bloom: VizBloom(frame: frame, theme: theme, size: size.height, label: text)
            case .mesh: VizMesh(frame: frame, theme: theme, size: size.height)
            case .scope: VizScope(frame: frame, theme: theme, size: size.height)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
