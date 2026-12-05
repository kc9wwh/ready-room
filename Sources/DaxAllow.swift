import Foundation

extension DaxConfig {
    /// The read-only tools Dax and her missions use without asking: Gong transcripts and search, GitHub issue and
    /// label reads (MCP and gh), Slack reads and search, Gmail, Calendar, Drive, Docs, Sheets and Slides reads,
    /// Salesforce, Pylon and Fleet reads, MacWhisper, skills, and a mission's issue_link tool.
    /// Nothing that sends, creates, updates, schedules or deletes. Names as Claude Code listed them on 2026-12-05,
    /// in a `claude -p` init event (claude.ai connectors) and in Dax's folder (github, fleet, mac-whisper). Built-in
    /// reads (Read, read-only Bash, WebFetch, WebSearch) are already allowed by Dax's settings.
    static let defaultAllow: [String] = [
        "Skill",
        "mcp__ready-room-mission__issue_link",
        "mcp__claude_ai_Gong__get_transcript",
        "mcp__claude_ai_Gong__search_conversations",
        "mcp__claude_ai_Gong__research_conversations",
        "mcp__claude_ai_Gong__search_crm_entities",
        "mcp__claude_ai_Gong__search_person_entities",
        "mcp__claude_ai_Gong__get_session_context",
        "mcp__claude_ai_Gong__ask_account",
        "mcp__claude_ai_Gong__ask_deal",
        "mcp__github__issue_read",
        "mcp__github__list_issues",
        "mcp__github__search_issues",
        "mcp__github__get_label",
        "mcp__github__list_issue_types",
        // Missions reach for the gh CLI too; these read and never change anything.
        "Bash(gh issue list:*)",
        "Bash(gh issue view:*)",
        "Bash(gh search issues:*)",
        "Bash(gh search prs:*)",
        "Bash(gh label list:*)",
        "Bash(gh pr list:*)",
        "Bash(gh pr view:*)",
        "mcp__claude_ai_Slack__slack_read_channel",
        "mcp__claude_ai_Slack__slack_read_thread",
        "mcp__claude_ai_Slack__slack_read_canvas",
        "mcp__claude_ai_Slack__slack_read_user_profile",
        "mcp__claude_ai_Slack__slack_search_channels",
        "mcp__claude_ai_Slack__slack_search_public",
        "mcp__claude_ai_Slack__slack_search_public_and_private",
        "mcp__claude_ai_Slack__slack_search_users",
        "mcp__claude_ai_Gmail__search_threads",
        "mcp__claude_ai_Gmail__get_thread",
        "mcp__claude_ai_Gmail__get_message",
        "mcp__claude_ai_Gmail__list_drafts",
        "mcp__claude_ai_Gmail__get_draft",
        "mcp__claude_ai_Gmail__list_labels",
        "mcp__claude_ai_Google_Calendar__list_calendars",
        "mcp__claude_ai_Google_Calendar__list_events",
        "mcp__claude_ai_Google_Calendar__get_event",
        "mcp__claude_ai_Google_Calendar__search_events",
        "mcp__claude_ai_Google_Calendar__suggest_time",
        "mcp__claude_ai_Google_Drive__search_files",
        "mcp__claude_ai_Google_Drive__list_recent_files",
        "mcp__claude_ai_Google_Drive__read_file_content",
        "mcp__claude_ai_Google_Drive__get_file_metadata",
        "mcp__claude_ai_Google_Drive__list_shared_drives",
        "mcp__claude_ai_Google_Drive__get_shared_drive_metadata",
        "mcp__claude_ai_Google_Docs__read_doc",
        "mcp__claude_ai_Google_Sheets__get_spreadsheet",
        "mcp__claude_ai_Google_Sheets__get_values",
        "mcp__claude_ai_Google_Slides__read_presentation",
        "mcp__claude_ai_Google_Slides__read_slide_page",
        "mcp__claude_ai_Salesforce__describe",
        "mcp__claude_ai_Salesforce__discover",
        "mcp__claude_ai_Salesforce__dispatch_readonly",
        "mcp__claude_ai_Pylon__get_account",
        "mcp__claude_ai_Pylon__get_account_notes",
        "mcp__claude_ai_Pylon__search_accounts",
        "mcp__claude_ai_Pylon__get_issue",
        "mcp__claude_ai_Pylon__get_issue_messages",
        "mcp__claude_ai_Pylon__get_issue_threads",
        "mcp__claude_ai_Pylon__search_issues",
        "mcp__claude_ai_Pylon__get_feature_request",
        "mcp__claude_ai_Pylon__search_feature_requests",
        "mcp__claude_ai_Pylon__get_contact",
        "mcp__claude_ai_Pylon__search_contacts",
        "mcp__claude_ai_Pylon__get_call_recording",
        "mcp__claude_ai_Pylon__search_call_recordings",
        "mcp__claude_ai_Pylon__get_activities",
        "mcp__claude_ai_Pylon__list_tags",
        "mcp__fleet__get_aggregate_platforms",
        "mcp__fleet__get_endpoints",
        "mcp__fleet__get_fleets",
        "mcp__fleet__get_host",
        "mcp__fleet__get_host_policies",
        "mcp__fleet__get_host_users",
        "mcp__fleet__get_labels",
        "mcp__fleet__get_osquery_schema",
        "mcp__fleet__get_policies",
        "mcp__fleet__get_policy_compliance",
        "mcp__fleet__get_policy_hosts",
        "mcp__fleet__get_queries",
        "mcp__fleet__get_software",
        "mcp__fleet__get_total_system_count",
        "mcp__fleet__get_vetted_queries",
        "mcp__fleet__get_vulnerability_hosts",
        "mcp__fleet__get_vulnerability_impact",
        "mcp__mac-whisper__search_meetings",
        "mcp__mac-whisper__get_meeting",
    ]

    /// The gong-snippet skill computes its links with `scripts/gong_link.py`. The skill's folder depends on how it
    /// was installed, so the rules are built from wherever it is under `~/.claude/skills`, two levels deep at most.
    static func gongScriptRules(home: URL) -> [String] {
        let skills = home.appendingPathComponent(".claude/skills").path
        let script = "gong-snippet/scripts/gong_link.py"
        let fm = FileManager.default
        // Paths built from names, so they stay as `home` spells them rather than as the file system resolves them.
        func children(_ dir: String) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { !$0.hasPrefix(".") }.sorted().map { "\(dir)/\($0)" }
        }
        let level1 = children(skills)
        let roots = [skills] + level1 + level1.flatMap(children)
        guard let found = roots.map({ "\($0)/\(script)" }).first(where: fm.fileExists) else { return [] }
        return ["Bash(python3 \(found):*)", "Bash(python \(found):*)"]
    }
}
