import AppKit
import Foundation
import SwiftUI
import WebKit
import os

/// The Slack readout's data: a Slack Web page whose title carries the unread count and whose sidebar
/// badges the scrape reads. It boots visible in the dock window until a terminal state (the sign-in
/// wall, or a known count) — hidden, Slack stalls mid-boot — then the dock closes back to the hidden
/// probe window that hosts the page between dock sessions. The SLACK pill reopens the same page.
@MainActor
final class SlackModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    struct SlackRow: Codable, Equatable, Identifiable {
        var name: String
        var count: Int
        var id: String { "\(name)|\(count)" }
    }

    @Published var enabled = false
    @Published var needsSignIn = false
    @Published var unread: Int?
    @Published var mentions: Int?
    @Published var activity: Int?
    @Published var todos: Int?
    @Published var topChannel: String?
    @Published var topChannelCount: Int?
    /// The busiest unread rows for the strip, busiest first.
    @Published var rows: [SlackRow] = []
    /// The page has loaded at least once: the dock exists in the background even when it is not out.
    @Published var loaded = false
    @Published var dockOpen = false
    /// Boot reached a terminal state and the auto-opened boot dock closed itself.
    @Published private(set) var booting = false
    /// The dock is up only as the boot surface; a user pill tap during boot claims it (see controller).
    @Published private(set) var bootDockAuto = false
    /// The dock closed (by its CLOSE pill, a tab switch, or shutdown): the owner re-syncs pills and strip.
    var onDockClose: (() -> Void)?

    private var window: NSWindow?
    private var dockWindow: NSWindow?
    private var dockContainer: NSView?
    private var dockBar: NSView?
    private var webView: WKWebView?
    private var titleWatch: NSKeyValueObservation?
    private var scrapeTimer: Timer?
    private var running = false
    private let log = Logger(subsystem: "com.github.kc9wwh.ready-room", category: "slack")
    private var lastLoggedState = ""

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
        // The page loads here hidden and stalls at its shell until the controller fronts the dock as
        // the boot surface (its $booting watch, moments later) — the titled probe window never shows.
        booting = true
        web.load(URLRequest(url: SlackWeb.clientURL))
        scrapeTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.scrape() }
        }
    }

    func shutdown() {
        closeDock()
        stop()
    }

    private func stop() {
        if dockOpen { closeDock() }
        scrapeTimer?.invalidate()
        scrapeTimer = nil
        running = false
        booting = false
        bootDockAuto = false
        needsSignIn = false
        unread = nil
        mentions = nil
        activity = nil
        todos = nil
        topChannel = nil
        topChannelCount = nil
        rows = []
        loaded = false
        if let webView, let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
        window?.orderOut(nil)
    }

    /// Opens the dock: the page moves from its hidden probe window into the docked pane and takes the
    /// keyboard. The caller places it (SlackDockGeometry) and shares the pop-out slot with the TUI.
    func openDock(frame: CGRect, theme: Theme) {
        guard let webView else { return }
        if dockWindow == nil { makeDockWindow(theme: theme) }
        guard let dockWindow, let dockContainer else { return }
        dockBar?.removeFromSuperview()
        let bar = NSHostingView(rootView: SlackDockBar(theme: theme) { [weak self] in self?.closeDock() })
        dockContainer.addSubview(bar)
        dockBar = bar
        dockContainer.addSubview(webView)
        dockWindow.setFrame(frame, display: false)
        layoutDock()
        NSApp.activate(ignoringOtherApps: true)
        dockWindow.makeKeyAndOrderFront(nil)
        dockOpen = true
        updateDockLevel()
    }

    /// Opens the dock purely as the boot surface: it closes itself at the terminal state unless the
    /// user claims it first (markDockUserOpened, from the SLACK pill during boot).
    func openDockForBoot(frame: CGRect, theme: Theme) {
        bootDockAuto = true
        openDock(frame: frame, theme: theme)
    }

    /// The user took the boot dock: keep it open past the terminal state like any pill-opened dock.
    func markDockUserOpened() {
        bootDockAuto = false
    }

    /// Re-places the dock while it is out (screen, scale or panel moves).
    func placeDock(frame: CGRect) {
        guard dockOpen, let dockWindow else { return }
        dockWindow.setFrame(frame, display: false)
        layoutDock()
    }

    /// Closes the dock: the page moves back to its hidden probe window and keeps loading there.
    func closeDock() {
        bootDockAuto = false
        guard dockOpen else { return }
        if let webView, let window {
            window.contentView?.addSubview(webView)
            if let bounds = window.contentView?.bounds { webView.frame = bounds }
        }
        dockWindow?.orderOut(nil)
        dockOpen = false
        onDockClose?()
    }

    private func makeDockWindow(theme: Theme) {
        let panel = makeFlyoutPanel(width: SlackDockMetrics.desiredWidth, content: EmptyView(),
                                    delegate: self) { [weak self] in self?.updateDockLevel() }
        panel.hasShadow = true
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(Color(hex: theme.hexValue("lineDim"))).cgColor
        panel.contentView = container
        dockWindow = panel
        dockContainer = container
    }

    private func layoutDock() {
        guard let dockContainer, let dockBar, let webView, webView.superview === dockContainer else { return }
        let b = dockContainer.bounds
        let barH = SlackDockMetrics.barHeight
        dockBar.frame = NSRect(x: 0, y: b.height - barH, width: b.width, height: barH)
        webView.frame = NSRect(x: 8, y: 8, width: max(0, b.width - 16), height: max(0, b.height - barH - 16))
    }

    /// Float while the dock has the keyboard, desktop otherwise (VideoWindow's rule).
    private func updateDockLevel() {
        guard let dockWindow else { return }
        let focused = NSApp.isActive && dockWindow.isKeyWindow
        let current: OverlayLevel = dockWindow.level == OverlayLevel.floating.windowLevel ? .floating : .desktop
        let d = OverlayLevel.decide(focused: focused, floats: false, shown: dockOpen,
                                    visible: dockWindow.isVisible, current: current)
        dockWindow.level = d.level.windowLevel
        if d.raise { dockWindow.orderFrontRegardless() }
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
        if !title.isEmpty || !url.isEmpty { loaded = true }
        needsSignIn = CommsSidePanelChrome.slackNeedsSignIn(url: url, title: title)
        if let count = CommsSidePanelChrome.slackUnread(fromTitle: title) { unread = count }
        let state = "\(title)|\(url)"
        if state != lastLoggedState {
            lastLoggedState = state
            let signIn = needsSignIn, count = unread
            log.notice("slack page title=\(title, privacy: .public) url=\(url, privacy: .public) needsSignIn=\(signIn) unread=\(String(describing: count))")
        }
        // Only terminal states end boot. A merely changed title is mid-boot: hiding then re-stalls
        // the page (hidden pages stop progressing), so booted-but-countless stays up until the scrape
        // or a later title lands a count, or the user closes it. The boot dock closes itself; a
        // user-opened dock stays.
        if booting, needsSignIn || unread != nil {
            booting = false
            if bootDockAuto {
                closeDock()
            } else if !dockOpen {
                window?.orderOut(nil)
            }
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
            rows = got.rows ?? []
            if let total = got.unread { unread = total }
            // The Unreads header's own tally beats the sidebar-row sum when it is on the page.
            if let fresh = got.newMessages { unread = fresh }
            log.debug("slack scrape unread=\(String(describing: got.unread)) activity=\(String(describing: got.activity)) todos=\(String(describing: got.todos)) top=\(got.top?.name ?? "-", privacy: .public) \(got.top?.count ?? 0)")
            let badges = (got.badges ?? []).joined(separator: " § ")
            let ulabels = (got.ulabels ?? []).joined(separator: " § ")
            log.debug("slack badges=\(badges, privacy: .public)")
            log.debug("slack ulabels=\(ulabels, privacy: .public)")
            let heads = (got.heads ?? []).joined(separator: " § ")
            log.debug("slack heads=\(heads, privacy: .public)")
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

    /// Closing the dock only hides it (the page returns to the probe window). Closing the boot/sign-in
    /// window likewise only hides it: the page stays loaded behind the readout, and closing during
    /// boot ends boot mode — the user took the window, later counts just land in the readout.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === dockWindow {
            closeDock()
            return false
        }
        booting = false
        bootDockAuto = false
        sender.orderOut(nil)
        return false
    }

    func windowDidResize(_ notification: Notification) {
        if (notification.object as? NSWindow) === dockWindow { layoutDock() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === dockWindow { updateDockLevel() }
    }

    func windowDidResignKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === dockWindow { updateDockLevel() }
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
    var rows: [SlackModel.SlackRow]?
    var activity: Int?
    var todos: Int?
    var mentions: Int?
    var top: Top?
    var badges: [String]?
    var ulabels: [String]?
    var newMessages: Int?
    var heads: [String]?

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
      const nav = /^(unreads?|home|activity|to-?dos|saved|recap|drafts|starred|agent sessions|all conversations|all)\\b/i;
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
        top: rows[0] || null,
        rows: rows.slice(0, 3),
        badges: [...document.querySelectorAll('[class*=badge]')].slice(0, 24)
          .map((e) => ((e.getAttribute('aria-label') || '') + '::' + (e.textContent || '').trim()).slice(0, 70)),
        ulabels: labels.filter((e) => /unread|mention/i.test(e.getAttribute('aria-label') || '')).slice(0, 24)
          .map((e) => (e.getAttribute('aria-label') || '').slice(0, 90)),
        newMessages: (() => { const m = (document.body?.innerText || '').match(/(\\d[\\d,]*)\\s+new messages?/i); return m ? parseInt(m[1].replace(/,/g, ''), 10) : null; })(),
        heads: [...document.querySelectorAll('h1, h2, h3')].slice(0, 10)
          .map((e) => (e.textContent || '').trim().slice(0, 60))
      });
    })()
    """
}
