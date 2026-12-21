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
    /// The dock closed (its CLOSE pill, Esc, or shutdown): the owner re-syncs the pill and the TUI.
    var onDockClose: (() -> Void)?
    /// The dock window gained or lost key focus: the owner re-checks side panel float.
    var onDockFocusChange: ((Bool) -> Void)?
    var dockFocused: Bool { dockPane?.isFocused ?? false }

    private var dockPane: MessagesDockWindow?
    private var webView: WKWebView?
    private var titleWatch: NSKeyValueObservation?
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
        dockPane?.close { [weak self] in self?.log.debug("messages pane closed") }
        onDockClose?()
    }

    func shutdown() {
        openPanel.cancel()
        closeDock()
        titleWatch = nil
        webView?.removeFromSuperview()
        webView = nil
    }

    private func makeWebView() {
        let config = WKWebViewConfiguration()
        // The default store keeps the Google sign-in and the phone pairing between sessions.
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let web = MessagesPageView(frame: NSRect(x: 0, y: 0, width: 1100, height: 750), configuration: config)
        web.underPageBackgroundColor = NSColor(Color(hex: "#12151C"))
        web.customUserAgent = WebUserAgent.current
        web.navigationDelegate = self
        web.uiDelegate = self
        titleWatch = web.observe(\.title, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async { self?.markLoaded(webView) }
        }
        webView = web
        web.load(URLRequest(url: MessagesWeb.clientURL))
    }

    private func markLoaded(_ web: WKWebView) {
        guard !loaded else { return }
        let title = web.title ?? ""
        if !title.isEmpty || web.url?.scheme?.hasPrefix("http") == true {
            loaded = true
            log.notice("messages page loaded title=\(title, privacy: .public) url=\(web.url?.absoluteString ?? "", privacy: .public)")
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        markLoaded(webView)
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
}
