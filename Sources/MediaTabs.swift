import AppKit
import Combine
import SwiftUI

// The panel lets every click through, so the AUDIO / VIDEO / DECK tabs it draws on the MEDIA rail get a small
// window of their own laid over them. It holds only click catchers: the panel already draws the tabs, and
// drawing them again here would double the text and its shadow.

struct MediaTabs: View {
    @ObservedObject var model: Model
    let onDeck: () -> Void

    var body: some View {
        let s = CGFloat(model.cfg.scale)
        VStack(spacing: MediaSection.gap * s) {
            ForEach([MediaMode.audio, .video], id: \.self) { mode in
                clickCatcher
                    .frame(maxWidth: .infinity)
                    .frame(height: MediaSection.tabHeight * s)
                    .contentShape(Rectangle())
                    .onTapGesture { model.setMedia(mode) }
                    .help(mode == .audio ? "Show Spotify" : "Show Plex")
                    .accessibilityLabel(mode.tab)
                    .accessibilityAddTraits(.isButton)
            }
            if model.cfg.media == .video {
                clickCatcher
                    .frame(maxWidth: .infinity)
                    .frame(height: MediaSection.tabHeight * s)
                    .contentShape(Rectangle())
                    .onTapGesture { onDeck() }
                    .help("On Deck & Search")
                    .accessibilityLabel("DECK")
                    .accessibilityAddTraits(.isButton)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Keeps the tabs' window over the tabs on the rail.
@MainActor
final class MediaTabsWindow {
    private let model: Model
    private let panel: NSPanel
    private var watch: AnyCancellable?
    weak var host: NSWindow?
    var onDeck: (() -> Void)?
    var onMove: (() -> Void)?
    private(set) var frame: CGRect?
    private(set) var deckCenterY: CGFloat?

    init(model: Model) {
        self.model = model
        var deckProxy: (() -> Void)?
        panel = makeDesktopOverlayPanel(size: CGSize(width: 64, height: MediaSection.tabsHeight(2)),
                                        content: MediaTabs(model: model) { deckProxy?() })
        deckProxy = { [weak self] in self?.onDeck?() }
        // @Published fires before the value is stored, so use the values handed over, on the next turn.
        watch = Publishers.CombineLatest3(
            model.$mediaTabsFrame.removeDuplicates(),
            model.$cfg,
            model.$mediaExpansion.map { $0 > 0 }.removeDuplicates()
        ).sink { [weak self] frame, _, _ in
            DispatchQueue.main.async { self?.place(frame) }
        }
    }

    /// Call after the panel window moves or the scale changes.
    func place() { place(model.mediaTabsFrame) }

    private func place(_ slot: CGRect?) {
        guard let host, let slot, model.showMedia else {
            frame = nil
            deckCenterY = nil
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
        deckCenterY = model.cfg.media == .video ? (screenFrame.minY + (MediaSection.tabHeight / 2) * s) : nil
        panel.orderFrontRegardless()
        onMove?()
    }
}
