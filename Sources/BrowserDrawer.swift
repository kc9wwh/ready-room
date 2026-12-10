import AppKit
import Combine
import SwiftUI

// The v2 drawer: a full browser that drops from the top center of the screen, and the handle it hangs from
// while it's put away. Unlike the flyouts it's an ordinary window: it takes the keyboard, sits among the
// other apps' windows and stays put until retracted. It shares the rail's store, so one profile serves both.

@MainActor
final class BrowserDrawerState: ObservableObject, FlyoutAnimating {
    @Published var phase = FlyoutPhase.closed
    @Published var focused = false
    /// The drop animation has finished. The page attaches only then: under the drop mask or a fading-in
    /// frame it would never draw (see `BrowserPageGate`).
    @Published var pageReady = false
    /// The notch in the drawer's own x, when its top bar runs past one.
    @Published var notchGap: ClosedRange<CGFloat>?
    /// "⌃⌥B", for the handle; nil when the key couldn't be registered.
    @Published var hotkey: String?
    var onRetract: (() -> Void)?
    var onToggle: (() -> Void)?
}

/// The drawer's window: takes the keyboard like any app window; Esc retracts it.
final class BrowserDrawerWindow: NSWindow {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

@MainActor
final class BrowserDrawer: NSObject, NSWindowDelegate {
    static let dropDuration = 0.3
    static let barDuration = 0.12

    private let model: Model
    private let store: BrowserStore
    let state = BrowserDrawerState()
    private let window: BrowserDrawerWindow
    private let handle: NSPanel
    private var watch: AnyCancellable?
    private(set) var isOpen = false
    private var closing: DispatchWorkItem?
    /// A retract or reopen makes an earlier open's settle callback stale.
    private var showGeneration = 0

    init(model: Model, store: BrowserStore) {
        self.model = model
        self.store = store
        window = BrowserDrawerWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.borderless],
                                     backing: .buffered, defer: true)
        handle = makeDesktopOverlayPanel(size: BrowserDrawerGeometry.handleSize,
                                         content: BrowserDrawerHandle(model: model, store: store, state: state))
        super.init()
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.level = .normal
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        window.onCancel = { [weak self] in self?.retract() }
        window.contentView = FirstClickHostingView(rootView: BrowserDrawerRoot(model: model, store: store, state: state))
        state.onRetract = { [weak self] in self?.retract() }
        state.onToggle = { [weak self] in self?.toggle() }
        watch = model.$cfg.map(\.browser.enabled).removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.place() }
        }
        // A display added, removed or rearranged: the pod and the handle follow it.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.place() }
        }
    }

    /// The hot key, the handle and the menu.
    func toggle() { isOpen ? retract() : show() }

    /// Drops the drawer on the screen under the pointer: the top bar first, then the pod.
    ///
    /// Ready Room stays an accessory app while the drawer is open. Switching to `.regular` for it would
    /// flash a Dock icon and a menu bar in and out each time the drawer drops, for a window that is mostly
    /// driven by a global hotkey; the drawer still takes the keyboard because the app activates and the
    /// window can become key. ⌘-Tab doesn't list it, as with every other surface here.
    func show() {
        closing?.cancel()
        closing = nil
        guard let screen = screenUnderPointer() else { return }
        showGeneration += 1
        let generation = showGeneration
        layout(on: screen)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if isOpen { return }
        isOpen = true
        state.phase = .closed
        withAnimation(.easeOut(duration: Self.barDuration)) { state.phase = .bar }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.barDuration) { [weak self] in
            guard let self, self.isOpen else { return }
            withAnimation(.easeOut(duration: Self.dropDuration)) { self.state.phase = .open }
            if self.store.drawer.isEmpty { self.store.focusAddress(in: .drawer) }
        }
        // After the drop and the frame's fade-in: the page must not attach while either is still at 0.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.barDuration + Self.dropDuration + 0.3) { [weak self] in
            guard let self, self.showGeneration == generation, self.isOpen else { return }
            self.state.pageReady = true
        }
    }

    /// Lifts the pod back into its top bar, then away. Tabs stay open.
    func retract() {
        guard isOpen else { return }
        isOpen = false
        showGeneration += 1
        state.pageReady = false
        if store.library == .drawer { store.library = nil }
        withAnimation(.easeIn(duration: Self.dropDuration)) { state.phase = .bar }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isOpen else { return }
            withAnimation(.easeIn(duration: Self.barDuration)) { self.state.phase = .closed }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.barDuration) { [weak self] in
                guard let self, !self.isOpen else { return }
                self.window.orderOut(nil)
            }
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dropDuration, execute: work)
    }

    /// Puts the handle at the top center of the column's screen; called when screens or settings change.
    func place() {
        guard model.showBrowser, let screen = columnScreen() else {
            handle.orderOut(nil)
            if isOpen { retract() }
            return
        }
        handle.setFrame(BrowserDrawerGeometry.handleRect(Self.browserScreen(screen)), display: true)
        handle.orderFrontRegardless()
        if isOpen, let current = window.screen ?? columnScreen() ?? NSScreen.screens.first {
            layout(on: current)
        }
    }

    private func layout(on screen: NSScreen) {
        let s = Self.browserScreen(screen)
        let rect = BrowserDrawerGeometry.drawerRect(s)
        let m = Reveal.margin
        // Room for the shadow on the sides and below; the top sits flush with the menu bar or the screen.
        window.setFrame(NSRect(x: rect.minX - m, y: rect.minY - m, width: rect.width + 2 * m, height: rect.height + m),
                        display: true)
        state.notchGap = BrowserDrawerGeometry.notchGap(in: rect, s)
    }

    private func columnScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }
        return screens[min(max(model.cfg.screen, 0), screens.count - 1)]
    }

    private func screenUnderPointer() -> NSScreen? {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(p) } ?? columnScreen()
    }

    static func browserScreen(_ s: NSScreen) -> BrowserScreen {
        BrowserScreen(frame: s.frame, visible: s.visibleFrame, safeTop: s.safeAreaInsets.top,
                      auxLeft: s.auxiliaryTopLeftArea, auxRight: s.auxiliaryTopRightArea)
    }

    func windowDidBecomeKey(_ notification: Notification) { state.focused = true }
    func windowDidResignKey(_ notification: Notification) { state.focused = false }
}

/// The drawer in its window: the frame dropping from the top, the shadow's room around it.
struct BrowserDrawerRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var store: BrowserStore
    @ObservedObject var state: BrowserDrawerState

    var body: some View {
        GeometryReader { g in
            let m = Reveal.margin
            let size = CGSize(width: max(0, g.size.width - 2 * m), height: max(0, g.size.height - m))
            let shown: CGFloat = state.phase == .open ? size.height + m : state.phase == .bar ? LCARSSpec.bar + m : 0
            ZStack(alignment: .topLeading) {
                BrowserDrawerFrame(model: model, store: store, notchGap: state.notchGap,
                                   contentShown: state.phase == .open, pageShown: state.pageReady) { state.onRetract?() }
                    .frame(width: size.width, height: size.height)
                    .offset(x: m)
                BrowserShortcuts(store: store, window: .drawer)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            // Drops from its top bar: the mask grows downward.
            .mask(alignment: .top) { Rectangle().frame(height: shown) }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// The handle at the top center while the drawer is away: an amber tab saying how many tabs wait, and its key.
struct BrowserDrawerHandle: View {
    @ObservedObject var model: Model
    @ObservedObject var store: BrowserStore
    @ObservedObject var state: BrowserDrawerState

    var body: some View {
        let t = model.theme
        let hex = t.hexValue("warn")
        let open = state.phase != .closed
        Button { state.onToggle?() } label: {
            HStack(spacing: 8) {
                Text(BrowserDrawerGeometry.handleTitle(tabs: store.drawer.tabs.count, open: open))
                    .font(lfont(13, 700)).tracking(0.78)
                if let key = state.hotkey {
                    Text(key).font(lfont(11, 600)).tracking(0.6).opacity(0.75)
                }
            }
            .lineLimit(1)
            .foregroundColor(t.outline ? Color(hex: hex) : t.r2Ink(onHex: hex))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: LCARSSpec.capRadius,
                                               bottomTrailingRadius: LCARSSpec.capRadius, topTrailingRadius: 0)
                .fill(Color(hex: hex)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .help(open ? "Retract the browser" : "Drop the browser")
    }
}
