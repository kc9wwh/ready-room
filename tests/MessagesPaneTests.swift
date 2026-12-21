import Foundation

let messagesPaneTests: [(String, () throws -> Void)] = [
    ("testMessagesStatusNeverBlank", testMessagesStatusNeverBlank),
    ("testMessagesLinkDestination", testMessagesLinkDestination),
    ("testMessagesSignInScreens", testMessagesSignInScreens),
    ("testMessagesTitleBadge", testMessagesTitleBadge),
    ("testMessagesUnreadParse", testMessagesUnreadParse),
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

func testMessagesSignInScreens() {
    check(MessagesPane.needsSignIn(url: "https://accounts.google.com/signin/v2/identifier",
                                   title: "Sign in", text: ""), "Google sign-in")
    check(MessagesPane.needsSignIn(url: "https://messages.google.com/web/authentication",
                                   title: "Messages for web", text: ""), "the QR pairing path")
    check(MessagesPane.needsSignIn(url: "https://messages.google.com/web",
                                   title: "Messages for web", text: "Pair your phone. Scan the QR code."),
          "the QR pairing screen")
    check(MessagesPane.needsSignIn(url: "https://messages.google.com/web/conversations",
                                   title: "Messages for web",
                                   text: "Messages is open in another browser. Use here to continue."),
          "the session takeover screen")
    check(!MessagesPane.needsSignIn(url: "https://messages.google.com/web/conversations",
                                    title: "Messages for web", text: "13:42 good morning"),
          "a normal conversation is not a sign-in screen")
}

func testMessagesTitleBadge() {
    check(MessagesPane.titleBadge("(3) Messages for web") == 3, "a leading badge")
    check(MessagesPane.titleBadge("Messages for web (2)") == 2, "a trailing badge")
    check(MessagesPane.titleBadge("Messages for web") == nil, "no badge")
    check(MessagesPane.titleBadge("(x) Messages") == nil, "a non-numeric parenthetical is not a badge")
}

func testMessagesUnreadParse() {
    let domUnread = #"{"url":"https://messages.google.com/web/conversations","title":"Messages for web","text":"","listPresent":true,"unreadRows":2,"faviconBadged":false}"#
    check(MessagesPane.parseUnread(Data(domUnread.utf8)) == true, "unread rows in the conversation list")
    let domClear = #"{"url":"https://messages.google.com/web/conversations","title":"(2) Messages for web","text":"","listPresent":true,"unreadRows":0,"faviconBadged":true}"#
    check(MessagesPane.parseUnread(Data(domClear.utf8)) == false,
          "a mounted list clears even with a stale title badge and favicon")
    let titleOnly = #"{"url":"https://messages.google.com/web/conversations/abc","title":"(1) Messages for web","text":"","listPresent":false,"unreadRows":null,"faviconBadged":false}"#
    check(MessagesPane.parseUnread(Data(titleOnly.utf8)) == true, "an unmounted list falls back to the title badge")
    let faviconOnly = #"{"url":"https://messages.google.com/web/conversations/abc","title":"Messages for web","text":"","listPresent":false,"unreadRows":null,"faviconBadged":true}"#
    check(MessagesPane.parseUnread(Data(faviconOnly.utf8)) == true, "an unmounted list falls back to a badged favicon")
    let quiet = #"{"url":"https://messages.google.com/web/conversations/abc","title":"Messages for web","text":"","listPresent":false,"unreadRows":null,"faviconBadged":false}"#
    check(MessagesPane.parseUnread(Data(quiet.utf8)) == false, "no list and no signals reads caught up")
    let signIn = #"{"url":"https://accounts.google.com/signin","title":"Sign in","text":"","listPresent":false,"unreadRows":null,"faviconBadged":false}"#
    check(MessagesPane.parseUnread(Data(signIn.utf8)) == nil, "a sign-in wall returns nil")
    let takeover = #"{"url":"https://messages.google.com/web/conversations","title":"Messages for web","text":"Messages is open in another browser. Use here.","listPresent":false,"unreadRows":null,"faviconBadged":true}"#
    check(MessagesPane.parseUnread(Data(takeover.utf8)) == nil, "the takeover screen returns nil")
    check(MessagesPane.parseUnread(Data("not json".utf8)) == nil, "a malformed payload returns nil")
}
