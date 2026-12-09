import AppKit
import Combine
import SwiftUI

// The panel lets every click through, so the AUDIO / VIDEO / DECK tabs it draws on the MEDIA rail get a
// small window of their own laid over them. It holds the real buttons: the panel already draws the tab
// panels, and drawing them again here would double the text and its shadow.

struct MediaTabs: View {
    @ObservedObject var model: Model
    let onDeck: () -> Void

    var body: some View {
        let s = CGFloat(model.cfg.scale)
        VStack(spacing: MediaSection.gap * s) {
            ForEach(MediaSection.tabs(media: model.cfg.media), id: \.self) { tab in
                Button { perform(MediaSection.tabAction(tab)) } label: {
                    clickCatcher.contentShape(Rectangle())
                }
                .buttonStyle(PressDim())
                .frame(maxWidth: .infinity)
                .frame(height: MediaSection.tabHeight * s)
                .help(tab.help)
                .accessibilityLabel(tab.label)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func perform(_ action: MediaTabAction) {
        switch action {
        case .show(let mode): model.setMedia(mode)
        case .deck: onDeck()
        }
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
        panel = makeDesktopOverlayPanel(size: CGSize(width: LCARSSpec.railColumn,
                                                    height: MediaSection.tabsHeight(3)),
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
        // DECK is the last tab; its center is measured down from the stack's top.
        deckCenterY = model.cfg.media == .video
            ? screenFrame.maxY - MediaSection.tabCenter(MediaSection.tabs(media: .video).count - 1) * s
            : nil
        panel.orderFrontRegardless()
        onMove?()
    }
}
