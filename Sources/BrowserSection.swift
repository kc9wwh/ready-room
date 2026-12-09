import AppKit
import Combine
import SwiftUI

// The column's WEB section. Like COMMS, the panel only leaves a gap; the WEB pill and its status line are
// drawn in a small click-taking window over it. The web rail (v1) grows out of the WEB pill.

enum BrowserSectionMetrics {
    static let height: CGFloat = 24
    static let pillWidth: CGFloat = 64
    /// Where the bridge leaves the WEB pill, from the slot's left edge.
    static let barStart: CGFloat = 30
}

/// Reports where the WEB section left room for its row.
struct BrowserSlotFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

/// The empty, correctly sized gap in the panel.
struct BrowserSlot: View {
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: BrowserSectionMetrics.height)
            .background(GeometryReader { g in
                Color.clear.preference(key: BrowserSlotFrame.self, value: g.frame(in: .named(RootView.space)))
            })
    }
}

/// The WEB pill, then the rail's tab count and the page it shows.
struct BrowserRow: View {
    @ObservedObject var model: Model
    @ObservedObject var store: BrowserStore
    @ObservedObject var rail: BrowserRailState
    let onTap: () -> Void

    var body: some View {
        let t = model.theme
        let out = rail.phase != .closed
        HStack(spacing: 8) {
            LPill(theme: t, label: "WEB", role: out ? "pillNow" : "pillNext", lit: true, height: 21,
                  width: BrowserSectionMetrics.pillWidth, action: onTap)
                .help(out ? "Hide the web rail" : "Open the web rail")
            Button(action: onTap) {
                Text(status).font(lfont(14)).tracking(0.8).lineLimit(1).truncationMode(.tail)
                    .foregroundColor(store.rail.isEmpty ? t("dim") : t("text"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .opacity(out ? 0 : 1)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressDim())
        }
        .frame(height: BrowserSectionMetrics.height)
        .modifier(Halo())
        .background(alignment: .topLeading) { connector(t, out: out) }
        .background(clickCatcher)
    }

    /// "03 TABS · SLACK", or STANDING BY with none open.
    private var status: String {
        let tabs = store.rail
        guard let active = tabs.active else { return "WEB STANDING BY" }
        return String(format: "%02d TABS · ", tabs.tabs.count) + BrowserAddress.label(active)
    }

    /// The bridge to the rail, from inside the WEB pill to the slot's right edge.
    private func connector(_ t: Theme, out: Bool) -> some View {
        GeometryReader { g in
            let start = BrowserSectionMetrics.barStart
            Rectangle().fill(t("pillNow"))
                .frame(width: out ? max(0, g.size.width - start + 4) : 0, height: FlyoutWindow.barHeight)
                .modifier(Raised())
                .offset(x: start, y: (BrowserSectionMetrics.height - FlyoutWindow.barHeight) / 2)
        }
    }
}

/// The row at the panel's scale, sized to the slot, with room for shadows except on the right.
struct ScaledBrowserRow: View {
    @ObservedObject var model: Model
    let store: BrowserStore
    let rail: BrowserRailState
    let onTap: () -> Void

    var body: some View {
        let s = CGFloat(model.cfg.scale)
        let w = model.browserSlotFrame?.width ?? 0
        let h = BrowserSectionMetrics.height
        let pad = TodoMetrics.shadowRoom
        BrowserRow(model: model, store: store, rail: rail, onTap: onTap)
            .frame(width: w, height: h)
            .padding(.leading, pad).padding(.vertical, pad)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: (w + pad) * s, height: (h + pad * 2) * s, alignment: .topLeading)
    }
}

/// Keeps the WEB row's window over the gap in the panel, and tells the rail where the row is.
@MainActor
final class BrowserSlotWindow {
    private let model: Model
    private let panel: NSPanel
    private var watch: AnyCancellable?
    weak var host: NSWindow?
    /// The row moved: the rail follows.
    var onMove: (() -> Void)?

    init(model: Model, store: BrowserStore, rail: BrowserRailState, onTap: @escaping () -> Void) {
        self.model = model
        panel = makeDesktopOverlayPanel(size: CGSize(width: 300, height: BrowserSectionMetrics.height),
                                        content: ScaledBrowserRow(model: model, store: store, rail: rail, onTap: onTap))
        // @Published fires before the value is stored, so use the value handed over, on the next turn.
        watch = model.$browserSlotFrame.removeDuplicates().sink { [weak self] frame in
            DispatchQueue.main.async { self?.place(frame) }
        }
    }

    func place() { place(model.browserSlotFrame) }

    private func place(_ slot: CGRect?) {
        guard let host, let slot, model.showBrowser else {
            panel.orderOut(nil)
            onMove?()
            return
        }
        let s = CGFloat(model.cfg.scale)
        let h = host.frame
        let pad = TodoMetrics.shadowRoom * s
        let rowH = BrowserSectionMetrics.height
        panel.setFrame(NSRect(x: h.minX + slot.minX * s - pad, y: h.maxY - (slot.minY + rowH) * s - pad,
                              width: slot.width * s + pad, height: rowH * s + pad * 2), display: true)
        panel.orderFrontRegardless()
        onMove?()
    }

    /// The row's middle on screen, for the rail's bridge; nil while WEB is hidden.
    var anchorY: CGFloat? { panel.isVisible ? panel.frame.midY : nil }
    var screen: NSScreen? { panel.screen ?? host?.screen }
}
