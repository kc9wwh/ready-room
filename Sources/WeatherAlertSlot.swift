import AppKit
import Combine
import SwiftUI

// ATMOS draws its own alert line on the click-through desktop panel. When NWS alerts are active, this
// overlay places an invisible clickCatcher window directly over that line so clicking it toggles the
// weather bulletin flyout without redrawing text or doubling its shadow.

/// Reports where ATMOS drew an active weather alert line, in `RootView.space`.
struct AtmosAlertFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

/// Click-only target laid over the ATMOS alert line; no visible fill or text.
struct WeatherAlertHitTarget: View {
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            clickCatcher
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .help("Open weather bulletin")
        .accessibilityLabel("Weather bulletin")
    }
}

/// Keeps the click target over the ATMOS alert line and tells the flyout where that line sits on screen.
@MainActor
final class WeatherAlertSlotWindow {
    private let model: Model
    private let panel: NSPanel
    private var watch: AnyCancellable?
    weak var host: NSWindow?
    var onMove: (() -> Void)?
    private(set) var frame: CGRect?

    init(model: Model, onTap: @escaping () -> Void) {
        self.model = model
        panel = makeDesktopOverlayPanel(size: CGSize(width: 240, height: 18),
                                        content: WeatherAlertHitTarget(onTap: onTap))
        // @Published fires before the value is stored, so use the handed-over values on the next turn.
        watch = Publishers.CombineLatest3(
            model.$atmosAlertFrame.removeDuplicates(),
            model.$cfg,
            model.$alerts.map(\.isEmpty).removeDuplicates()
        ).sink { [weak self] frame, _, _ in
            DispatchQueue.main.async { self?.place(frame) }
        }
    }

    /// Call after the panel window moves or the scale changes.
    func place() { place(model.atmosAlertFrame) }

    private func place(_ slot: CGRect?) {
        guard let host, let slot, model.cfg.atmosEnabled, !model.alerts.isEmpty,
              slot.width > 0, slot.height > 0 else {
            frame = nil
            panel.orderOut(nil)
            onMove?()
            return
        }
        let s = CGFloat(model.cfg.scale)
        let h = host.frame
        // Panel coordinates run top-down; screen coordinates run bottom-up.
        let screenFrame = NSRect(x: h.minX + slot.minX * s, y: h.maxY - slot.maxY * s,
                                 width: slot.width * s, height: slot.height * s)
        panel.setFrame(screenFrame, display: true)
        frame = screenFrame
        panel.orderFrontRegardless()
        onMove?()
    }
}
