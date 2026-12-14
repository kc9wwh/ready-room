import AppKit
import WebKit

/// AppKit command routing that still works when the page, rather than the SwiftUI chrome, is first responder.
final class BrowserWebView: WKWebView {
    var onKey: ((BrowserKeyCommand) -> Void)?
    var onFocus: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKey()
        onFocus?()
        super.mouseDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifiers == .command, let key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }
        let command: BrowserKeyCommand?
        switch key {
        case "l": command = .address
        case "t": command = .newTab
        case "w": command = .close
        case "r": command = .reload
        case "[": command = .back
        case "]": command = .forward
        case "1"..."9": command = .select(Int(key) ?? 0)
        case "v":
            // Only the page's paste, and only when it's formatted: anything else takes the usual route.
            guard window?.firstResponder is BrowserWebView, BrowserPaste.converts(in: self) else {
                return super.performKeyEquivalent(with: event)
            }
            BrowserPaste.paste(nil, in: self)
            return true
        default: command = nil
        }
        guard let command else { return super.performKeyEquivalent(with: event) }
        onKey?(command)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            if fullscreenState == .enteringFullscreen || fullscreenState == .inFullscreen {
                super.keyDown(with: event)
            } else {
                onKey?(.cancel)
            }
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) { onKey?(.cancel) }
}

/// The browser's profiles. The rail and drawer share WebKit's default store unless
/// `browser.separateSession` gives the drawer its own: then its cookies and sign-ins stay apart, and the
/// stable identifier keeps them across launches.
enum BrowserDataStore {
    static let drawerID = UUID(uuidString: "6F1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9")!

    static func drawer(separate: Bool) -> WKWebsiteDataStore? {
        separate ? WKWebsiteDataStore(forIdentifier: drawerID) : nil
    }
}

/// The browser's real pages. Both windows use this one engine and profile; every tab owns one live WKWebView from
/// its first load until close. Popups use WebKit's configuration so their opener relationship works.
@MainActor
final class WebKitBrowserEngine: NSObject, BrowserEngine {
    var onChange: ((UUID, URL?, String) -> Void)?
    /// opener, new tab, its first URL. False means the window has no room and WebKit shouldn't open it.
    var onPopup: ((UUID, UUID, URL?) -> Bool)?
    /// A page called window.close(): its tab and the tab that opened it.
    var onPageClose: ((UUID, UUID?) -> Void)?
    var onKey: ((UUID, BrowserKeyCommand) -> Void)?
    var onFocus: ((UUID) -> Void)?

    private final class Page {
        let id: UUID
        let web: WKWebView
        let opener: UUID?
        var observations: [NSKeyValueObservation] = []

        init(id: UUID, web: WKWebView, opener: UUID?) {
            self.id = id
            self.web = web
            self.opener = opener
        }
    }

    private let dataStore: WKWebsiteDataStore
    private var pages: [UUID: Page] = [:]
    /// Active downloads reserve their destinations so two equal suggested names can't race to the same new path.
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]

    init(dataStore: WKWebsiteDataStore? = nil) {
        self.dataStore = dataStore ?? .default()
        super.init()
    }

    func pageView(for tab: UUID) -> NSView? {
        page(for: tab).web
    }

    func load(_ url: URL, in tab: UUID) {
        let web = page(for: tab).web
        if url.isFileURL {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            web.load(URLRequest(url: url))
        }
    }

    func goBack(_ tab: UUID) { pages[tab]?.web.goBack() }
    func goForward(_ tab: UUID) { pages[tab]?.web.goForward() }
    func reload(_ tab: UUID) { pages[tab]?.web.reload() }

    func focus(_ tab: UUID) {
        guard let web = pages[tab]?.web else { return }
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            web.window?.makeKey()
            web.window?.makeFirstResponder(web)
        }
    }

    func close(_ tab: UUID) {
        guard let page = pages.removeValue(forKey: tab) else { return }
        page.observations.forEach { $0.invalidate() }
        page.web.stopLoading()
        page.web.navigationDelegate = nil
        page.web.uiDelegate = nil
        page.web.removeFromSuperview()
    }

    func showPasswordManager(for tab: UUID) {
        guard let web = pages[tab]?.web else { return }
        // Keep the page as Universal Autofill's target, then use 1Password's documented Quick Access shortcut.
        restoreFocusAfterPasswords(web)
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.1password.1password").isEmpty
        if running {
            postQuickAccessShortcut()
            return
        }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.1password.1password") else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, _ in
            DispatchQueue.main.async {
                self.restoreFocusAfterPasswords(web)
                self.postQuickAccessShortcut()
            }
        }
    }

    private func restoreFocusAfterPasswords(_ web: WKWebView) {
        NSApp.activate(ignoringOtherApps: true)
        web.window?.makeKey()
        web.window?.makeFirstResponder(web)
    }

    private func postQuickAccessShortcut() {
        let shortcut = BrowserPasswordShortcut.quickAccess(macOSMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        var flags: CGEventFlags = []
        if shortcut.command { flags.insert(.maskCommand) }
        if shortcut.option { flags.insert(.maskAlternate) }
        if shortcut.shift { flags.insert(.maskShift) }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cgSessionEventTap)
        }
    }

    func selectedText(for tab: UUID) async -> String {
        await string(from: "String(window.getSelection ? window.getSelection() : '')", in: tab)
    }

    func pageText(for tab: UUID) async -> String {
        await string(from: "document.body ? document.body.innerText : ''", in: tab)
    }

    private func string(from script: String, in tab: UUID) async -> String {
        guard let web = pages[tab]?.web else { return "" }
        do {
            return try await web.evaluateJavaScript(script) as? String ?? ""
        } catch {
            return ""
        }
    }

    private func configuration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.isElementFullscreenEnabled = true
        return configuration
    }

    private func page(for tab: UUID) -> Page {
        if let page = pages[tab] { return page }
        return makePage(id: tab, configuration: configuration(), opener: nil)
    }

    @discardableResult
    private func makePage(id: UUID, configuration: WKWebViewConfiguration, opener: UUID?) -> Page {
        configuration.websiteDataStore = dataStore
        let web = BrowserWebView(frame: .zero, configuration: configuration)
        web.customUserAgent = BrowserUserAgent.current
        web.navigationDelegate = self
        web.uiDelegate = self
        web.onKey = { [weak self] command in
            Task { @MainActor in self?.onKey?(id, command) }
        }
        web.onFocus = { [weak self] in
            Task { @MainActor in self?.onFocus?(id) }
        }
        let page = Page(id: id, web: web, opener: opener)
        page.observations = [
            web.observe(\.url, options: [.initial, .new]) { [weak self] web, _ in
                Task { @MainActor in self?.changed(page: id, web) }
            },
            web.observe(\.title, options: [.initial, .new]) { [weak self] web, _ in
                Task { @MainActor in self?.changed(page: id, web) }
            },
        ]
        pages[id] = page
        return page
    }

    private func changed(page id: UUID, _ web: WKWebView) {
        guard pages[id] != nil else { return }
        onChange?(id, web.url, web.title ?? "")
    }

    private func tab(for web: WKWebView) -> UUID? {
        pages.first { $0.value.web === web }?.key
    }
}

extension WebKitBrowserEngine: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let opener = tab(for: webView) else { return nil }
        let id = UUID()
        let page = makePage(id: id, configuration: configuration, opener: opener)
        guard onPopup?(opener, id, navigationAction.request.url) == true else {
            close(id)
            return nil
        }
        // WebKit starts the request itself; loading it again here would break some OAuth flows.
        return page.web
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard let id = tab(for: webView) else { return }
        let opener = pages[id]?.opener
        if onPageClose == nil { close(id) } else { onPageClose?(id, opener) }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(BrowserMedia.allows(scheme: origin.protocol) ? .grant : .deny)
    }
}

extension WebKitBrowserEngine: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.shouldPerformDownload ? .download : .allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let response = navigationResponse.response as? HTTPURLResponse
        let attachment = BrowserDownload.isAttachment(response?.value(forHTTPHeaderField: "Content-Disposition"))
        decisionHandler(navigationResponse.canShowMIMEType && !attachment ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
}

extension WebKitBrowserEngine: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        let key = ObjectIdentifier(download)
        downloadDestinations.removeValue(forKey: key)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let reserved = Set(downloadDestinations.values.map(\.path))
            let destination = BrowserDownload.destination(in: directory, suggestedFilename: suggestedFilename) {
                reserved.contains($0) || FileManager.default.fileExists(atPath: $0)
            }
            downloadDestinations[key] = destination
            completionHandler(destination)
        } catch {
            NSLog("Ready Room: couldn't use Downloads: %@", error.localizedDescription)
            completionHandler(nil)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        NSLog("Ready Room: browser download failed: %@", error.localizedDescription)
    }
}
