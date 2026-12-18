import Foundation

let slackCountsTests: [(String, () throws -> Void)] = [
    ("testSlackCountsUnreadConversations", testSlackCountsUnreadConversations),
    ("testSlackCountsMutedConversations", testSlackCountsMutedConversations),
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
     "threads":{"has_unreads":true,"mention_count":1},
     "activity_v2":{"thread_v2":2,"at_user":1,"dm":0}}
    """)
    check(got?.unread == 5, "conversations with unreads, not messages or badges: \(String(describing: got))")
    check(got?.mentions == 4, "mentions across channels, DMs and threads: \(String(describing: got))")
    check(got?.activity == 3, "activity is the sum of activity_v2: \(String(describing: got))")
}

/// Muted conversations carry has_unreads in client.counts but Slack's badge ignores them unless
/// they hold a mention; the page script learns which ids are muted from users.prefs.get.
func testSlackCountsMutedConversations() {
    let got = counts("""
    {"ok":true,
     "channels":[{"id":"C1","has_unreads":true,"mention_count":0},{"id":"C2","has_unreads":true,"mention_count":2},
                 {"id":"C3","has_unreads":true,"mention_count":0}],
     "ims":[],"mpims":[],"threads":{"has_unreads":false,"mention_count":0},
     "muted":["C1","C2"],"activity_v2":{"thread_v2":0,"channel":0}}
    """)
    check(got?.unread == 2, "muted with no mention skipped, muted with mention and unmuted kept: \(String(describing: got))")
    check(got?.mentions == 2, "muted mentions still count: \(String(describing: got))")
    check(got?.activity == 0, "empty activity_v2 is caught up")
}

func testSlackCountsCaughtUp() {
    let got = counts("""
    {"ok":true,"channels":[{"id":"C1","has_unreads":false,"mention_count":0}],"ims":[],"mpims":[],
     "threads":{"has_unreads":false,"mention_count":0},"activity_v2":{"at_user":0}}
    """)
    check(got?.unread == 0, "nothing unread is caught up")
    check(got?.mentions == 0, "no mentions")
    check(got?.activity == 0, "no activity")
}

func testSlackCountsFailureIsUnknown() {
    check(counts(#"{"ok":false,"error":"invalid_auth"}"#) == nil, "an API error is unknown, never caught up")
    check(counts("not json") == nil, "garbage is unknown")
    check(counts("null") == nil, "the page had no token")
}
