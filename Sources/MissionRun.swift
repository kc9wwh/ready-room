import Foundation

/// The system prompt appended to every mission run: nobody can answer it, so it decides, notes its
/// assumptions, never sends anything, and ends with a result block Ready Room reads (`MissionResult.parse`).
enum MissionRules {
    static func text(folder: String) -> String {
        """
        You are an away mission for Dax, Josh's assistant. Nobody can answer questions while you work: never ask, and never wait for an answer. When something is unclear, make the sensible call and note it as an assumption.
        - Work only toward the brief. Save anything you write in your folder: \(folder)
        - Find the customer's label with the tools you have. For call evidence, use the gong-snippet skill.
        - Never send, post, file, schedule or push anything. Prepare drafts and links instead.
        - To build a pre-filled GitHub issue link, call the issue_link tool. Don't run code to encode it.
        - When you're done, end your reply with a fenced block tagged mission-result holding JSON: {"summary": "<one line>", "links": [{"label": "<short>", "target": "<URL or absolute path>"}], "assumptions": ["<each call you made>"]}
        """
    }
}

/// A mission run's `claude -p` arguments. The prompt goes on stdin, as for Dax; permission prompts come back
/// over stdio, so Ready Room approves writes in the mission's folder and sends the rest to its card.
enum MissionArguments {
    /// Missions can't ask Josh anything, and VoiceMode isn't theirs to use.
    static let disallowed = ["AskUserQuestion", "mcp__plugin_voicemode_voicemode__converse", "mcp__plugin_voicemode_voicemode__service"]

    static func make(resume: String?, model: String, rules: String, allow: [String], mcpConfig: String) -> [String] {
        var args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                    "--include-partial-messages", "--permission-prompt-tool", "stdio",
                    "--model", model, "--append-system-prompt", rules,
                    "--allowedTools", allow.joined(separator: ","),
                    "--disallowedTools", disallowed.joined(separator: ","),
                    "--mcp-config", mcpConfig]
        if let resume { args += ["--resume", resume] }
        return args
    }
}

/// What a run is told.
enum MissionPrompt {
    static let restarted = "Ready Room restarted while you were working. Carry on where you left off."

    static func first(brief: String, folder: String) -> String {
        "\(brief)\n\nYour folder: \(folder)"
    }
}
