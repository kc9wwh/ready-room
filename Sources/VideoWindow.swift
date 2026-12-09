import AppKit
import Combine
import SwiftUI
import WebKit

// VIDEO: Plex Web in a window of its own, laid flush over the gap the MEDIA section leaves (VideoSlot).
// It takes the keyboard, so it follows the flyouts' level rule: floating while it has the keyboard,
// otherwise on the desktop. A CAShapeLayer shutter mask grows and shrinks it alongside MEDIA's height
// and hugs the elbow's 44 pt inner corner at the bottom-left. See .claude/skills/lcars-overlay-windows/SKILL.md.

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
    private let maskLayer = CAShapeLayer()
    private var web: ViewscreenWebView?
    private var loaded: URL?
    private var pendingItemURL: URL?
    private var ducked = false
    private var pausedForHide = false
    private var watch: AnyCancellable?
    private var fullscreenWatch: NSKeyValueObservation?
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
        container.layer?.mask = maskLayer
        panel.contentView = container
        // @Published fires before the value is stored, so use the values handed over, on the next turn.
        watch = Publishers.CombineLatest3(model.$videoSlotFrame.removeDuplicates(), model.$cfg, model.$mediaExpansion)
            .sink { [weak self] frame, cfg, expansion in
                DispatchQueue.main.async { self?.place(frame, cfg: cfg, expansion: expansion) }
            }
    }

    /// Call after the panel window moves or the scale changes.
    func place() { place(model.videoSlotFrame, cfg: model.cfg, expansion: model.mediaExpansion) }

    private var isWebFullscreen: Bool {
        (web?.fullscreenState ?? .notInFullscreen) != .notInFullscreen
    }

    private func place(_ slot: CGRect?, cfg: AppConfig, expansion: Double) {
        if cfg.media == .audio {
            if !pausedForHide {
                pausedForHide = true
                if isWebFullscreen {
                    web?.evaluateJavaScript(PlexWeb.exitFullscreenScript)
                }
                if ducked {
                    ducked = false
                    web?.evaluateJavaScript(MediaDuck.plexRestoreScript)
                }
                web?.evaluateJavaScript(PlexWeb.pauseScript)
            }
        } else {
            pausedForHide = false
        }

        guard let host, let slot, (cfg.media == .video || expansion > 0) else {
            panel.orderOut(nil)
            return
        }

        let s = CGFloat(cfg.scale)
        let h = host.frame
        let fullW = slot.width * s
        let fullH = (slot.width / VideoSlot.aspect) * s
        // Panel coordinates run top-down; screen coordinates run bottom-up.
        let fullFrame = NSRect(x: h.minX + slot.minX * s, y: h.maxY - slot.maxY * s, width: fullW, height: fullH)
        let visH = max(0, min(fullH, slot.height * s))

        let web = webView()
        if loaded != cfg.plexURL {
            let targetURL = pendingItemURL ?? cfg.plexURL
            pendingItemURL = nil
            loaded = cfg.plexURL
            web.load(URLRequest(url: targetURL))
        }
        if panel.frame != fullFrame {
            panel.setFrame(fullFrame, display: true)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let radius = MediaSection.videoCornerRadius(height: visH, scale: s, outline: model.theme.outline)
        maskLayer.path = Self.maskPath(width: fullW, height: visH, bottomLeftRadius: radius)
        container.alphaValue = CGFloat(MediaTransition.videoOpacity(expansion: expansion, opening: cfg.media == .video))
        CATransaction.commit()

        let fullscreen = isWebFullscreen
        let attached = (web.superview === container)
        if PlexWeb.shouldFrameWebView(fullscreen: fullscreen, attached: attached) && web.frame != container.bounds {
            web.frame = container.bounds
        }
        let targetZoom = PlexWeb.zoom(width: fullW, fullscreen: fullscreen)
        if abs(web.pageZoom - targetZoom) > 0.001 {
            web.pageZoom = targetZoom
        }

        if !panel.isVisible && !fullscreen { panel.orderFrontRegardless() }
        applyLevel()
    }

    /// Navigates Plex Web directly to an episode or movie selected in On Deck.
    func openPlexItem(serverID: String, ratingKey: String) {
        let hash = PlexAPI.itemWebHash(serverID: serverID, ratingKey: ratingKey)
        let url = PlexAPI.itemWebURL(base: model.cfg.plexURL, serverID: serverID, ratingKey: ratingKey)
        if let web, loaded == model.cfg.plexURL, web.url?.host == model.cfg.plexURL.host {
            web.evaluateJavaScript(PlexAPI.navigateScript(hash: hash))
        } else if let web {
            pendingItemURL = nil
            loaded = model.cfg.plexURL
            web.load(URLRequest(url: url))
        } else {
            pendingItemURL = url
        }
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
        fullscreenWatch = w.observe(\.fullscreenState, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let state = webView.fullscreenState
                if state == .enteringFullscreen || state == .inFullscreen {
                    webView.pageZoom = PlexWeb.zoom(width: self.panel.frame.width, fullscreen: true)
                    self.applyLevel()
                } else if state == .notInFullscreen {
                    self.place()
                }
            }
        }
        web = w
        return w
    }

    /// Bottom-up CoreGraphics path matching the live shutter height and hugging the elbow's 44 pt inner corner.
    private static func maskPath(width w: CGFloat, height h: CGFloat, bottomLeftRadius r: CGFloat) -> CGPath {
        guard w > 0, h > 0 else { return CGMutablePath() }
        guard r > 0 else { return CGPath(rect: CGRect(x: 0, y: 0, width: w, height: h), transform: nil) }
        let k: CGFloat = 0.5523
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: r))
        p.addCurve(to: CGPoint(x: r, y: 0),
                   control1: CGPoint(x: 0, y: r * (1 - k)),
                   control2: CGPoint(x: r * (1 - k), y: 0))
        p.addLine(to: CGPoint(x: w, y: 0))
        p.addLine(to: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }

    // MARK: Level

    private func applyLevel() {
        if isWebFullscreen {
            if panel.level != OverlayLevel.desktop.windowLevel {
                panel.level = OverlayLevel.desktop.windowLevel
            }
            return
        }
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
