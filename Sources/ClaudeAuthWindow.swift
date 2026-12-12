import AppKit
import Foundation
import WebKit

/// Reads and clears claude.ai cookies in WebKit's shared default store so URLSession polls share clearance cookies
/// with Ready Room's sign-in window and built-in WEB browser.
enum ClaudeCookieBridge {
    @MainActor
    static func allCookies() async -> [HTTPCookie] {
        await WKWebsiteDataStore.default().httpCookieStore.allCookies()
    }

    @MainActor
    static func clearClaudeCookies() async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cookies = await store.allCookies()
        for cookie in cookies {
            let domain = cookie.domain.lowercased()
            if domain.contains("claude.ai") || domain.contains("anthropic.com") {
                await store.deleteCookie(cookie)
            }
        }
    }
}

/// Interactive WKWebView window for signing into claude.ai or refreshing Cloudflare clearance cookies.
/// Uses a regular NSWindow (not NSPanel) so switching to a password manager never hides it.
@MainActor
final class ClaudeAuthWindow: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
    private enum Mode {
        case signIn(onFound: (String, Date?, [HTTPCookie]) -> Void)
        case refreshClearance(onDone: ([HTTPCookie]) -> Void)
    }

    private var window: NSWindow?
    private var webView: WKWebView?
    private var popupWindow: NSWindow?
    private var popupWebView: WKWebView?
    private var pollTimer: Timer?
    private var observingStore = false
    private var mode: Mode?
    private var finished = false
    private var pollsSinceLoginLeft = 0
    private var reloadAttempts = 0
    private var sessionID = UUID()

    func openSignIn(clearExisting: Bool, onFound: @escaping (String, Date?, [HTTPCookie]) -> Void) {
        teardown()
        let id = UUID()
        sessionID = id
        finished = false
        pollsSinceLoginLeft = 0
        reloadAttempts = 0
        mode = .signIn(onFound: onFound)

        let web = makeWebView()
        showWindow(title: "Sign In to claude.ai", webView: web)

        if clearExisting {
            Task { @MainActor [weak self] in
                await ClaudeCookieBridge.clearClaudeCookies()
                guard let self, self.sessionID == id, !self.finished else { return }
                self.startObservingCookies()
                self.load("https://claude.ai/login")
            }
        } else {
            startObservingCookies()
            load("https://claude.ai/login")
        }
    }

    func openRefreshClearance(onDone: @escaping ([HTTPCookie]) -> Void) {
        teardown()
        sessionID = UUID()
        finished = false
        pollsSinceLoginLeft = 0
        reloadAttempts = 0
        mode = .refreshClearance(onDone: onDone)

        let web = makeWebView()
        showWindow(title: "Refresh claude.ai Session", webView: web)
        load("https://claude.ai/")
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let web = WKWebView(frame: .zero, configuration: config)
        web.customUserAgent = BrowserUserAgent.current
        web.navigationDelegate = self
        web.uiDelegate = self
        webView = web
        return web
    }

    private func showWindow(title: String, webView: WKWebView) {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 680),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = title
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = webView
        win.center()
        window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    private func load(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        webView?.load(URLRequest(url: url))
    }

    private func startObservingCookies() {
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.add(self)
        observingStore = true

        // WKHTTPCookieStoreObserver can miss Set-Cookie from WebKit's network process on SPAs, so poll every 1 s.
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func pollTick() {
        guard !finished, case .signIn = mode else { return }
        checkCookies()
        guard let webView, let url = webView.url,
              let host = url.host?.lowercased(), host.contains("claude.ai"),
              !url.path.lowercased().contains("login") else {
            pollsSinceLoginLeft = 0
            return
        }
        pollsSinceLoginLeft += 1
        if pollsSinceLoginLeft >= 3 && reloadAttempts < 3 {
            pollsSinceLoginLeft = 0
            reloadAttempts += 1
            webView.reloadFromOrigin()
        }
    }

    private func checkCookies() {
        guard !finished, case .signIn = mode else { return }
        let id = sessionID
        Task { @MainActor [weak self] in
            let cookies = await ClaudeCookieBridge.allCookies()
            guard let self, self.sessionID == id, !self.finished else { return }
            guard let found = ClaudeCookies.sessionCookie(in: cookies) else { return }
            guard case .signIn(let onFound) = self.mode else { return }
            self.finished = true
            self.teardown()
            onFound(found.value, found.expiresAt, cookies)
        }
    }

    private func teardown() {
        pollTimer?.invalidate()
        pollTimer = nil
        if observingStore {
            WKWebsiteDataStore.default().httpCookieStore.remove(self)
            observingStore = false
        }
        closePopup()
        if let webView {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.removeFromSuperview()
            self.webView = nil
        }
        if let win = window {
            win.delegate = nil
            win.contentView = nil
            win.orderOut(nil)
            win.close()
            self.window = nil
        }
        mode = nil
    }

    private func closePopup() {
        if let popupWebView {
            popupWebView.stopLoading()
            popupWebView.navigationDelegate = nil
            popupWebView.uiDelegate = nil
            popupWebView.removeFromSuperview()
            self.popupWebView = nil
        }
        if let popupWindow {
            popupWindow.delegate = nil
            popupWindow.contentView = nil
            popupWindow.orderOut(nil)
            popupWindow.close()
            self.popupWindow = nil
        }
    }

    // MARK: Delegates

    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        checkCookies()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !finished, webView === self.webView else { return }
        switch mode {
        case .signIn:
            checkCookies()
        case .refreshClearance:
            guard let host = webView.url?.host?.lowercased(), host.contains("claude.ai") else { return }
            let id = sessionID
            Task { @MainActor [weak self] in
                let title = (try? await webView.evaluateJavaScript("document.title") as? String) ?? ""
                guard let self, self.sessionID == id, !self.finished else { return }
                guard !title.localizedCaseInsensitiveContains("Just a moment") else { return }
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard self.sessionID == id, !self.finished else { return }
                let cookies = await ClaudeCookieBridge.allCookies()
                guard self.sessionID == id, !self.finished else { return }
                guard case .refreshClearance(let onDone) = self.mode else { return }
                self.finished = true
                self.teardown()
                onDone(cookies)
            }
        case nil:
            break
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        closePopup()
        let popup = WKWebView(frame: NSRect(x: 0, y: 0, width: 500, height: 600), configuration: configuration)
        popup.customUserAgent = BrowserUserAgent.current
        popup.navigationDelegate = self
        popup.uiDelegate = self

        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Sign In"
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = popup
        panel.center()
        panel.makeKeyAndOrderFront(nil)

        popupWindow = panel
        popupWebView = popup
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === popupWebView {
            closePopup()
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closed = notification.object as? NSWindow else { return }
        if closed === popupWindow {
            closePopup()
            return
        }
        guard closed === window, !finished else { return }
        let previousMode = mode
        finished = true
        teardown()
        if case .refreshClearance(let onDone) = previousMode {
            Task { @MainActor in
                let cookies = await ClaudeCookieBridge.allCookies()
                onDone(cookies)
            }
        }
    }
}
