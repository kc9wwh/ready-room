import AppKit
import Combine
import SwiftUI
import WebKit

// VIDEO: Plex Web in a window of its own, laid over the gap the MEDIA section leaves (VideoSlot), the way the
// audio buttons sit over theirs. It takes the keyboard, so it follows the flyouts' level rule: floating while
// it has the keyboard, otherwise on the desktop. See .claude/skills/lcars-overlay-windows/SKILL.md.

/// A web view that takes the first click and the keyboard with it, though Ready Room is never the active app.
final class ViewscreenWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        NSApp.activate()
        window?.makeKey()
        super.mouseDown(with: event)
    }
}

@MainActor
final class VideoWindow: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    private let model: Model
    private var panel: FlyoutPanel!
    private let container = NSView()
    private var web: ViewscreenWebView?
    private var loaded: URL?
    private var ducked = false
    private var watch: AnyCancellable?
    weak var host: NSWindow?

    init(model: Model) {
        self.model = model
        super.init()
        panel = makeFlyoutPanel(width: 300, content: EmptyView(), delegate: self) { [weak self] in self?.applyLevel() }
        // Plex's sign-in can move focus to a password manager; NSPanel would hide itself then.
        panel.hidesOnDeactivate = false
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        panel.contentView = container
        // @Published fires before the value is stored, so use the values handed over, on the next turn.
        watch = Publishers.CombineLatest(model.$videoSlotFrame.removeDuplicates(), model.$cfg).sink { [weak self] frame, cfg in
            DispatchQueue.main.async { self?.place(frame, cfg: cfg) }
        }
    }

    /// Call after the panel window moves or the scale changes.
    func place() { place(model.videoSlotFrame, cfg: model.cfg) }

    private func place(_ slot: CGRect?, cfg: AppConfig) {
        guard let host, let slot, cfg.media == .video else {
            hide()
            return
        }
        let s = CGFloat(cfg.scale)
        let h = host.frame
        // Panel coordinates run top-down; screen coordinates run bottom-up.
        let frame = NSRect(x: h.minX + slot.minX * s, y: h.maxY - slot.maxY * s, width: slot.width * s, height: slot.height * s)
        let web = webView()
        if loaded != cfg.plexURL {
            loaded = cfg.plexURL
            web.load(URLRequest(url: cfg.plexURL))
        }
        panel.setFrame(frame, display: true)
        container.layer?.cornerRadius = 6 * s
        web.frame = container.bounds
        web.pageZoom = PlexWeb.zoom(width: frame.width)
        if !panel.isVisible { panel.orderFrontRegardless() }
        applyLevel()
    }

    /// Put away: restore ducked volume and pause Plex so it doesn't keep playing unseen, keeping sign-in.
    private func hide() {
        guard panel.isVisible else { return }
        if ducked {
            ducked = false
            web?.evaluateJavaScript(MediaDuck.plexRestoreScript)
        }
        web?.evaluateJavaScript(PlexWeb.pauseScript)
        panel.orderOut(nil)
    }

    /// Lowers Plex Web media volume during a COMMS turn and restores it afterward.
    func setDucked(_ on: Bool, factor: Double = MediaDuck.defaultVolume) {
        if on {
            guard let web, MediaDuck.clamp(factor) < 1 else { return }
            ducked = true
            web.evaluateJavaScript(MediaDuck.plexDuckScript(factor: factor))
        } else {
            guard ducked else { return }
            ducked = false
            web?.evaluateJavaScript(MediaDuck.plexRestoreScript)
        }
    }

    private func webView() -> ViewscreenWebView {
        if let web { return web }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()   // persistent, so Plex stays signed in across relaunches
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.isElementFullscreenEnabled = true
        // Plex Web sniffs the browser; with the Safari token it plays HEVC and repackages MKV as it does for Safari.
        cfg.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        let w = ViewscreenWebView(frame: container.bounds, configuration: cfg)
        w.autoresizingMask = [.width, .height]
        w.navigationDelegate = self
        w.uiDelegate = self
        container.addSubview(w)
        web = w
        return w
    }

    // MARK: Level

    private func applyLevel() {
        let current: OverlayLevel = panel.level == OverlayLevel.floating.windowLevel ? .floating : .desktop
        let d = OverlayLevel.decide(focused: NSApp.isActive && panel.isKeyWindow, floats: false,
                                    shown: panel.isVisible, visible: panel.isVisible, current: current)
        panel.level = d.level.windowLevel
        if d.raise { panel.orderFrontRegardless() }
    }

    func windowDidBecomeKey(_ notification: Notification) { applyLevel() }
    func windowDidResignKey(_ notification: Notification) { applyLevel() }

    // MARK: Web

    /// Plex opens sign-in (Google, Apple) in pop-ups; keep them in this view so the flow completes.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(navigationAction.request)
        return nil
    }

    /// A sign-in page closes itself when it's done; we hosted it in this view, so go back to Plex.
    func webViewDidClose(_ webView: WKWebView) {
        webView.load(URLRequest(url: model.cfg.plexURL))
    }
}
