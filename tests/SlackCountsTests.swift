import Foundation

let slackCountsTests: [(String, () throws -> Void)] = [
    ("testSlackCountsUnreadConversations", testSlackCountsUnreadConversations),
    ("testSlackCountsCaughtUp", testSlackCountsCaughtUp),
    ("testSlackCountsFailureIsUnknown", testSlackCountsFailureIsUnknown),
]

private func counts(_ json: String) -> SlackCounts? {
    SlackCounts.parse(Data(json.utf8))
}

/// The live shape: 5 channels and a DM with unreads while the sidebar showed no badge on Unreads.
func testSlackCountsUnreadConversations() {
    let got = counts("""
    {"ok":true,
     "channels":[{"id":"C1","has_unreads":true,"mention_count":0},{"id":"C2","has_unreads":false,"mention_count":0},
                 {"id":"C3","has_unreads":true,"mention_count":2},{"id":"C4","has_unreads":true}],
     "ims":[{"id":"D1","has_unreads":true,"mention_count":1},{"id":"D2","has_unreads":false,"mention_count":0}],
     "mpims":[{"id":"G1","has_unreads":true,"mention_count":0}],
     "threads":{"has_unreads":true,"mention_count":1}}
    """)
    check(got?.unread == 5, "conversations with unreads, not messages or badges: \(String(describing: got))")
    check(got?.mentions == 4, "mentions across channels, DMs and threads: \(String(describing: got))")
}

func testSlackCountsCaughtUp() {
    let got = counts("""
    {"ok":true,"channels":[{"id":"C1","has_unreads":false,"mention_count":0}],"ims":[],"mpims":[],
     "threads":{"has_unreads":false,"mention_count":0}}
    """)
    check(got?.unread == 0, "nothing unread is caught up")
    check(got?.mentions == 0, "no mentions")
}

func testSlackCountsFailureIsUnknown() {
    check(counts(#"{"ok":false,"error":"invalid_auth"}"#) == nil, "an API error is unknown, never caught up")
    check(counts("not json") == nil, "garbage is unknown")
    check(counts("null") == nil, "the page had no token")
}
