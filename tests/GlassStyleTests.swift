import Foundation

let glassStyleTests: [(String, () throws -> Void)] = [
    ("testGlassStyleReadsOnAndTint", testGlassStyleReadsOnAndTint),
    ("testGlassStyleDefaultsAndClamps", testGlassStyleDefaultsAndClamps),
    ("testGlassStyleReadsEarlierNamedLevels", testGlassStyleReadsEarlierNamedLevels),
    ("testSettingTopLevelReplacesExistingKey", testSettingTopLevelReplacesExistingKey),
    ("testSettingTopLevelReplacesScalarValues", testSettingTopLevelReplacesScalarValues),
    ("testSettingTopLevelInsertsMissingKey", testSettingTopLevelInsertsMissingKey),
]

func testGlassStyleReadsOnAndTint() {
    let g = GlassStyle(on: true, tint: 0.2)
    check(g.on && g.tint == 0.2, "on with tint: \(g)")
    check(!GlassStyle(on: false, tint: 0.2).on, "off")
    check(GlassStyle(on: nil, tint: nil) == GlassStyle(on: false, tint: GlassStyle.defaultTint), "missing keys: off, default tint")
}

func testGlassStyleDefaultsAndClamps() {
    check(GlassStyle(on: true, tint: 5).tint == GlassStyle.maxTint, "clamped to the darkest")
    check(GlassStyle(on: true, tint: -1).tint == 0, "clamped to clear")
    check(GlassStyle.maxTint < 1, "always some desktop shows through")
}

func testGlassStyleReadsEarlierNamedLevels() {
    // The first preview wrote "glass": "clear" and so on; those still read.
    check(GlassStyle(on: "clear", tint: nil) == GlassStyle(on: true, tint: 0.05), "clear")
    check(GlassStyle(on: "off", tint: nil).on == false, "off")
    check(GlassStyle(on: "medium", tint: 0.1).tint == 0.1, "an explicit tint wins over the name")
}

func testSettingTopLevelReplacesExistingKey() {
    let text = "{\n  \"theme\": \"titan\",\n  \"glass\": \"light\",\n  \"layout\": { \"left\": 14 }\n}\n"
    let out = AppConfig.settingTopLevel("glass", to: "true", in: text)
    check(out.contains("\"glass\": true,"), "replaced: \(out)")
    check(!out.contains("\"light\""), "old value gone")
    check(out.contains("\"theme\": \"titan\"") && out.contains("\"left\": 14"), "rest kept")
}

func testSettingTopLevelReplacesScalarValues() {
    let text = "{\n  \"glass\": true,\n  \"glassTint\": 0.05\n}\n"
    let out = AppConfig.settingTopLevel("glassTint", to: "0.2", in: text)
    check(out.contains("\"glassTint\": 0.2\n"), "number replaced: \(out)")
    check(out.contains("\"glass\": true,"), "neighbour untouched")
}

func testSettingTopLevelInsertsMissingKey() {
    let text = "{\n  \"theme\": \"titan\"\n}\n"
    let out = AppConfig.settingTopLevel("glassTint", to: "0.15", in: text)
    check(out.contains("\"glassTint\": 0.15,"), "inserted after the opening brace: \(out)")
    check((try? JSONSerialization.jsonObject(with: Data(out.utf8))) != nil, "still valid JSON")
}
