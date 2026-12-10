let daxDisplayTests: [(String, () throws -> Void)] = [
    ("testDisplayKeysDefault", testDisplayKeysDefault),
    ("testDisplayKeysParse", testDisplayKeysParse),
    ("testSettingKeyReplaces", testSettingKeyReplaces),
    ("testSettingKeyInserts", testSettingKeyInserts),
    ("testSettingKeyOnlyTouchesDax", testSettingKeyOnlyTouchesDax),
    ("testSettingKeyNeedsDaxBlock", testSettingKeyNeedsDaxBlock),
    ("testSettingKeyKeepsCRLF", testSettingKeyKeepsCRLF),
    ("testSettingKeyAfterBOM", testSettingKeyAfterBOM),
    ("testAllowExtraParsesAndSplices", testAllowExtraParsesAndSplices),
]

func testDisplayKeysDefault() {
    let d = DaxConfig(json: [:])
    check(d.display == .flyout && d.visualizer == .ring && d.visualizerInFlyout, "defaults \(d)")
}

func testDisplayKeysParse() {
    let d = DaxConfig(json: ["display": "panel", "visualizer": "mesh", "visualizerInFlyout": false])
    check(d.display == .panel && d.visualizer == .mesh && !d.visualizerInFlyout, "parsed \(d)")
    let loose = DaxConfig(json: ["display": " Panel ", "visualizer": "RING"])
    check(loose.display == .panel && loose.visualizer == .ring, "case and spaces \(loose)")
    let bad = DaxConfig(json: ["display": "window", "visualizer": 3, "visualizerInFlyout": "yes"])
    check(bad.display == .flyout && bad.visualizer == .ring && bad.visualizerInFlyout, "bad values \(bad)")
}

func testSettingKeyReplaces() {
    let text = "{\n  \"theme\": \"titan\",\n  \"dax\": {\n    \"enabled\": true,\n    \"display\": \"flyout\",\n    \"name\": \"DAX\"\n  }\n}\n"
    let want = "{\n  \"theme\": \"titan\",\n  \"dax\": {\n    \"enabled\": true,\n    \"display\": \"panel\",\n    \"name\": \"DAX\"\n  }\n}\n"
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: text) == want, "replace")
}

func testSettingKeyInserts() {
    let text = "{\n  \"dax\": {\n    \"enabled\": true\n  }\n}\n"
    let want = "{\n  \"dax\": {\n    \"visualizer\": \"bloom\",\n    \"enabled\": true\n  }\n}\n"
    check(DaxConfig.settingKey("visualizer", to: "\"bloom\"", in: text) == want, "insert multi-line")
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: "{\"dax\": {}}") == "{\"dax\": {\"display\": \"panel\"}}", "insert empty")
}

func testSettingKeyOnlyTouchesDax() {
    let oneLine = "{\"display\": \"x\", \"dax\": {\"display\": null, \"enabled\": true}}"
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: oneLine)
          == "{\"display\": \"x\", \"dax\": {\"display\": \"panel\", \"enabled\": true}}", "one line, null, top-level twin")
    let inString = "{\"dax\": {\"name\": \"\\\"display\\\": 1\", \"enabled\": true}}"
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: inString)
          == "{\"dax\": {\"display\": \"panel\", \"name\": \"\\\"display\\\": 1\", \"enabled\": true}}", "key text inside a string")
    let nested = "{\"dax\": {\"extra\": {\"display\": 1}, \"display\": true}}"
    check(DaxConfig.settingKey("display", to: "false", in: nested)
          == "{\"dax\": {\"extra\": {\"display\": 1}, \"display\": false}}", "deeper key left alone")
}

func testSettingKeyNeedsDaxBlock() {
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: "{\"theme\": \"titan\"}") == nil, "no dax block")
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: "not json") == nil, "not an object")
}

func testSettingKeyKeepsCRLF() {
    // A file saved with Windows line breaks: the inserted key copies the first key's \r\n and indent.
    let text = "{\r\n  \"dax\": {\r\n    \"enabled\": true\r\n  }\r\n}\r\n"
    let want = "{\r\n  \"dax\": {\r\n    \"visualizer\": \"bloom\",\r\n    \"enabled\": true\r\n  }\r\n}\r\n"
    check(DaxConfig.settingKey("visualizer", to: "\"bloom\"", in: text).map { Array($0.utf8) } == Array(want.utf8), "insert with CRLF")
    let replaced = "{\r\n  \"dax\": {\r\n    \"visualizer\": \"mesh\",\r\n    \"enabled\": true\r\n  }\r\n}\r\n"
    check(DaxConfig.settingKey("visualizer", to: "\"mesh\"", in: want).map { Array($0.utf8) } == Array(replaced.utf8), "replace with CRLF")
}

func testAllowExtraParsesAndSplices() {
    let d = DaxConfig(json: ["allowExtra": ["Write(/a/b)", 7, "Bash(ls)", ""]])
    check(d.allowExtra == ["Write(/a/b)", "Bash(ls)"], "allowExtra \(d.allowExtra)")
    check(DaxConfig(json: [:]).allowExtra.isEmpty, "allowExtra isn't added by default")
    // allow and allowExtra are separate: a configured allow list doesn't replace the saved rules.
    let both = DaxConfig(json: ["allow": ["X"], "allowExtra": ["Write(/a)"]])
    check(both.allow == ["X"] && both.allowExtra == ["Write(/a)"], "allow \(both.allow) extra \(both.allowExtra)")

    let text = "{\"dax\": {\"enabled\": true}}"
    let literal = #"["Write(/a/b)","Bash(ls)"]"#
    check(DaxConfig.settingKey("allowExtra", to: literal, in: text)
          == #"{"dax": {"allowExtra": ["Write(/a/b)","Bash(ls)"], "enabled": true}}"#, "insert an array")
}

func testSettingKeyAfterBOM() {
    // JSONSerialization reads a file that starts with a UTF-8 byte order mark; the writer works after it and keeps it.
    let bom = "\u{FEFF}"
    check(Array(bom.utf8) == [0xEF, 0xBB, 0xBF], "test BOM bytes")
    let insert = DaxConfig.settingKey("display", to: "\"panel\"", in: bom + "{\"dax\": {}}")
    check(insert.map { Array($0.utf8) } == Array((bom + "{\"dax\": {\"display\": \"panel\"}}").utf8),
          "insert after BOM: \(String(describing: insert))")
    let text = bom + "{\n  \"dax\": {\n    \"display\": \"flyout\"\n  }\n}\n"
    let replace = DaxConfig.settingKey("display", to: "\"panel\"", in: text)
    check(replace.map { Array($0.utf8) } == Array((bom + "{\n  \"dax\": {\n    \"display\": \"panel\"\n  }\n}\n").utf8),
          "replace after BOM: \(String(describing: replace))")
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: bom + "{\"theme\": \"titan\"}") == nil, "BOM, no dax block")
}
