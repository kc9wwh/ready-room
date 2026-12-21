import AppKit
import Foundation
import SwiftUI
import WebKit
import os

/// The TXT pane: Google Messages (messages.google.com/web) in an LCARS-wrapped WKWebView, in the Slack
/// pane's slot on the screen bottom and stacked under the TUI like it. Unlike Slack there's no hidden
/// probe and no readout: the page is made on the first open — it loads visibly, in the open pane — and
/// lives in the pane's window for good. Closing orders the window away with the page still hosted; a
/// fully loaded page keeps running there, so the TXT pill reopens the same page, never a reload, and
/// the Google sign-in and phone pairing live on in the default data store.
@MainActor
final class MessagesModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var dockOpen = false
    /// The page has loaded at least once: the pane's bar reads READY, and the pill reads minimized.
    @Published var loaded = false
    /// The page has unread conversations (from its DOM, title badge or favicon), for the TXT pill.
    @Published var hasUnread = false
    /// The page is a sign-in, QR pairing or session-takeover screen rather than the client.
    @Published var needsSignIn = false
    /// The dock closed (its CLOSE pill, Esc, or shutdown): the owner re-syncs the pill and the TUI.
    var onDockClose: (() -> Void)?
    /// The dock window gained or lost key focus: the owner re-checks side panel float.
    var onDockFocusChange: ((Bool) -> Void)?
    var dockFocused: Bool { dockPane?.isFocused ?? false }

    private var dockPane: MessagesDockWindow?
    private var webView: WKWebView?
    private var titleWatch: NSKeyValueObservation?
    private var probeTimer: Timer?
    private var probeHandler: MessagesProbeHandler?
    private var lastProbeLog = ""
    private let openPanel = WebOpenPanelPresenter()
    /// The one page, hosted by the dock's NSViewRepresentable from its first open on.
    var pageForDock: WKWebView? { webView }
    private let log = Logger(subsystem: "com.github.kc9wwh.ready-room", category: "messages")

    /// Creates the shared pane once the COMMS controller and its screen exist. Renders never call this.
    func prepareDock(model: Model) {
        guard dockPane == nil else { return }
        let pane = MessagesDockWindow(model: model, messages: self)
        pane.onFocusChange = { [weak self] focused in self?.onDockFocusChange?(focused) }
        dockPane = pane
    }

    /// Opens the pane: the page is made on the first open, and the frame's NSViewRepresentable hosts
    /// it. The pane is nonexclusive, so the TUI stays open above it.
    func openDock(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen) {
        if webView == nil { makeWebView() }
        dockOpen = true
        dockPane?.open(frame: frame, anchorY: anchorY, commsPanel: commsPanel, on: screen)
    }

    /// Re-places the dock while it is out (screen, scale or panel moves).
    func placeDock(frame: CGRect, anchorY: CGFloat, commsPanel: CGRect, on screen: NSScreen) {
        guard dockOpen else { return }
        dockPane?.relayout(frame: frame, anchorY: anchorY, commsPanel: commsPanel, on: screen)
    }

    /// Closes the pane with the shared shrink animation; the page stays hosted in its window.
    func closeDock() {
        openPanel.cancel()
        guard dockOpen else { return }
        dockOpen = false
        dockPane?.close { [weak self] in
            guard let self else { return }
            self.log.debug("messages pane closed")
            // Closing usually follows reading something; refresh the unread state in the hidden page.
            self.probe()
        }
        onDockClose?()
    }

    func shutdown() {
        openPanel.cancel()
        closeDock()
        probeTimer?.invalidate()
        probeTimer = nil
        titleWatch = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: MessagesWeb.probeMessageName)
        probeHandler = nil
        webView?.removeFromSuperview()
        webView = nil
        lastProbeLog = ""
        hasUnread = false
        needsSignIn = false
    }

    private func makeWebView() {
        let config = WKWebViewConfiguration()
        // The default store keeps the Google sign-in and the phone pairing between sessions.
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let probe = WKUserScript(source: MessagesWeb.probeScript, injectionTime: .atDocumentEnd,
                                 forMainFrameOnly: true)
        config.userContentController.addUserScript(probe)
        let handler = MessagesProbeHandler()
        handler.onMessage = { [weak self] body in
            DispatchQueue.main.async { self?.applyProbe(body) }
        }
        config.userContentController.add(handler, name: MessagesWeb.probeMessageName)
        probeHandler = handler
        let web = MessagesPageView(frame: NSRect(x: 0, y: 0, width: 1100, height: 750), configuration: config)
        web.underPageBackgroundColor = NSColor(Color(hex: "#12151C"))
        web.customUserAgent = WebUserAgent.current
        web.navigationDelegate = self
        web.uiDelegate = self
        titleWatch = web.observe(\.title, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async {
                self?.markLoaded(webView)
                self?.probe()
            }
        }
        webView = web
        web.load(URLRequest(url: MessagesWeb.clientURL))
        // Native polling keeps unread detection alive when the ordered-out pane's JS timers are
        // throttled, and clears the blink when messages are read on the phone.
        probeTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.probe() }
        }
    }

    private func markLoaded(_ web: WKWebView) {
        guard !loaded else { return }
        let title = web.title ?? ""
        if !title.isEmpty || web.url?.scheme?.hasPrefix("http") == true {
            loaded = true
            log.notice("messages page loaded title=\(title, privacy: .public) url=\(web.url?.absoluteString ?? "", privacy: .public)")
        }
    }

    /// Evaluates the page probe in the page and applies its JSON snapshot.
    private func probe() {
        guard let webView else { return }
        webView.evaluateJavaScript(MessagesWeb.probeScript) { [weak self] result, _ in
            guard let self, let text = result as? String, let data = text.data(using: .utf8) else { return }
            self.applyProbe(data: data)
        }
    }

    /// Applies a probe snapshot from the page's script message handler.
    private func applyProbe(_ body: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        applyProbe(data: data)
    }

    private func applyProbe(data: Data) {
        guard let probe = MessagesPane.decodeProbe(data) else { return }
        let signIn = MessagesPane.needsSignIn(url: probe.url ?? "", title: probe.title ?? "",
                                              text: probe.text ?? "")
        let unread = signIn ? false : (MessagesPane.parseUnread(probe: probe) ?? false)
        let state = "\(probe.url ?? "")|\(probe.title ?? "")|list=\(String(describing: probe.listPresent))"
            + " rows=\(String(describing: probe.unreadRows)) fav=\(String(describing: probe.faviconBadged))"
            + " signIn=\(signIn) unread=\(unread)"
        if state != lastProbeLog {
            lastProbeLog = state
            log.debug("messages probe title=\(probe.title ?? "", privacy: .public) url=\(probe.url ?? "", privacy: .public) listPresent=\(String(describing: probe.listPresent), privacy: .public) unreadRows=\(String(describing: probe.unreadRows), privacy: .public) favicon=\(probe.favicon ?? "-", privacy: .public) faviconBadged=\(String(describing: probe.faviconBadged), privacy: .public) signIn=\(signIn) unread=\(unread)")
        }
        if needsSignIn != signIn { needsSignIn = signIn }
        if hasUnread != unread {
            hasUnread = unread
            log.notice("messages unread=\(unread)")
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        markLoaded(webView)
        probe()
    }

    /// A link clicked in the main frame that points off Messages leaves the pane: it opens in the
    /// default browser instead of replacing it. Redirects, reloads and subframe loads are left alone —
    /// see `MessagesPane.linkDestination`.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard navigationAction.navigationType == .linkActivated,
              navigationAction.targetFrame?.isMainFrame == true else {
            decisionHandler(.allow)
            return
        }
        switch MessagesPane.linkDestination(url: navigationAction.request.url) {
        case .stay:
            decisionHandler(.allow)
        case .external(let url):
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        case .ignore:
            decisionHandler(.cancel)
        }
    }

    /// WebKit has no default file dialog: without this hook, file attachments cancel silently and Finder
    /// never opens.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        openPanel.present(parameters: parameters,
                          onStart: { [weak self] in self?.dockPane?.beginModal() },
                          onEnd: { [weak self] restoreFocus in
                              self?.dockPane?.endModal(restoreFocus: restoreFocus)
                          },
                          completionHandler: completionHandler)
    }

    /// A pop-up request is a link meant for a new window: send it where `MessagesPane.linkDestination`
    /// says. Never a blank pop-up: that would blank the pane.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        switch MessagesPane.linkDestination(url: navigationAction.request.url) {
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

/// Delivers the Messages page probe's messages to `MessagesModel`. The web view's user content
/// controller retains the handler; the closure holds the model weakly so the page never keeps it alive.
private final class MessagesProbeHandler: NSObject, WKScriptMessageHandler {
    var onMessage: (([String: Any]) -> Void)?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        onMessage?(body)
    }
}

/// The TXT pane's page: takes the keyboard when it lands in a key window — the rule SlackPageView and
/// TerminalKeyView follow — so typing works the moment the pane is out, with no click inside first.
final class MessagesPageView: WKWebView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.initialFirstResponder = self
        if window.isKeyWindow && window.firstResponder !== self {
            window.makeFirstResponder(self)
        }
    }
}

enum MessagesWeb {
    static let clientURL = URL(string: "https://messages.google.com/web")!

    /// The script message handler name the Messages unread probe posts to.
    static let probeMessageName = "readyRoomMessagesProbe"

    /// Watches `<head>` (title, favicon) and the conversation list's unread markers through a
    /// debounced MutationObserver, posting snapshots to `probeMessageName`; calling it again (the
    /// native probe timer) returns the current snapshot as a JSON string. Text samples are sent
    /// only without a mounted list so message bodies can't read as a sign-in or takeover screen.
    static let probeScript = """
    (() => {
      const snapshot = () => {
        let items = [];
        let list = null;
        try {
          items = Array.from(document.querySelectorAll('mws-conversation-list-item, [data-e2e-conversation-id]'));
          list = document.querySelector('mws-conversations-list, mws-conversation-list');
        } catch (e) {}
        const listPresent = !!list || items.length > 0;
        const unreadRows = items.filter((el) => {
          try {
            if (el.getAttribute('data-e2e-is-unread') === 'true') return true;
            if (el.querySelector && el.querySelector('[data-e2e-is-unread="true"]')) return true;
            const aria = (el.getAttribute('aria-label') || '').toLowerCase();
            if (aria.includes('unread')) return true;
            const cls = (typeof el.className === 'string' ? el.className : '').toLowerCase();
            return cls.includes('unread');
          } catch (e) { return false; }
        }).length;
        const icons = Array.from(document.querySelectorAll('link[rel*="icon"]')).map((l) => l.href || '');
        const favicon = icons.join(' ');
        const bodyText = (document.body && document.body.innerText ? document.body.innerText : '').slice(0, 600);
        return {
          url: location.href,
          title: document.title,
          text: listPresent ? '' : bodyText,
          listPresent: listPresent,
          unreadRows: listPresent ? unreadRows : null,
          favicon: favicon,
          faviconBadged: /unread|badge|notif/i.test(favicon)
        };
      };
      if (!window.__readyRoomMessagesProbe) {
        window.__readyRoomMessagesProbe = true;
        let last = '';
        let pending = null;
        const post = () => {
          try {
            const snap = snapshot();
            const key = JSON.stringify(snap);
            if (key === last) return;
            last = key;
            window.webkit.messageHandlers.\(probeMessageName).postMessage(snap);
          } catch (e) {}
        };
        const schedule = () => {
          if (pending) return;
          pending = setTimeout(() => { pending = null; post(); }, 200);
        };
        const start = () => {
          try {
            new MutationObserver(schedule).observe(document.documentElement || document, {
              subtree: true, childList: true, characterData: true, attributes: true,
              attributeFilter: ['data-e2e-is-unread', 'aria-label', 'class', 'href']
            });
          } catch (e) {}
          post();
        };
        if (document.documentElement) start(); else document.addEventListener('DOMContentLoaded', start);
      }
      try { return JSON.stringify(snapshot()); } catch (e) { return null; }
    })();
    """
}
