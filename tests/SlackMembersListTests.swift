import AppKit
import WebKit

let slackMembersListTests: [(String, () throws -> Void)] = [
    ("testSlackMembersListKeepsItsHeightWhenScrolled", testSlackMembersListKeepsItsHeightWhenScrolled),
    ("testSlackModelInjectsMembersListFix", testSlackModelInjectsMembersListFix),
]

/// Slack's own rules for the Members tab: a search row above a list that fills the rest.
private let membersPage = """
<!DOCTYPE html><style>
.p-ia_details_popover__members { display: flex; flex-direction: column; height: 600px; }
.p-ia_details_popover__members_search_input_wrapper { padding: 0 28px 16px; display: flex; }
.p-ia_details_popover__members_search_input_wrapper--scrolled { border-bottom: 1px solid rgb(1, 2, 3); }
.p-ia_details_popover__members_list { flex: 1; }
</style>
<div class="p-ia_details_popover__members">
  <div id="row" class="p-ia_details_popover__members_search_input_wrapper"><div style="height: 36px"></div></div>
  <div id="list" class="p-ia_details_popover__members_list"></div>
</div>
"""

private final class PageLoad: NSObject, WKNavigationDelegate {
    var done = false
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done = true }
}

private func wait(_ done: () -> Bool) {
    let deadline = Date().addingTimeInterval(20)
    while !done(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
}

/// Slack resets a filtered list to the top on any height change, so scrolling must not cause one.
func testSlackMembersListKeepsItsHeightWhenScrolled() {
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 700))
    let load = PageLoad()
    web.navigationDelegate = load
    web.loadHTMLString(membersPage, baseURL: nil)
    wait { load.done }
    check(load.done, "the test page loads")

    var result: [String: Any]?
    var finished = false
    web.evaluateJavaScript(SlackMembersList.script + """
    ;(() => {
      const row = document.getElementById('row'), list = document.getElementById('list');
      const height = () => list.getBoundingClientRect().height;
      const top = height();
      row.classList.add('p-ia_details_popover__members_search_input_wrapper--scrolled');
      return { top, scrolled: height(), border: getComputedStyle(row).borderBottomColor };
    })()
    """) { value, _ in
        result = value as? [String: Any]
        finished = true
    }
    wait { finished }
    let top = result?["top"] as? Double, scrolled = result?["scrolled"] as? Double
    check(top != nil && top == scrolled,
          "the list keeps its height when scrolled: \(String(describing: top)) then \(String(describing: scrolled))")
    check(result?["border"] as? String == "rgb(1, 2, 3)", "Slack's scrolled border still shows")
}

func testSlackModelInjectsMembersListFix() throws {
    let model = try String(contentsOfFile: "Sources/SlackModel.swift", encoding: .utf8)
    check(model.contains("WKUserScript(source: SlackMembersList.script"), "the Slack page injects the Members list fix")
}
