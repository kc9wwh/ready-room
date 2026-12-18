import Foundation

/// Slack's own unread state from its client.counts API, which the page calls with its session.
/// The sidebar can't give this: it renders only the rows in view, collapsed sections hide theirs,
/// and the Unreads nav item carries no number.
struct SlackCounts: Equatable {
    /// Conversations (channels, DMs, group DMs) with unread messages, leaving out muted
    /// conversations that hold no mention (Slack's own unread badge ignores those).
    var unread: Int
    /// Mentions across those conversations and threads.
    var mentions: Int
    /// Unread Activity items: the sum of Slack's `activity_v2` categories.
    var activity: Int

    /// The API's reply, or nil for an error or anything else, so a failure never reads as caught up.
    static func parse(_ data: Data) -> SlackCounts? {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.ok else { return nil }
        let muted = Set(reply.muted ?? [])
        let rows = (reply.channels ?? []) + (reply.ims ?? []) + (reply.mpims ?? [])
        let unread = rows.filter { row in
            guard row.has_unreads == true else { return false }
            let isMuted = row.id.map(muted.contains) ?? false
            return !isMuted || (row.mention_count ?? 0) > 0
        }.count
        let mentions = rows.reduce(0) { $0 + ($1.mention_count ?? 0) } + (reply.threads?.mention_count ?? 0)
        let activity = (reply.activity_v2 ?? [:]).values.reduce(0, +)
        return SlackCounts(unread: unread, mentions: mentions, activity: activity)
    }

    private struct Reply: Decodable {
        var ok: Bool
        var channels: [Row]?
        var ims: [Row]?
        var mpims: [Row]?
        var threads: Row?
        var muted: [String]?
        var activity_v2: [String: Int]?
    }

    private struct Row: Decodable {
        var id: String?
        var has_unreads: Bool?
        var mention_count: Int?
    }
}
