import AppKit
import WebKit

// VIEWSCREEN spike: Plex Web in a borderless WKWebView, at the sizes the MEDIA section's VIDEO mode would use.
// Throwaway. It answers "does Plex play well enough in WebKit?" before anything goes into the app.

/// Sizes to try: the panel's content width, with the section 2x and 3x its AUDIO height, plus a roomier one.
let presets: [(String, NSSize)] = [
    ("2X", NSSize(width: 320, height: 260)),
    ("WIDE", NSSize(width: 480, height: 420)),
]

let probeJS = """
(() => {
  const v = document.createElement('video');
  const ms = window.MediaSource || window.ManagedMediaSource;
  const types = {
    'H.264/AAC': 'video/mp4; codecs="avc1.640028, mp4a.40.2"',
    'HEVC hvc1': 'video/mp4; codecs="hvc1.1.6.L120.90"',
    'HEVC hev1': 'video/mp4; codecs="hev1.1.6.L120.90"',
    'HEVC Main10': 'video/mp4; codecs="hvc1.2.4.L153.B0"',
    'AC-3': 'audio/mp4; codecs="ac-3"',
    'E-AC-3': 'audio/mp4; codecs="ec-3"',
    'Opus': 'audio/mp4; codecs="opus"',
    'HLS': 'application/vnd.apple.mpegurl',
  };
  const out = [];
  for (const [k, t] of Object.entries(types)) {
    out.push(k + ': play=' + (v.canPlayType(t) || 'no') + ' mse=' + (ms && ms.isTypeSupported ? ms.isTypeSupported(t) : 'n/a'));
  }
  out.push('MediaSession: ' + ('mediaSession' in navigator));
  out.push('PiP: ' + (document.pictureInPictureEnabled === true || 'webkitSupportsPresentationMode' in v));
  out.push('UA: ' + navigator.userAgent);
  return out.join('\\n');
})()
"""

final class SpikePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class Spike: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate {
    var panel: SpikePanel!
    var web: WKWebView!
    let sizeLabel = NSTextField(labelWithString: "")
    let start = ProcessInfo.processInfo.environment["VIEWSCREEN_URL"] ?? "https://app.plex.tv/desktop"

    func applicationDidFinishLaunching(_ n: Notification) {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()   // persistent: sign-in should survive a relaunch
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.isElementFullscreenEnabled = true
        // Plex Web sniffs the browser; without a Safari token it may refuse or pick worse formats.
        if ProcessInfo.processInfo.environment["VIEWSCREEN_PLAIN_UA"] == nil {
            cfg.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        }
        web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsMagnification = true
        web.isInspectable = true

        let size = presets[1].1
        panel = SpikePanel(contentRect: NSRect(origin: .zero, size: size),
                           styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false   // NSPanel hides when the app loses focus, as during sign-in
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .black
        panel.hasShadow = true
        panel.minSize = NSSize(width: 240, height: 180)
        panel.collectionBehavior = [.fullScreenPrimary]

        let root = NSView()
        let bar = makeBar()
        root.addSubview(bar)
        root.addSubview(web)
        bar.translatesAutoresizingMaskIntoConstraints = false
        web.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.topAnchor),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 24),
            web.topAnchor.constraint(equalTo: bar.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        panel.contentView = root
        panel.center()
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
            self?.showSize()
        }
        showSize()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        web.load(URLRequest(url: URL(string: start)!))
    }

    /// LCARS-ish strip: drag handle (the bar itself) plus the spike's controls.
    func makeBar() -> NSView {
        let bar = NSStackView()
        bar.orientation = .horizontal
        bar.spacing = 4
        bar.edgeInsets = NSEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(red: 1, green: 0.6, blue: 0.2, alpha: 1).cgColor
        let title = NSTextField(labelWithString: "VIEWSCREEN")
        title.font = .boldSystemFont(ofSize: 11)
        title.textColor = .black
        bar.addArrangedSubview(title)
        sizeLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        sizeLabel.textColor = .black
        bar.addArrangedSubview(sizeLabel)
        bar.addArrangedSubview(NSView())
        for (i, p) in presets.enumerated() { bar.addArrangedSubview(button(p.0, #selector(preset(_:)), tag: i)) }
        bar.addArrangedSubview(button("ZOOM", #selector(zoom)))
        bar.addArrangedSubview(button("PROBE", #selector(probe)))
        bar.addArrangedSubview(button("RELOAD", #selector(reload)))
        bar.addArrangedSubview(button("×", #selector(quit)))
        return bar
    }

    func button(_ title: String, _ action: Selector, tag: Int = 0) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .inline
        b.controlSize = .small
        b.font = .boldSystemFont(ofSize: 10)
        b.tag = tag
        return b
    }

    func showSize() {
        let s = web?.frame.size ?? .zero
        let z = web?.pageZoom ?? 1
        // CSS width is what Plex lays out for; it needs about 512 to show the subtitle menu.
        sizeLabel.stringValue = "\(Int(s.width))×\(Int(s.height)) zoom \(Int(z * 100))% css \(Int(s.width / z))"
    }

    @objc func preset(_ sender: NSButton) {
        let s = presets[sender.tag].1
        var f = panel.frame
        f.origin.y += f.height - (s.height + 24)
        f.size = NSSize(width: s.width, height: s.height + 24)
        panel.setFrame(f, display: true, animate: true)
    }

    /// Cycles page zoom, so Plex lays out wider than the window and keeps its full player menu.
    @objc func zoom() {
        let steps: [CGFloat] = [1.0, 0.85, 0.7, 0.6]
        let i = steps.firstIndex { abs($0 - web.pageZoom) < 0.01 } ?? 0
        web.pageZoom = steps[(i + 1) % steps.count]
        showSize()
    }

    @objc func reload() { web.reload() }
    @objc func quit() { NSApp.terminate(nil) }

    @objc func probe() {
        web.evaluateJavaScript(probeJS) { result, error in
            let text = (result as? String) ?? "probe failed: \(error.map { "\($0)" } ?? "?")"
            print(text)
            let a = NSAlert()
            a.messageText = "WebKit media support"
            a.informativeText = text
            a.runModal()
        }
    }

    // Plex opens sign-in (Google/Apple) in pop-ups; keep them in this view so the flow completes.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(navigationAction.request)
        return nil
    }

    // Sign-in pages call window.close() when done; we hosted them in this view, so just go back to Plex.
    func webViewDidClose(_ webView: WKWebView) {
        print("page asked to close; reloading", start)
        webView.load(URLRequest(url: URL(string: start)!))
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.makeKeyAndOrderFront(nil)
        return true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        print("loaded:", webView.url?.absoluteString ?? "?")
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let spike = Spike()
app.delegate = spike
app.run()
