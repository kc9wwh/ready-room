import Foundation

let messagesPaneTests: [(String, () throws -> Void)] = [
    ("testMessagesStatusNeverBlank", testMessagesStatusNeverBlank),
    ("testMessagesLinkDestination", testMessagesLinkDestination),
]

func testMessagesStatusNeverBlank() {
    check(MessagesPane.status(loaded: false) == "CONNECTING", MessagesPane.status(loaded: false))
    check(MessagesPane.status(loaded: true) == "READY", MessagesPane.status(loaded: true))
}

func testMessagesLinkDestination() {
    let thread = URL(string: "https://messages.google.com/web/conversations/abc")!
    check(MessagesPane.linkDestination(url: thread) == .stay, "the page itself stays in the pane")
    let signIn = URL(string: "https://accounts.google.com/signin/v2/identifier")!
    check(MessagesPane.linkDestination(url: signIn) == .stay, "the sign-in flow stays in the pane")
    let github = URL(string: "https://github.com/fleetdm/fleet/issues/1")!
    check(MessagesPane.linkDestination(url: github) == .external(github),
          "a web link from a chat opens in the browser, not in the pane")
    let mail = URL(string: "mailto:someone@example.com")!
    check(MessagesPane.linkDestination(url: mail) == .external(mail), "a mail link goes to the system handler")
    let lookalike = URL(string: "https://messages.google.com.evil.com/phish")!
    check(MessagesPane.linkDestination(url: lookalike) == .external(lookalike), "a lookalike host is not Google")
    check(MessagesPane.linkDestination(url: URL(string: "about:blank")) == .ignore, "a blank pop-up never blanks the pane")
    check(MessagesPane.linkDestination(url: URL(string: "javascript:alert(1)")) == .ignore, "a script link is dropped")
    check(MessagesPane.linkDestination(url: nil) == .ignore, "no URL is dropped")
}
