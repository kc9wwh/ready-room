let daxDisplayTests: [(String, () throws -> Void)] = [
    ("testDisplayKeysDefault", testDisplayKeysDefault),
    ("testDisplayKeysParse", testDisplayKeysParse),
    ("testSettingKeyReplaces", testSettingKeyReplaces),
    ("testSettingKeyInserts", testSettingKeyInserts),
    ("testSettingKeyOnlyTouchesDax", testSettingKeyOnlyTouchesDax),
    ("testSettingKeyNeedsDaxBlock", testSettingKeyNeedsDaxBlock),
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
