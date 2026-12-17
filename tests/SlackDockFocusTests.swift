import Foundation

let slackDockFocusTests: [(String, () throws -> Void)] = [
    ("testSlackPageTakesKeyboardWhenDockOpens", testSlackPageTakesKeyboardWhenDockOpens),
]

/// The SLACK pill opens the pane, but the dock panel becoming key is not enough: key events go to
/// the window's first responder, and the hosted page only receives them once it *is* the first
/// responder. Without this, ⌘K and the page's other shortcuts need a click inside the pane first.
/// The TUI solves the same problem with TerminalKeyView; the Slack page follows the same rule.
func testSlackPageTakesKeyboardWhenDockOpens() throws {
    let model = try String(contentsOfFile: "Sources/SlackModel.swift", encoding: .utf8)
    let dock = try String(contentsOfFile: "Sources/SlackDockWindow.swift", encoding: .utf8)

    // The page itself claims the keyboard when it lands in a key window (the dock re-hosting it).
    check(model.contains("SlackPageView: WKWebView"), "the page is a WKWebView subclass that claims the keyboard")
    let pageView = model.slice(from: "final class SlackPageView", to: "private struct SlackScrape")
    check(pageView?.contains("initialFirstResponder = self") == true,
          "the page becomes the window's initial first responder, so re-keying restores it")
    check(pageView?.contains("window.isKeyWindow && window.firstResponder !== self") == true
          && pageView?.contains("window.makeFirstResponder(self)") == true,
          "the page takes focus when it is hosted in a key window")
    check(model.contains("SlackPageView(frame:"), "the docked page is built as the subclass")

    // The pane hands the page the keyboard when it becomes key, and again after opening
    // (SwiftUI re-hosts the page a beat after the panel is out).
    check(dock.contains("func focusPage()"), "SlackDockWindow can hand the page the keyboard")
    let focusPage = dock.slice(from: "private func focusPage()", to: "/// Mock Slack dark interior")
    check(focusPage?.contains("pageForDock") == true && focusPage?.contains("makeFirstResponder") == true
          && focusPage?.contains("initialFirstResponder") == true,
          "focusPage makes the hosted page the panel's first responder")
    let becomeKey = dock.slice(from: "window.onBecomeKey", to: "window.onResignKey")
    check(becomeKey?.contains("focusPage()") == true,
          "becoming key again restores the page's focus")
    let open = dock.slice(from: "func open(frame:", to: "func relayout(")
    check(open?.contains("DispatchQueue.main.async") == true && open?.contains("focusPage()") == true,
          "open schedules the page's focus once the re-host lands")
}

private extension String {
    /// The source between two markers, exclusive of the second.
    func slice(from: String, to: String) -> String? {
        guard let start = range(of: from)?.lowerBound,
              let end = range(of: to, range: start..<endIndex)?.lowerBound else { return nil }
        return String(self[start..<end])
    }
}