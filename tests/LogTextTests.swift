import Foundation

let logTextTests: [(String, () throws -> Void)] = [
    ("testLogLinkShowsItsLabel", testLogLinkShowsItsLabel),
    ("testLogBareURLShowsItsHost", testLogBareURLShowsItsHost),
    ("testLogKeepsPlainText", testLogKeepsPlainText),
]

private func links(_ s: AttributedString) -> [String] { s.runs.compactMap { $0.link?.absoluteString } }

/// Her reply on 2026-12-05 put a whole pre-filled issue link in the LOG, percent-encoding and all.
func testLogLinkShowsItsLabel() {
    let url = "https://github.com/fleetdm/fleet/issues/new?title=Software%20patch&body=-%20%5B%20%5D%20Gong%20snippet&labels=%3Aproduct%2Ccustomer-sanchez"
    let shown = LogText.attributed("The draft is saved.\n\n**[Create Issue on GitHub →](\(url))**\n\nNothing has been filed.")
    check(String(shown.characters) == "The draft is saved.\n\nCreate Issue on GitHub →\n\nNothing has been filed.",
          "shown \(String(shown.characters))")
    check(links(shown) == [url], "label doesn't open the link: \(links(shown))")
    let named = LogText.attributed("[\(url)](\(url))")
    check(String(named.characters) == "github.com\u{00A0}↗" && links(named) == [url], "a link named by its URL: \(String(named.characters))")
}

func testLogBareURLShowsItsHost() {
    let gong = "https://us-65885.app.gong.io/call?id=8415549847240033864"
    let shown = LogText.attributed("The call is at \(gong). Or see https://www.fleetdm.com/docs/using-fleet/a_(b)")
    check(String(shown.characters) == "The call is at us-65885.app.gong.io\u{00A0}↗. Or see fleetdm.com\u{00A0}↗", "shown \(String(shown.characters))")
    check(links(shown) == [gong, "https://www.fleetdm.com/docs/using-fleet/a_(b)"], "links \(links(shown))")
}

func testLogKeepsPlainText() {
    let reply = "Two things to check:\n- The label `customer-sanchez` came from Pylon.\n- The Gong snippet is still TODO.\n\nSaved in missions/2026-12-05-fr/draft.md."
    let shown = String(LogText.attributed(reply).characters)
    check(shown == reply.replacingOccurrences(of: "`", with: ""), "shown \(shown)")
}
