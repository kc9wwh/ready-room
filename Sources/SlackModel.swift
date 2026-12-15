import AppKit
import Foundation
import WebKit
import os

/// The Slack readout's data: a Slack Web page whose title carries the unread count and whose sidebar
/// badges the scrape reads. It sits visible until boot reaches a terminal state (the sign-in wall, or
/// a known count) — hidden, Slack stalls mid-boot — then hides; the SIGN IN pill brings it back for
/// sign-in. The docked pane that reuses this page is a later step.
@MainActor
final class SlackModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    @Published var enabled = false
    @Published var needsSignIn = false
    @Published var unread: Int?
    @Published var mentions: Int?
    @Published var activity: Int?
    @Published var todos: Int?
    @Published var topChannel: String?
    @Published var topChannelCount: Int?

    private var window: NSWindow?
    private var webView: WKWebView?
    private var titleWatch: NSKeyValueObservation?
    private var scrapeTimer: Timer?
    private var running = false
    private let log = Logger(subsystem: "com.github.kc9wwh.ready-room", category: "slack")
    private var lastLoggedState = ""
    /// True from load until the app boots (or hits the sign-in wall); the window stays up until then.
    private var booting = false

    /// Starts (or, with enabled off, stops) the hidden page. Called from Model.start and on config edits.
    func start(enabled: Bool) {
        self.enabled = enabled
        guard enabled else { stop(); return }
        guard !running else { return }
        running = true
        let web = makeWebView()
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 750),
                           styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = "Slack"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = web
        window = win
        // Visible until the app boots: a hidden Slack page loads its shell and stalls there, booting
        // nothing. Floating, so other windows cannot occlude it back into hiding.
        booting = true
        win.level = OverlayLevel.floating.windowLevel
        if let visible = NSScreen.main?.visibleFrame {
            let size = NSSize(width: min(1100, visible.width), height: min(750, visible.height))
            win.setFrame(NSRect(x: visible.minX + 14, y: visible.minY + 14,
                                width: size.width, height: size.height), display: false)
        }
        win.orderFrontRegardless()
        web.load(URLRequest(url: SlackWeb.clientURL))
        scrapeTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.scrape() }
        }
    }

    private func stop() {
        scrapeTimer?.invalidate()
        scrapeTimer = nil
        running = false
        booting = false
        needsSignIn = false
        unread = nil
        mentions = nil
        activity = nil
        todos = nil
        topChannel = nil
        topChannelCount = nil
        if let webView, let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
        window?.orderOut(nil)
    }

    /// Brings the hidden page forward so Slack can be signed into; closing it keeps the page loaded.
    func showSignIn() {
        guard let window else { return }
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 750), configuration: config)
        web.customUserAgent = WebUserAgent.current
        web.navigationDelegate = self
        web.uiDelegate = self
        titleWatch = web.observe(\.title, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async { self?.updateFromPage(webView) }
        }
        webView = web
        return web
    }

    private func updateFromPage(_ web: WKWebView) {
        updateFromPage(title: web.title ?? "", url: web.url?.absoluteString ?? "")
    }

    private func updateFromPage(title: String, url: String) {
        needsSignIn = CommsSidePanelChrome.slackNeedsSignIn(url: url, title: title)
        if let count = CommsSidePanelChrome.slackUnread(fromTitle: title) { unread = count }
        let state = "\(title)|\(url)"
        if state != lastLoggedState {
            lastLoggedState = state
            let signIn = needsSignIn, count = unread
            log.notice("slack page title=\(title, privacy: .public) url=\(url, privacy: .public) needsSignIn=\(signIn) unread=\(String(describing: count))")
        }
        // Only terminal states hide the boot window. A merely changed title is mid-boot: hiding then
        // re-stalls the page (hidden pages stop progressing), so booted-but-countless stays up until
        // the scrape or a later title lands a count, or the user closes it.
        if booting, needsSignIn || unread != nil {
            booting = false
            window?.orderOut(nil)
        }
    }

    private func scrape() {
        guard running, let webView, !needsSignIn else { return }
        webView.evaluateJavaScript(SlackWeb.scrapeScript) { [weak self] result, _ in
            guard let self, let text = result as? String, let data = text.data(using: .utf8),
                  let got = try? JSONDecoder().decode(SlackScrape.self, from: data) else { return }
            activity = got.activity
            todos = got.todos
            mentions = got.mentions
            topChannel = got.top?.name
            topChannelCount = got.top?.count
            if let total = got.unread { unread = total }
            log.debug("slack scrape unread=\(String(describing: got.unread)) activity=\(String(describing: got.activity)) todos=\(String(describing: got.todos)) top=\(got.top?.name ?? "-", privacy: .public) \(got.top?.count ?? 0)")
            // The tick re-reads the page's own title and URL, so a boot redirect whose navigation
            // events were missed still lands on the right readout state within one tick.
            if let title = got.title { updateFromPage(title: title, url: got.url ?? "") }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updateFromPage(webView)
        scrape()
    }

    /// A page that never loads leaves the readout on "…"; the SIGN IN pill then opens the page
    /// itself, where the failure (and any retry) is visible.
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if unread == nil { needsSignIn = true }
    }

    /// Closing the sign-in window only hides it: the page stays loaded behind the readout. Closing
    /// during boot ends boot mode — the user took the window, later counts just land in the readout.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        booting = false
        sender.orderOut(nil)
        return false
    }

    /// Sign-in (Google, Okta) opens pop-ups; keep the flow in this page so it completes.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(navigationAction.request)
        return nil
    }
}

private struct SlackScrape: Codable {
    var title: String?
    var url: String?
    var unread: Int?
    var activity: Int?
    var todos: Int?
    var mentions: Int?
    var top: Top?

    struct Top: Codable {
        var name: String
        var count: Int
    }
}

enum SlackWeb {
    static let clientURL = URL(string: "https://app.slack.com/client")!

    /// Sidebar badges by their aria-labels, and the busiest unread row. Best effort: a label Slack
    /// renames just reads as unknown, never as a wrong count.
    static let scrapeScript = """
    (() => {
      const labels = [...document.querySelectorAll('[aria-label]')];
      const badge = (re) => {
        const el = labels.find((x) => re.test(x.getAttribute('aria-label') || ''));
        if (!el) return null;
        const m = ((el.getAttribute('aria-label') || '') + ' ' + (el.textContent || '')).match(/(\\d[\\d,]*)/);
        return m ? parseInt(m[1].replace(/,/g, ''), 10) : null;
      };
      const rows = [];
      const nav = /^(unreads?|home|activity|to-?dos|saved|recap|drafts|starred|agent sessions)\\b/i;
      labels.forEach((el) => {
        const a = el.getAttribute('aria-label') || '';
        if (!/unread/i.test(a)) return;
        const m = a.match(/(\\d[\\d,]*)/);
        const cleaned = a.replace(/,?\\s*\\d[\\d,]*\\s+unread.*$/i, '').replace(/,?\\s*unread.*$/i, '')
          .replace(/[\\s(,]+\\d[\\d,]*\\)?\\s*$/, '').trim();
        const name = cleaned || a;
        if (nav.test(name)) return;
        rows.push({ name, count: m ? parseInt(m[1].replace(/,/g, ''), 10) : 1, mention: /mention/i.test(a) });
      });
      rows.sort((x, y) => y.count - x.count);
      const tagged = rows.filter((r) => r.mention);
      return JSON.stringify({
        title: document.title,
        url: location.href,
        unread: rows.length ? rows.reduce((a, r) => a + r.count, 0) : null,
        activity: badge(/activity/i),
        todos: badge(/to-?dos/i),
        mentions: tagged.length ? tagged.length : null,
        top: rows[0] || null
      });
    })()
    """
}
