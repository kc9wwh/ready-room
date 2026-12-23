import AppKit
import Foundation
import SwiftUI
import WebKit
import os

/// The Slack readout's data: a Slack Web page whose counts API is the only source of the unread and
/// mention counts, and whose sidebar the scrape reads for Activity, To-dos and the top channel. It
/// boots visible in the dock window until a terminal state (the sign-in wall, or a known count) —
/// hidden, Slack stalls mid-boot — then the dock closes back to the hidden probe window that hosts
/// the page between dock sessions. The SLACK pill reopens the same page.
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
    /// The page has loaded at least once: the dock exists in the background even when it is not out.
    @Published var loaded = false
    /// Slack's own Split view is open (two conversations side by side in the page): the pane grows
    /// to make room for both. Set by the page probe in `SlackWeb.splitProbeScript`.
    @Published var splitView = false
    @Published var dockOpen = false
    /// Boot reached a terminal state and the auto-opened boot dock closed itself.
    @Published private(set) var booting = false
    /// The dock is up only as the boot surface; a user pill tap during boot claims it (see controller).
    @Published private(set) var bootDockAuto = false
    /// The dock closed (by its CLOSE pill, a tab switch, or shutdown): the owner re-syncs the pill and the TUI.
    var onDockClose: (() -> Void)?
    /// The dock window gained or lost key focus: the owner re-checks side panel float.
    var onDockFocusChange: ((Bool) -> Void)?
    var dockFocused: Bool { dockPane?.isFocused ?? false }

    private var window: NSWindow?
    private var dockPane: SlackDockWindow?
    private var webView: WKWebView?
    private let openPanel = WebOpenPanelPresenter()
    /// The one page, hosted by the dock's NSViewRepresentable while it is open.
    var pageForDock: WKWebView? { webView }
    private var splitProbe: SlackProbeHandler?
    private var activityFilterLog: SlackActivityLogHandler?
    private var titleWatch: NSKeyValueObservation?
    private var scrapeTimer: Timer?
    /// A title change usually means a new notification: re-read counts shortly after, not on the next tick.
    private var titleRefreshWork: DispatchWorkItem?
    private var titleRefreshGeneration = 0
    private var running = false
    private var zoom: CGFloat = 1.0
    private let log = Logger(subsystem: "com.github.kc9wwh.ready-room", category: "slack")
    private var lastLoggedState = ""
    private var countsInFlight = false

    /// Starts (or, with enabled off, stops) the hidden page. Called from Model.start and on config edits.
    func start(enabled: Bool, zoom: Double = 1.0) {
        self.enabled = enabled
        self.zoom = CGFloat(zoom)
        webView?.pageZoom = self.zoom
        guard enabled else { stop(); return }
        guard !running else { return }
        running = true
        let web = makeWebView()
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 750),
                           styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = "Slack"
        win.isReleasedWhenClosed = false
        win.delegate = self
        let container = NSView(frame: win.contentLayoutRect)
        win.contentView = container
        container.addSubview(web)
        web.frame = container.bounds
        web.autoresizingMask = [.width, .height]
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
        openPanel.cancel()
        if dockOpen { closeDock() }
        scrapeTimer?.invalidate()
        scrapeTimer = nil
        cancelTitleRefresh()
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
        loaded = false
        splitView = false
        if let webView, let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
        window?.orderOut(nil)
    }

    /// Creates the shared R2 pop-out once the COMMS controller and its screen exist. Renders never call this.
    func prepareDock(model: Model) {
        if dockPane == nil {
            let pane = SlackDockWindow(model: model, slack: self)
            pane.onFocusChange = { [weak self] focused in self?.onDockFocusChange?(focused) }
            dockPane = pane
        }
    }

    /// Opens the dock: the frame's NSViewRepresentable re-hosts the probe page and takes the keyboard.
    /// The pane is nonexclusive, so the TUI stays open above it.
    func openDock(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen) {
        guard webView != nil, let dockPane else { return }
        dockOpen = true
        dockPane.open(frame: frame, anchorY: anchorY, commsPanel: commsPanel, on: screen)
    }

    /// Opens the dock purely as the boot surface: it closes itself at the terminal state unless the
    /// user claims it first (markDockUserOpened, from the SLACK pill during boot).
    func openDockForBoot(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen) {
        bootDockAuto = true
        openDock(frame: frame, anchorY: anchorY, commsPanel: commsPanel, on: screen)
    }

    /// The user took the boot dock: keep it open past the terminal state like any pill-opened dock.
    func markDockUserOpened() {
        bootDockAuto = false
    }

    /// Re-places the dock while it is out (screen, scale or panel moves).
    func placeDock(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen) {
        guard dockOpen else { return }
        dockPane?.relayout(frame: frame, anchorY: anchorY, commsPanel: commsPanel, on: screen)
    }

    /// Closes the dock with the shared shrink animation, then returns the page to the hidden probe.
    /// The probe then re-reads the page: closing the dock usually follows reading something.
    func closeDock() {
        openPanel.cancel()
        bootDockAuto = false
        guard dockOpen else { return }
        dockOpen = false
        dockPane?.close { [weak self] in
            guard let self else { return }
            self.returnPageToProbe()
            if self.running { self.scrape() }
        }
        onDockClose?()
    }

    private func returnPageToProbe() {
        guard !dockOpen, let webView, let container = window?.contentView, webView.superview !== container else { return }
        webView.removeFromSuperview()
        container.addSubview(webView)
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let cache = WKUserScript(source: SlackPageCache.script, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        config.userContentController.addUserScript(cache)
        let wrap = WKUserScript(source: SlackWeb.wrapScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(wrap)
        let probe = WKUserScript(source: SlackWeb.splitProbeScript, injectionTime: .atDocumentEnd,
                                 forMainFrameOnly: true)
        config.userContentController.addUserScript(probe)
        let activity = WKUserScript(source: SlackActivityFilter.script, injectionTime: .atDocumentEnd,
                                    forMainFrameOnly: true)
        config.userContentController.addUserScript(activity)
        let membersList = WKUserScript(source: SlackMembersList.script, injectionTime: .atDocumentEnd,
                                       forMainFrameOnly: true)
        config.userContentController.addUserScript(membersList)
        let handler = SlackProbeHandler()
        handler.onMessage = { [weak self] body in
            DispatchQueue.main.async { self?.applySplitProbe(body) }
        }
        config.userContentController.add(handler, name: SlackWeb.splitProbeMessageName)
        splitProbe = handler
        let activityLog = SlackActivityLogHandler()
        activityLog.log = log
        config.userContentController.add(activityLog, name: SlackActivityFilter.messageName)
        activityFilterLog = activityLog
        let web = SlackPageView(frame: NSRect(x: 0, y: 0, width: 1100, height: 750), configuration: config)
        web.pageZoom = zoom
        web.underPageBackgroundColor = NSColor(Color(hex: "#12151C"))
        web.customUserAgent = WebUserAgent.current
        web.navigationDelegate = self
        web.uiDelegate = self
        titleWatch = web.observe(\.title, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async { self?.pageTitleChanged(webView) }
        }
        webView = web
        return web
    }

    private func updateFromPage(_ web: WKWebView) {
        updateFromPage(title: web.title ?? "", url: web.url?.absoluteString ?? "")
    }

    private func pageTitleChanged(_ web: WKWebView) {
        updateFromPage(web)
        scheduleTitleRefresh()
    }

    private func updateFromPage(title: String, url: String) {
        if !title.isEmpty || !url.isEmpty { loaded = true }
        let signIn = CommsSidePanelChrome.slackNeedsSignIn(url: url, title: title)
        needsSignIn = signIn
        if signIn {
            // An expired session must not leave a stale blink behind.
            unread = nil
            mentions = nil
            activity = nil
            cancelTitleRefresh()
        }
        // The title's "(N)" is Slack's aggregate (it adds thread unreads to the conversations
        // the Unreads view lists), so it never sets `unread`: the counts API is the one source.
        let state = "\(title)|\(url)"
        if state != lastLoggedState {
            lastLoggedState = state
            let count = unread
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

    /// Schedules a counts refresh soon after the page title changes, so new Slack notifications
    /// blink promptly instead of waiting up to the scrape timer's 10 seconds.
    private func scheduleTitleRefresh() {
        guard running, !booting, !needsSignIn else { return }
        cancelTitleRefresh()
        let generation = titleRefreshGeneration
        let work = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.titleRefreshGeneration == generation else { return }
                self.titleRefreshWork = nil
                guard self.running, !self.booting, !self.needsSignIn else { return }
                self.fetchCounts()
            }
        }
        titleRefreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func cancelTitleRefresh() {
        titleRefreshGeneration += 1
        titleRefreshWork?.cancel()
        titleRefreshWork = nil
    }

    /// The page probe's report: whether Slack's Split view is showing, with the counts behind the
    /// call for diagnostics (the first time it flips, or when the evidence changes while open).
    private func applySplitProbe(_ body: [String: Any]) {
        guard let split = body["splitView"] as? Bool else { return }
        if split != splitView {
            splitView = split
            log.notice("slack split view=\(split) probe=\(String(describing: body), privacy: .public)")
        }
    }

    private func scrape() {
        cancelTitleRefresh()
        guard running, let webView, !needsSignIn else { return }
        webView.evaluateJavaScript(SlackWeb.scrapeScript) { [weak self] result, _ in
            guard let self, let text = result as? String, let data = text.data(using: .utf8),
                  let got = try? JSONDecoder().decode(SlackScrape.self, from: data) else { return }
            // Diagnostics only: `unread`, `mentions` and `activity` come from the counts API alone.
            todos = got.todos
            topChannel = got.top?.name
            topChannelCount = got.top?.count
            log.debug("slack scrape todos=\(String(describing: got.todos)) top=\(got.top?.name ?? "-", privacy: .public) \(got.top?.count ?? 0)")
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
        fetchCounts()
    }

    /// Asks Slack's counts API, from inside the page with its own session; the token never leaves it.
    private func fetchCounts() {
        cancelTitleRefresh()
        guard let webView, !countsInFlight else { return }
        countsInFlight = true
        webView.callAsyncJavaScript(SlackWeb.countsScript, arguments: [:], in: nil, in: .page) { [weak self] result in
            guard let self else { return }
            countsInFlight = false
            let text = (try? result.get()) as? String
            guard let data = text?.data(using: .utf8), let counts = SlackCounts.parse(data) else {
                // No fallback: a stale count would outlive the state it described. The readout
                // shows "…" until the next tick answers.
                log.notice("slack counts unavailable")
                unread = nil
                mentions = nil
                activity = nil
                return
            }
            guard !needsSignIn else { return }
            unread = counts.unread
            mentions = counts.mentions
            activity = counts.activity
            log.debug("slack counts unread=\(counts.unread) mentions=\(counts.mentions) activity=\(counts.activity)")
            if booting { updateFromPage(webView) }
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

    /// Closing the probe window only hides it: the page stays loaded behind the readout. Closing during
    /// boot ends boot mode — the user took the window, later counts just land in the readout.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        booting = false
        bootDockAuto = false
        sender.orderOut(nil)
        return false
    }

    /// A clicked link in the main frame that points elsewhere leaves the page: it opens in the
    /// default browser (or its scheme's app) instead of replacing Slack. Redirects, reloads and
    /// subframe loads are left alone, and Slack's own hosts (and the sign-in wall's auth flow)
    /// stay — see `slackLinkDestination`.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard navigationAction.navigationType == .linkActivated,
              navigationAction.targetFrame?.isMainFrame == true else {
            decisionHandler(.allow)
            return
        }
        switch CommsSidePanelChrome.slackLinkDestination(url: navigationAction.request.url,
                                                          needsSignIn: needsSignIn) {
        case .stay:
            decisionHandler(.allow)
        case .external(let url):
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        case .ignore:
            decisionHandler(.cancel)
        }
    }

    /// WebKit has no default file dialog: without this hook, `<input type="file">` (Slack's Add emoji
    /// Upload Image) cancels silently and Finder never opens.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        if bootDockAuto { markDockUserOpened() }
        openPanel.present(parameters: parameters,
                          onStart: { [weak self] in self?.dockPane?.beginModal() },
                          onEnd: { [weak self] restoreFocus in
                              self?.dockPane?.endModal(restoreFocus: restoreFocus)
                          },
                          completionHandler: completionHandler)
    }

    /// A pop-up request is a link meant for a new window (Slack's web links carry
    /// `target=_blank`). Send it where `slackLinkDestination` says: externally to the browser,
    /// or — for Slack's own hosts and the sign-in wall's Google/Okta flow — in this page, so
    /// the flow completes. Never a blank pop-up: that would blank the client.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        switch CommsSidePanelChrome.slackLinkDestination(url: navigationAction.request.url,
                                                          needsSignIn: needsSignIn) {
        case .stay:
            webView.load(navigationAction.request)
        case .external(let url):
            NSWorkspace.shared.open(url)
        case .ignore:
            break
        }
        return nil
    }
}

/// Delivers the Slack page probe's messages to `SlackModel`. The web view's user content controller
/// retains the handler; the closure holds the model weakly so the page never keeps it alive.
private final class SlackProbeHandler: NSObject, WKScriptMessageHandler {
    var onMessage: (([String: Any]) -> Void)?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        onMessage?(body)
    }
}

/// Logs the Activity filter script's restores and saved choices.
private final class SlackActivityLogHandler: NSObject, WKScriptMessageHandler {
    var log: Logger?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let line = message.body as? String else { return }
        log?.notice("slack activity \(line, privacy: .public)")
    }
}

/// The one Slack page: takes the keyboard when it lands in a key window — the rule TerminalKeyView
/// follows for the TUI — so the page's own shortcuts (⌘K) work the moment the dock re-hosts it,
/// with no click inside the pane first. The hidden probe window is never key, so booting and
/// closing the dock never grab the keyboard.
final class SlackPageView: WKWebView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.initialFirstResponder = self
        if window.isKeyWindow && window.firstResponder !== self {
            window.makeFirstResponder(self)
        }
    }
}

private struct SlackScrape: Codable {
    var title: String?
    var url: String?
    var todos: Int?
    var top: Top?
    var badges: [String]?
    var ulabels: [String]?
    var heads: [String]?

    struct Top: Codable {
        var name: String
        var count: Int
    }
}

enum SlackWeb {
    static let clientURL = URL(string: "https://app.slack.com/client")!

    /// The script message handler name the Split view probe posts to.
    static let splitProbeMessageName = "readyRoomSlackProbe"

    /// Shifts Slack's top-right toolbar controls (? help, AI button) left of the frame's 44pt inner elbow curve.
    static let wrapScript = """
    (() => {
      if (document.getElementById('ready-room-wrap')) return;
      const style = document.createElement('style');
      style.id = 'ready-room-wrap';
      style.textContent = '.p-ia4_top_nav__right_container, .p-top_nav__right { padding-right: 28px !important; }';
      (document.head || document.documentElement).appendChild(style);
    })();
    """

    /// Watches the Slack page for its Split view (two conversations side by side) and posts state
    /// changes to `splitProbeMessageName`, so the dock can grow and shrink right away rather than on
    /// the 10-second scrape tick. Signals: Slack's own state class `p-ia4_client--with-split-view-showing`
    /// (the client root only carries it while Split view is showing — the plain `-feature` class is on
    /// all the time), a Close/Exit split view control, or two or more visible conversation panes
    /// (message panes / channel headers in distinct columns). Small buttons and menu items are
    /// ignored by the size check, so an "Open in split view" context-menu item is not a trigger.
    static let splitProbeScript = """
    (() => {
      if (window.__readyRoomSplitProbe) return;
      window.__readyRoomSplitProbe = true;
      let last = null;
      const visible = (el) => {
        if (!el || !el.getBoundingClientRect) return false;
        const r = el.getBoundingClientRect();
        if (r.width < 60 || r.height < 60) return false;
        const cs = getComputedStyle(el);
        return cs.display !== 'none' && cs.visibility !== 'hidden' && cs.opacity !== '0';
      };
      const shown = (sel) => {
        try { return Array.from(document.querySelectorAll(sel)).filter(visible); } catch (e) { return []; }
      };
      const columns = (els) => new Set(els.map((el) => Math.round(el.getBoundingClientRect().left / 40))).size;
      const closersShown = () => {
        try {
          const sel = '[aria-label*="close split view" i], [aria-label*="exit split view" i], [title*="close split view" i], [title*="exit split view" i]';
          return Array.from(document.querySelectorAll(sel)).filter((el) => {
            const r = el.getBoundingClientRect();
            const cs = getComputedStyle(el);
            return r.width > 0 && r.height > 0 && cs.display !== 'none' && cs.visibility !== 'hidden';
          }).length;
        } catch (e) { return 0; }
      };
      const probe = () => {
        try {
          const panes = shown('.p-message_pane, [data-qa="message_pane"]');
          const headers = shown('.p-message_pane__top_header, [data-qa="channel_header"]');
          const markers = shown('.p-ia4_client--with-split-view-showing');
          const paneColumns = columns(panes);
          const headerColumns = columns(headers);
          const closers = closersShown();
          const split = paneColumns >= 2 || headerColumns >= 2 || markers.length > 0 || closers > 0;
          const detail = [split ? 1 : 0, panes.length, headers.length, markers.length, closers].join(',');
          if (detail !== last) {
            last = detail;
            window.webkit.messageHandlers.\(splitProbeMessageName).postMessage({
              splitView: split, panes: panes.length, paneColumns: paneColumns,
              headers: headers.length, headerColumns: headerColumns, markers: markers.length, closers: closers
            });
          }
        } catch (e) {}
      };
      probe();
      setInterval(probe, 750);
    })();
    """

    /// Slack's client.counts reply and muted channel list, trimmed to what SlackCounts reads, or null
    /// without a session. Same-origin, so the page's cookie and token authenticate them; the token
    /// stays in the page. client.counts' `has_unreads` includes muted conversations, which Slack's
    /// own unread badge ignores unless they hold a mention, so the muted ids come from user prefs.
    static let countsScript = """
    try {
      const teams = (JSON.parse(localStorage.getItem('localConfig_v2') || '{}').teams) || {};
      const id = (location.pathname.match(/client[/](T[A-Z0-9]+)/) || [])[1] || Object.keys(teams)[0];
      const token = (teams[id] || {}).token;
      if (!token) return null;
      const post = async (method) => {
        const body = new FormData();
        body.append('token', token);
        return (await fetch('/api/' + method, { method: 'POST', body, credentials: 'include' })).json();
      };
      const reply = await post('client.counts');
      let muted = [];
      try {
        const prefsReply = await post('users.prefs.get');
        const prefs = (prefsReply && prefsReply.prefs) || {};
        let notifications = prefs.all_notifications_prefs || {};
        if (typeof notifications === 'string') notifications = JSON.parse(notifications);
        muted = Object.entries((notifications && notifications.channels) || {})
          .filter(([, channelPrefs]) => channelPrefs && channelPrefs.muted).map(([id]) => id);
      } catch (e) {}
      const row = (c) => ({ id: c.id, has_unreads: !!c.has_unreads, mention_count: c.mention_count || 0 });
      const rows = (xs) => (xs || []).map(row);
      return JSON.stringify({ ok: !!reply.ok, channels: rows(reply.channels), ims: rows(reply.ims),
        mpims: rows(reply.mpims), threads: reply.threads ? row(reply.threads) : null,
        muted, activity_v2: reply.activity_v2 || null });
    } catch (e) {
      return null;
    }
    """

    /// Sidebar badges by their aria-labels, and the busiest unread row. Best effort: a label Slack
    /// renames just reads as unknown, never as a wrong count.
    static let scrapeScript = """
    (() => {
      const labels = [...document.querySelectorAll('[aria-label]')];
      const num = (s) => {
        const m = (s || '').match(/(\\d[\\d,]*)/);
        return m ? parseInt(m[1].replace(/,/g, ''), 10) : null;
      };
      // A nav item's own badge: null when the item is not on the page, 0 when it is and has no badge.
      const navCount = (re) => {
        const el = labels.find((x) => re.test(x.getAttribute('aria-label') || ''));
        if (!el) return null;
        return num((el.getAttribute('aria-label') || '') + ' ' + (el.textContent || '')) ?? 0;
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
        rows.push({ name, count: m ? parseInt(m[1].replace(/,/g, ''), 10) : 1 });
      });
      rows.sort((x, y) => y.count - x.count);
      return JSON.stringify({
        title: document.title,
        url: location.href,
        todos: navCount(/^to-?dos\\b/i),
        top: rows[0] || null,
        badges: [...document.querySelectorAll('[class*=badge]')].slice(0, 24)
          .map((e) => ((e.closest('[aria-label]')?.getAttribute('aria-label') || e.getAttribute('aria-label') || '') + '::' + (e.textContent || '').trim()).slice(0, 70)),
        ulabels: labels.filter((e) => /unread|mention/i.test(e.getAttribute('aria-label') || '')).slice(0, 24)
          .map((e) => ((e.getAttribute('aria-label') || '') + '=' + (e.textContent || '').trim()).slice(0, 90)),
        heads: [...document.querySelectorAll('h1, h2, h3')].slice(0, 10)
          .map((e) => (e.textContent || '').trim().slice(0, 60))
      });
    })()
    """
}
