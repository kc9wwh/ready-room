import AppKit
import Combine
import SwiftUI

// The panel ignores every click so it never gets in the way, which also means it can't hold a button.
// The audio buttons live in a small window of their own, just above the desktop icons, laid exactly over
// the gap the AUDIO section leaves for them. It's shown only while that section is.

/// Reports where the AUDIO section left room for the buttons.
struct AudioControlsFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

/// The empty, correctly sized gap in the panel.
struct AudioControlsSlot: View {
    var body: some View {
        Color.clear
            .frame(width: AudioControls.size.width, height: AudioControls.size.height)
            .background(GeometryReader { g in
                Color.clear.preference(key: AudioControlsFrame.self, value: g.frame(in: .named(RootView.space)))
            })
    }
}

/// ⏮ ⏯ ⏭ as one segmented LCARS pill.
struct AudioControls: View {
    @ObservedObject var model: Model

    static let buttonWidth: CGFloat = 34
    static let spacing: CGFloat = 3
    static let size = CGSize(width: buttonWidth * 3 + spacing * 2, height: 22)

    var body: some View {
        let t = model.theme
        let playing = model.spotify?.state == .playing
        HStack(spacing: AudioControls.spacing) {
            button("backward.fill", "Previous track", .previous, hex: t.hexValue("pill"), left: true, t: t)
            button(playing ? "pause.fill" : "play.fill", playing ? "Pause" : "Play", .playPause,
                   hex: t.hexValue(playing ? "pillNow" : "pillNext"), t: t)
            button("forward.fill", "Next track", .next, hex: t.hexValue("pill"), right: true, t: t)
        }
        .frame(width: AudioControls.size.width, height: AudioControls.size.height)
    }

    private func button(_ symbol: String, _ label: String, _ command: SpotifyCommand, hex: String,
                        left: Bool = false, right: Bool = false, t: Theme) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: left ? 11 : 3, bottomLeadingRadius: left ? 11 : 3,
                                           bottomTrailingRadius: right ? 11 : 3, topTrailingRadius: right ? 11 : 3)
        return Button { model.spotifyCommand(command) } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .frame(width: AudioControls.buttonWidth, height: AudioControls.size.height)
                .surface(t, hex, shape)
                // Nearly invisible backing so the outline theme's hollow pills still catch clicks:
                // the window server passes clicks through fully transparent pixels.
                .background(shape.fill(Color.black.opacity(0.02)))
                .contentShape(shape)
        }
        .buttonStyle(PressDim())
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Dims a button while it's held down.
struct PressDim: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// The controls at the panel's `layout.scale`.
struct ScaledAudioControls: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = CGFloat(model.cfg.scale)
        AudioControls(model: model)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: AudioControls.size.width * s, height: AudioControls.size.height * s, alignment: .topLeading)
    }
}

/// Takes the first click even though Ready Room is never the active app.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Keeps the buttons' window over the gap in the panel.
@MainActor
final class AudioControlsWindow {
    private let model: Model
    private let panel: NSPanel
    private var watch: AnyCancellable?
    weak var host: NSWindow?

    init(model: Model) {
        self.model = model
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: AudioControls.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.isReleasedWhenClosed = false
        // Above the desktop icons, or Finder's desktop would take the clicks; still below every normal window.
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        p.contentView = FirstClickHostingView(rootView: ScaledAudioControls(model: model))
        panel = p
        // @Published fires before the value is stored, so use the value handed over, on the next turn.
        watch = model.$audioControlsFrame.removeDuplicates().sink { [weak self] frame in
            DispatchQueue.main.async { self?.place(frame) }
        }
    }

    /// Call after the panel window moves or the scale changes.
    func place() { place(model.audioControlsFrame) }

    private func place(_ slot: CGRect?) {
        guard let host, let slot, model.showSpotify else {
            panel.orderOut(nil)
            return
        }
        let s = CGFloat(model.cfg.scale)
        let h = host.frame
        // Panel coordinates run top-down; screen coordinates run bottom-up.
        panel.setFrame(NSRect(x: h.minX + slot.minX * s, y: h.maxY - slot.maxY * s,
                              width: slot.width * s, height: slot.height * s), display: true)
        panel.orderFrontRegardless()
    }
}
