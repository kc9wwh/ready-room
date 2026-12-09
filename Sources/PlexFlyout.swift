import AppKit
import Combine
import SwiftUI

// The On Deck library flyout: grows out of the DECK tab under MEDIA (or the Media menu) using the shared
// FlyoutWindow + TodoPanelFrame pattern. Selecting an episode or movie navigates VideoWindow directly to it.

@MainActor
final class PlexFlyoutState: ObservableObject, FlyoutAnimating {
    @Published var isOpen = false
    @Published var drawn = false
    @Published var phase = FlyoutPhase.closed
    @Published var focused = false
    /// The search field has the caret, so its underline lights.
    @Published var searchFocused = false
    // Layout, in the flyout window's own coordinates (top-left origin), already scaled.
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1

    func toggle() { isOpen.toggle() }
    func open() { isOpen = true }
    func close() { isOpen = false }
}

@MainActor
final class PlexFlyoutWindow {
    private let model: Model
    private let library: PlexLibraryModel
    private let state: PlexFlyoutState
    private let tabs: MediaTabsWindow
    private let window: FlyoutWindow
    private var watch: AnyCancellable?
    private var shown = false
    weak var host: NSWindow?

    var onSelectItem: ((String, String) -> Void)?

    static let panelSize = CGSize(width: 380, height: 440)

    init(model: Model, library: PlexLibraryModel, state: PlexFlyoutState, tabs: MediaTabsWindow) {
        self.model = model
        self.library = library
        self.state = state
        self.tabs = tabs
        var selectProxy: ((String, String) -> Void)?
        let select: (String, String) -> Void = { serverID, ratingKey in selectProxy?(serverID, ratingKey) }
        window = FlyoutWindow(
            state: state,
            content: PlexFlyoutRoot(model: model, library: library, state: state, onSelect: select),
            glass: PlexFlyoutRoot(model: model, library: library, state: state, layer: .underlay, onSelect: select)
        )
        selectProxy = { [weak self] serverID, ratingKey in
            self?.state.close()
            self?.onSelectItem?(serverID, ratingKey)
        }
        window.onCancel = { [weak state] in state?.close() }
        window.onDisplaced = { [weak state] in state?.close() }

        watch = state.$isOpen.removeDuplicates().sink { [weak self] open in
            DispatchQueue.main.async { self?.show(open) }
        }
    }

    private func show(_ open: Bool) {
        model.deckOpen = open
        guard open else {
            guard shown else { return }
            shown = false
            library.cancelSignIn()
            window.close { [weak self] in
                self?.state.drawn = false
            }
            return
        }
        library.loadIfNeeded()
        shown = true
        state.drawn = true
        relayout()
        window.open(focus: true)
    }

    func relayout() {
        guard shown, let hostFrame = host?.frame,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(hostFrame) }) ?? NSScreen.main else { return }
        let s = CGFloat(model.cfg.scale)
        let win = window.cover(from: hostFrame.maxX, on: screen)
        let anchor = tabs.deckCenterY ?? tabs.frame?.midY ?? (hostFrame.minY + 120 * s)
        let size = CGSize(width: Self.panelSize.width * s, height: Self.panelSize.height * s)
        let rect = TodoGeometry.detailRect(anchorY: anchor, x: win.minX + FlyoutWindow.connector * s, size: size, bounds: win)
        state.scale = s
        state.anchorY = win.maxY - anchor
        state.panelRect = CGRect(x: rect.minX - win.minX, y: win.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}
