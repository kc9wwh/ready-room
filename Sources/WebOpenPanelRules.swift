import Foundation

// Pure rules for a web view's file dialog (NSOpenPanel), so tests/run.sh can test them without AppKit.

/// How a file dialog is configured from WebKit's request: uploads always choose files, directories only
/// when the page asks for them.
enum WebOpenPanelOptions {
    struct Values: Equatable {
        let canChooseFiles: Bool
        let canChooseDirectories: Bool
        let allowsMultipleSelection: Bool
    }

    static func make(allowsMultipleSelection: Bool, allowsDirectories: Bool) -> Values {
        Values(canChooseFiles: true, canChooseDirectories: allowsDirectories,
               allowsMultipleSelection: allowsMultipleSelection)
    }
}

/// Where the file dialog sits: over floating panes while Ready Room is active, normal otherwise.
enum WebOpenPanelLevel: Equatable {
    case normal, modalPanel
}

enum WebOpenPanelRules {
    static func level(appActive: Bool) -> WebOpenPanelLevel {
        appActive ? .modalPanel : .normal
    }

    /// What the page receives back: chosen URLs only after a confirm with a non-empty selection.
    static func result(confirmed: Bool, urls: [URL]) -> [URL]? {
        confirmed && !urls.isEmpty ? urls : nil
    }
}

/// Guarantees WebKit's open-panel completion handler runs exactly once, even when the dock closes or the
/// presenter is torn down while the dialog is still up.
final class WebOpenPanelCompletion {
    private var handler: (([URL]?) -> Void)?

    init(_ handler: @escaping ([URL]?) -> Void) {
        self.handler = handler
    }

    func complete(_ urls: [URL]?) {
        guard let handler else { return }
        self.handler = nil
        handler(urls)
    }

    func cancel() {
        complete(nil)
    }

    deinit {
        handler?(nil)
    }
}
