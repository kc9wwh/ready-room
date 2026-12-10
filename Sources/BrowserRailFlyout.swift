import AppKit
import SwiftUI

@MainActor
final class BrowserRailState: ObservableObject, FlyoutAnimating {
    @Published var phase = FlyoutPhase.closed
    @Published var focused = false
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1
    /// The window's grow animation has finished. The page attaches only then: under the grow mask or a
    /// fading-in frame it would never draw (see `BrowserPageGate`).
    @Published var pageReady = false
    /// HIDE in the top bar; set by the flyout.
    var onHide: (() -> Void)?
}

/// The web rail (v1): a mini browser growing out of the column's WEB row. Hiding it keeps its tabs, so a
/// Slack or Gmail tab is where it was next time. Window, levels and animation are the shared `FlyoutWindow`.
@MainActor
final class BrowserRailFlyout {
    private let model: Model
    private let store: BrowserStore
    let state = BrowserRailState()
    private let window: FlyoutWindow
    /// A close or reopen makes an earlier open's settle callback stale.
    private var showGeneration = 0

    var isOpen: Bool { window.isOpen }

    init(model: Model, store: BrowserStore) {
        self.model = model
        self.store = store
        window = FlyoutWindow(state: state, content: BrowserRailRoot(model: model, store: store, state: state),
                              glass: BrowserRailRoot(model: model, store: store, state: state, layer: .underlay))
        window.onCancel = { [weak self] in self?.hide() }
        window.onDisplaced = { [weak self] in self?.hide() }
        state.onHide = { [weak self] in self?.hide() }
    }

    /// The WEB pill: out, or back in.
    func toggle(anchorY: CGFloat, on screen: NSScreen) {
        if isOpen { hide() } else { show(anchorY: anchorY, on: screen) }
    }

    func show(anchorY: CGFloat, on screen: NSScreen) {
        relayout(anchorY: anchorY, on: screen)
        store.restoreRailPages()
        showGeneration += 1
        let generation = showGeneration
        window.open(focus: true) { [weak self] in
            guard let self, self.showGeneration == generation else { return }
            // One turn later: the grow mask's animation has committed its final frame.
            DispatchQueue.main.async {
                guard self.showGeneration == generation else { return }
                self.state.pageReady = true
            }
            guard self.store.rail.isEmpty else { return }
            self.store.focusAddress(in: .rail)
        }
    }

    func hide() {
        showGeneration += 1
        if store.library == .rail { store.library = nil }
        state.pageReady = false
        window.close()
    }

    /// Puts the panel right of the column, level with the WEB row, in the flyout window's top-down points.
    func relayout(anchorY: CGFloat, on screen: NSScreen) {
        let s = CGFloat(model.cfg.scale)
        let columnMaxX = screen.frame.minX + CGFloat(model.cfg.left) + CGFloat(model.cfg.width) * s
        let win = window.cover(from: columnMaxX, on: screen)
        let panel = BrowserRailGeometry.panel(columnMaxX: columnMaxX, anchorY: anchorY, visible: screen.visibleFrame,
                                              scale: s)
        state.scale = s
        state.anchorY = win.maxY - anchorY
        state.panelRect = CGRect(x: panel.minX - win.minX, y: win.maxY - panel.maxY, width: panel.width,
                                 height: panel.height)
    }
}

struct BrowserRailRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var store: BrowserStore
    @ObservedObject var state: BrowserRailState
    var layer = GlassLayer.content

    var body: some View {
        GeometryReader { _ in
            let s = state.scale
            let r = state.panelRect
            let open = state.phase == .open
            let page = BrowserRailGeometry.pageRect(frame: CGSize(width: r.width / s, height: r.height / s))
            let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: FlyoutWindow.connector)
            ZStack(alignment: .topLeading) {
                Color.clear
                ZStack(alignment: .topLeading) {
                    BrowserRailFrame(model: model, store: store, arm: arm, contentShown: open) {
                        state.onHide?()
                    }
                    .flyoutScaled(size: r.size, scale: s)
                    if layer != .underlay,
                       BrowserPageGate.canHost(open: state.pageReady, libraryOut: store.library == .rail) {
                        BrowserPage(theme: model.theme, engine: store.pageEngine(store.rail.active, in: .rail),
                                    tab: store.rail.active)
                            .frame(width: page.width * s, height: page.height * s)
                            // Clear of the bottom elbow's inner curve.
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 6 * s, bottomLeadingRadius: 24 * s,
                                                              bottomTrailingRadius: 4 * s, topTrailingRadius: 4 * s))
                            .offset(x: page.minX * s, y: page.minY * s)
                    }
                    if layer != .underlay {
                        BrowserShortcuts(store: store, window: .rail)
                    }
                }
                .frame(width: r.width, height: r.height, alignment: .topLeading)
                .modifier(FlyoutGrow(phase: state.phase, rect: r, anchorY: state.anchorY, scale: s))
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }
}

/// The browser's keys while its window has focus: ⌘L address, ⌘T new tab, ⌘W close tab, ⌘R reload,
/// ⌘[ and ⌘] back and forward, ⌘1-9 launchers on the rail and tabs in the drawer.
struct BrowserShortcuts: View {
    let store: BrowserStore
    let window: BrowserWindowKind

    var body: some View {
        ZStack {
            key("l") { store.focusAddress(in: window) }
            key("t") { store.open(nil, in: window) }
            key("w") { store.closeActive(in: window) }
            key("r") { store.reload(in: window) }
            key("[") { store.back(in: window) }
            key("]") { store.forward(in: window) }
            ForEach(1..<10) { n in
                key(KeyEquivalent(Character(String(n)))) { store.select(numbered: n, in: window) }
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
    }

    private func key(_ k: KeyEquivalent, _ action: @escaping () -> Void) -> some View {
        Button("", action: action).keyboardShortcut(k, modifiers: .command)
    }
}
