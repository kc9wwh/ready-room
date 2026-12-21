import Foundation

let webOpenPanelTests: [(String, () throws -> Void)] = [
    ("testWebOpenPanelOptionsFollowRequest", testWebOpenPanelOptionsFollowRequest),
    ("testWebOpenPanelLevelTracksActiveApp", testWebOpenPanelLevelTracksActiveApp),
    ("testWebOpenPanelResultNeedsConfirmAndURLs", testWebOpenPanelResultNeedsConfirmAndURLs),
    ("testWebOpenPanelCompletionFiresOnce", testWebOpenPanelCompletionFiresOnce),
    ("testWebOpenPanelPresenterRaisesAboveFloatingPanes", testWebOpenPanelPresenterRaisesAboveFloatingPanes),
    ("testSlackAndMessagesHookFileUploads", testSlackAndMessagesHookFileUploads),
    ("testDocksHoldFocusDuringOpenPanel", testDocksHoldFocusDuringOpenPanel),
]

func testWebOpenPanelOptionsFollowRequest() {
    let single = WebOpenPanelOptions.make(allowsMultipleSelection: false, allowsDirectories: false)
    check(single == WebOpenPanelOptions.Values(canChooseFiles: true, canChooseDirectories: false,
                                               allowsMultipleSelection: false),
          "single file upload chooses files only")
    let dirs = WebOpenPanelOptions.make(allowsMultipleSelection: true, allowsDirectories: true)
    check(dirs == WebOpenPanelOptions.Values(canChooseFiles: true, canChooseDirectories: true,
                                             allowsMultipleSelection: true),
          "directory request allows directories and multiple picks")
}

func testWebOpenPanelLevelTracksActiveApp() {
    check(WebOpenPanelRules.level(appActive: true) == .modalPanel, "active: above floating panes")
    check(WebOpenPanelRules.level(appActive: false) == .normal, "inactive: normal level")
}

func testWebOpenPanelResultNeedsConfirmAndURLs() {
    let url = URL(fileURLWithPath: "/tmp/emoji.png")
    check(WebOpenPanelRules.result(confirmed: true, urls: [url]) == [url], "confirmed pick returns URLs")
    check(WebOpenPanelRules.result(confirmed: false, urls: [url]) == nil, "cancel returns nil")
    check(WebOpenPanelRules.result(confirmed: true, urls: []) == nil, "empty pick returns nil")
}

func testWebOpenPanelCompletionFiresOnce() {
    var calls: [[URL]?] = []
    let completion = WebOpenPanelCompletion { calls.append($0) }
    let url = URL(fileURLWithPath: "/tmp/emoji.png")
    completion.complete([url])
    completion.complete([url])
    completion.cancel()
    check(calls.count == 1 && calls.first! == [url], "completes exactly once with the URLs")

    var cancelCalls: [[URL]?] = []
    let cancelled = WebOpenPanelCompletion { cancelCalls.append($0) }
    cancelled.cancel()
    cancelled.complete([url])
    check(cancelCalls.count == 1 && cancelCalls.first! == nil, "cancel completes exactly once with nil")

    var deinitCalls: [[URL]?] = []
    var dropped: WebOpenPanelCompletion? = WebOpenPanelCompletion { deinitCalls.append($0) }
    check(dropped != nil, "held while pending")
    dropped = nil
    check(deinitCalls.count == 1 && deinitCalls.first! == nil, "dropping a pending completion resolves it with nil")
}

func testWebOpenPanelPresenterRaisesAboveFloatingPanes() throws {
    let presenter = try String(contentsOfFile: "Sources/WebOpenPanel.swift", encoding: .utf8)
    check(presenter.contains("NSOpenPanel()"), "uses Finder's NSOpenPanel")
    check(presenter.contains("WebOpenPanelRules.level(appActive: NSApp.isActive)"),
          "tracks the active app so the panel never floats over another app")
    check(presenter.contains("panel.level = WebOpenPanelRules.level") && presenter.contains("orderFrontRegardless"),
          "re-asserts its level right after begin")
    check(presenter.contains(".moveToActiveSpace") && presenter.contains(".fullScreenAuxiliary"),
          "joins the active Space and works over full screen")
    check(presenter.contains("panel.begin"), "runs modeless so dock timers keep going")
    check(presenter.contains("WebOpenPanelCompletion"), "guards WebKit's completion handler")
    check(presenter.contains("panel.cancel(nil)") && presenter.contains("panel.orderOut(nil)"),
          "cancel dismisses the dialog")
}

func testSlackAndMessagesHookFileUploads() throws {
    for (name, path) in [("Slack", "Sources/SlackModel.swift"), ("Messages", "Sources/MessagesModel.swift")] {
        let source = try String(contentsOfFile: path, encoding: .utf8)
        check(source.contains("WebOpenPanelPresenter()"), "\(name) owns a presenter")
        check(source.contains("runOpenPanelWith parameters: WKOpenPanelParameters"), "\(name) implements WKUIDelegate's open-panel hook")
        check(source.contains("completionHandler: completionHandler)"), "\(name) forwards WebKit's completion handler")
        let hook = source.slice(from: "runOpenPanelWith parameters", to: "func webView(_ webView: WKWebView, createWebViewWith")
            ?? source.slice(from: "runOpenPanelWith parameters", to: "\n}")
        check(hook?.contains("openPanel.present(") == true, "\(name) routes the request to the presenter")
        check(source.contains("openPanel.cancel()"), "\(name) cancels the dialog when the pane closes")
    }
    let slack = try String(contentsOfFile: "Sources/SlackModel.swift", encoding: .utf8)
    let hook = slack.slice(from: "runOpenPanelWith parameters", to: "/// A pop-up request")
    check(hook?.contains("markDockUserOpened()") == true, "a user upload from the boot dock claims the dock")
}

func testDocksHoldFocusDuringOpenPanel() throws {
    let flyout = try String(contentsOfFile: "Sources/Flyout.swift", encoding: .utf8)
    check(flyout.contains("var presentingModal = false"), "FlyoutWindow tracks a presented modal panel")
    check(flyout.contains("OverlayLevel.isFocused(appActive: NSApp.isActive"), "level rule keeps the dock focused while modal")
    check(flyout.contains("if focused != wasFocused { onFocusChange?(focused) }"),
          "focus changes notify the owner once, so the side panel follows")
    for (name, path) in [("Slack", "Sources/SlackDockWindow.swift"), ("Messages", "Sources/MessagesDockWindow.swift")] {
        let dock = try String(contentsOfFile: path, encoding: .utf8)
        check(dock.contains("var isFocused: Bool { window.isFocused }"),
              "\(name) dock reports the modal-aware focus")
        check(dock.contains("func beginModal()"), "\(name) dock can hold focus for a modal panel")
        let end = dock.slice(from: "func endModal(restoreFocus: Bool)", to: "\n    }\n\n    func open(")
            ?? dock.slice(from: "func endModal(restoreFocus: Bool)", to: "func open(frame:")
        check(end?.contains("window.takeFocus()") == true && end?.contains("focusPage()") == true,
              "\(name) dock restores keyboard focus after the dialog closes")
        if let end {
            let restore = end.range(of: "window.takeFocus()")?.lowerBound
            let clear = end.range(of: "window.presentingModal = false")?.lowerBound
            check(restore != nil && clear != nil && restore! < clear!,
                  "\(name) dock restores focus before clearing presentingModal, so it never drops to the desktop")
        }
        let becomeKey = dock.slice(from: "window.onBecomeKey", to: "var isOpen")
        check(becomeKey?.contains("focusPage()") == true, "\(name) dock still hands the page the keyboard when key")
        check(becomeKey?.contains("onFocusChange") == false,
              "\(name) dock does not double-report focus from onBecomeKey")
    }
}

private extension String {
    func slice(from: String, to: String) -> String? {
        guard let start = range(of: from)?.lowerBound,
              let end = range(of: to, range: start..<endIndex)?.lowerBound else { return nil }
        return String(self[start..<end])
    }
}
