import Foundation

let toolStatusTests: [(String, () throws -> Void)] = [
    ("testToolStatusBuiltIns", testToolStatusBuiltIns),
    ("testToolStatusConnectors", testToolStatusConnectors),
    ("testToolStatusConnectorsByID", testToolStatusConnectorsByID),
    ("testToolStatusFallbacksAndLength", testToolStatusFallbacksAndLength),
    ("testToolStatusSeveralAtOnce", testToolStatusSeveralAtOnce),
]

private func input(_ fields: [String: String]) -> JSONValue { .object(fields.mapValues { .string($0) }) }

func testToolStatusBuiltIns() {
    let cases: [(String, JSONValue?, String)] = [
        ("Read", input(["file_path": "/Users/you/repos/dax/CLAUDE.md"]), "READING CLAUDE.MD…"),
        ("Read", nil, "READING A FILE…"),
        ("Write", input(["file_path": "/tmp/notes.txt", "content": "hi"]), "WRITING NOTES.TXT…"),
        ("Edit", input(["file_path": "/tmp/agenda.md"]), "EDITING AGENDA.MD…"),
        ("Bash", input(["command": "ls -la ~/repos", "description": "List the repos folder"]), "LIST THE REPOS FOLDER…"),
        ("Bash", input(["command": "mdfind -name agenda"]), "RUNNING A COMMAND…"),
        ("Grep", input(["pattern": "renewal"]), "SEARCHING FILES…"),
        ("Glob", input(["pattern": "**/*.md"]), "SEARCHING FILES…"),
        ("WebSearch", input(["query": "weather eau claire"]), "SEARCHING THE WEB…"),
        ("WebFetch", input(["url": "https://forecast.weather.gov/MapClick.php?lat=44.8"]), "READING FORECAST.WEATHER.GOV…"),
        ("WebFetch", input(["url": "not a url"]), "READING THE WEB…"),
        ("Skill", input(["skill": "morning-ritual:morning-ritual"]), "RUNNING MORNING RITUAL…"),
        ("Skill", input(["skill": "stop-slop"]), "RUNNING STOP SLOP…"),
        ("Agent", input(["description": "Find the vendor thread"]), "SENDING AN AGENT…"),
        ("Task", nil, "SENDING AN AGENT…"),
        ("TodoWrite", nil, "PLANNING…"),
        ("ToolSearch", input(["query": "slack"]), "LOADING TOOLS…"),
    ]
    for (tool, inp, want) in cases {
        let got = ToolStatus.line(tool, input: inp)
        check(got == want, "\(tool): \(got), want \(want)")
    }
}

func testToolStatusConnectors() {
    let cases: [(String, String)] = [
        ("mcp__claude_ai_Slack__slack_search_public_and_private", "SEARCHING SLACK…"),
        ("mcp__claude_ai_Slack__slack_read_thread", "READING SLACK…"),
        ("mcp__claude_ai_Slack__slack_send_message", "SENDING VIA SLACK…"),
        ("mcp__claude_ai_Gmail__search_threads", "SEARCHING MAIL…"),
        ("mcp__claude_ai_Gmail__get_thread", "READING MAIL…"),
        ("mcp__claude_ai_Gmail__create_draft", "WRITING IN MAIL…"),
        ("mcp__claude_ai_Google_Calendar__list_events", "CHECKING CALENDAR…"),
        ("mcp__claude_ai_Google_Drive__search_files", "SEARCHING DRIVE…"),
        ("mcp__github__issue_read", "READING GITHUB…"),
        ("mcp__fleet__get_hosts", "READING FLEET…"),
        ("mcp__fleet__run_live_query", "RUNNING LIVE QUERY…"),
        ("mcp__plugin_voicemode_voicemode__converse", "USING VOICEMODE…"),
    ]
    for (tool, want) in cases {
        let got = ToolStatus.line(tool, input: nil)
        check(got == want, "\(tool): \(got), want \(want)")
    }
}

func testToolStatusConnectorsByID() {
    // claude.ai connectors can be named by an id that says nothing: the action has to.
    let id = "mcp__5fcb4fbd-7fec-4c08-a148-ee709caf9134__"
    let cases: [(String, String)] = [
        ("slack_send_message", "SENDING VIA SLACK…"),
        ("slack_search_channels", "SEARCHING SLACK…"),
        ("search_threads", "SEARCHING MAIL…"),
        ("get_message", "READING MESSAGE…"),
        ("create_draft", "WRITING IN MAIL…"),
        ("list_events", "CHECKING CALENDAR…"),
        ("search_events", "SEARCHING CALENDAR…"),
        ("read_file_content", "READING FILE CONTENT…"),
        ("ask", "USING ASK…"),
    ]
    for (action, want) in cases {
        let got = ToolStatus.line(id + action, input: nil)
        check(got == want, "\(action): \(got), want \(want)")
    }
}

func testToolStatusFallbacksAndLength() {
    check(ToolStatus.line("ExitPlanMode", input: nil) == "USING EXIT PLAN MODE…", "unknown built-in \(ToolStatus.line("ExitPlanMode", input: nil))")
    let description = String(repeating: "Count the lines in every file ", count: 4)
    let long = ToolStatus.line("Bash", input: input(["command": "x", "description": description]))
    let shown = String(long.dropLast())
    check(long.count <= ToolStatus.maxLength && long.hasSuffix("…") && !shown.hasSuffix("…"), "not cut short once: \(long) (\(long.count))")
    // Cut between words.
    let full = description.uppercased()
    check(full.hasPrefix(shown) && full.dropFirst(shown.count).first == " ", "cut mid-word: \(long)")
    let file = ToolStatus.line("Read", input: input(["file_path": "/tmp/" + String(repeating: "a", count: 80) + ".md"]))
    check(file.count <= ToolStatus.maxLength, "long file name: \(file)")
    check(ToolStatus.line("Bash", input: input(["command": "ls", "description": "  "])) == "RUNNING A COMMAND…", "blank description")
}

func testToolStatusSeveralAtOnce() {
    let calls = [ToolCall(name: "Read", input: input(["file_path": "/a/b/notes.md"])),
                 ToolCall(name: "Grep", input: input(["pattern": "x"])),
                 ToolCall(name: "WebSearch", input: nil)]
    check(ToolStatus.line(calls) == "READING NOTES.MD… +2", "several \(String(describing: ToolStatus.line(calls)))")
    check(ToolStatus.line(Array(calls.prefix(1))) == "READING NOTES.MD…", "one \(String(describing: ToolStatus.line(Array(calls.prefix(1)))))")
    check(ToolStatus.line([]) == nil, "none")
}
