import AppKit
import WebKit

// Presents the Finder open panel a WKWebView asks for (`runOpenPanelWith`). Modeless so the dock's timers
// and COMMS keep running; raised above floating panes while Ready Room is active, dropped to normal when
// another app is in front, and dismissible when the owning pane closes.

@MainActor
final class WebOpenPanelPresenter {
    private var panel: NSOpenPanel?
    private var completion: WebOpenPanelCompletion?
    private var onEnd: ((Bool) -> Void)?
    private var observers: [NSObjectProtocol] = []

    func present(parameters: WKOpenPanelParameters, onStart: @escaping () -> Void, onEnd: @escaping (Bool) -> Void,
                 completionHandler: @escaping ([URL]?) -> Void) {
        // A second request replaces the first so no completion handler leaks.
        cancel()
        let panel = NSOpenPanel()
        let options = WebOpenPanelOptions.make(allowsMultipleSelection: parameters.allowsMultipleSelection,
                                               allowsDirectories: parameters.allowsDirectories)
        panel.canChooseFiles = options.canChooseFiles
        panel.canChooseDirectories = options.canChooseDirectories
        panel.allowsMultipleSelection = options.allowsMultipleSelection
        panel.resolvesAliases = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        self.panel = panel
        self.completion = WebOpenPanelCompletion(completionHandler)
        self.onEnd = onEnd
        NSApp.activate(ignoringOtherApps: true)
        onStart()
        panel.level = WebOpenPanelRules.level(appActive: NSApp.isActive).windowLevel
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateLevel() }
            })
        }
        panel.begin { [weak self] response in
            MainActor.assumeIsolated { self?.finish(response: response) }
        }
        // AppKit can reset the level while setting up the panel; raise it again right away.
        panel.level = WebOpenPanelRules.level(appActive: NSApp.isActive).windowLevel
        panel.orderFrontRegardless()
    }

    /// Dismisses an open panel and resolves its completion handler with nil (closing dock, switching pane).
    func cancel() {
        guard let panel else { return }
        let completion = self.completion
        let end = self.onEnd
        cleanup()
        completion?.cancel()
        end?(false)
        panel.cancel(nil)
        panel.orderOut(nil)
    }

    private func finish(response: NSApplication.ModalResponse) {
        guard let panel, let completion else { return }
        let urls = WebOpenPanelRules.result(confirmed: response == .OK, urls: panel.urls)
        let end = self.onEnd
        self.panel = nil
        self.completion = nil
        self.onEnd = nil
        removeObservers()
        completion.complete(urls)
        end?(true)
    }

    private func updateLevel() {
        guard let panel else { return }
        panel.level = WebOpenPanelRules.level(appActive: NSApp.isActive).windowLevel
    }

    private func cleanup() {
        panel = nil
        completion = nil
        onEnd = nil
        removeObservers()
    }

    private func removeObservers() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
    }
}

extension WebOpenPanelLevel {
    var windowLevel: NSWindow.Level {
        switch self {
        case .normal: return .normal
        case .modalPanel: return .modalPanel
        }
    }
}
