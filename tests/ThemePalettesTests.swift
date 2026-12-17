import Foundation

let themePalettesTests: [(String, () throws -> Void)] = [
    ("testTitanMatchesTheSnapTable", testTitanMatchesTheSnapTable),
    ("testEveryPaletteHasNumeral", testEveryPaletteHasNumeral),
    ("testNonTitanPalettesAreUnchanged", testNonTitanPalettesAreUnchanged),
]

private let paletteNames = ["titan", "enterprise", "grayscale", "outline", "picard"]

/// The palettes as they were before the R2 snap; non-titan themes keep these values and only gain
/// `numeral`, which is their `text`.
private let preR2Palettes: [String: [String: String]] = [
    "enterprise": [
        "railTop": "#6B7392", "railAtmos": "#2C4A78", "railCore": "#4F5674", "railAgenda": "#6B7392", "subAgenda": "#F0643C", "cap": "#9AA1BD",
        "accent": "#FF7A45", "pillNow": "#F0643C", "pillNext": "#3F7FD0", "pill": "#5C6383", "pillAllDay": "#2B3046",
        "ruleToday": "#FF7A45", "ruleDay": "#3F7FD0", "line": "#3F7FD0", "lineDim": "#2C3C5C", "info": "#6FB8F0",
        "meterOk": "#4A9AE8", "ok": "#5CCB9B", "warn": "#FFB347", "alert": "#FF4F2E", "labelHi": "#B7BDD6", "text": "#E6E9F5", "dim": "#949AB8",
    ],
    "grayscale": [
        "railTop": "#8A8A8A", "railAtmos": "#5C5C5C", "railCore": "#707070", "railAgenda": "#8A8A8A", "subAgenda": "#D0D0D0", "cap": "#A8A8A8",
        "accent": "#FFFFFF", "pillNow": "#F2F2F2", "pillNext": "#BDBDBD", "pill": "#6E6E6E", "pillAllDay": "#3C3C3C",
        "ruleToday": "#E0E0E0", "ruleDay": "#7A7A7A", "line": "#9A9A9A", "lineDim": "#4A4A4A", "info": "#D6D6D6",
        "meterOk": "#CFCFCF", "ok": "#CFCFCF", "warn": "#FFFFFF", "alert": "#FFFFFF", "labelHi": "#C8C8C8", "text": "#F2F2F2", "dim": "#9A9A9A",
    ],
    "outline": [
        "railTop": "#E8E8E8", "railAtmos": "#9A9A9A", "railCore": "#9A9A9A", "railAgenda": "#E8E8E8", "subAgenda": "#9A9A9A", "cap": "#9A9A9A",
        "accent": "#FFFFFF", "pillNow": "#F2F2F2", "pillNext": "#E8E8E8", "pill": "#8A8A8A", "pillAllDay": "#5A5A5A",
        "ruleToday": "#E8E8E8", "ruleDay": "#8A8A8A", "line": "#9A9A9A", "lineDim": "#5A5A5A", "info": "#D6D6D6",
        "meterOk": "#E0E0E0", "ok": "#E0E0E0", "warn": "#FFD27A", "alert": "#FF6A4D", "labelHi": "#C8C8C8", "text": "#F2F2F2", "dim": "#9A9A9A",
    ],
    "picard": [
        "railTop": "#D93A3A", "railAtmos": "#4F7BFF", "railCore": "#868AA6", "railAgenda": "#A8232B", "subAgenda": "#868AA6", "cap": "#868AA6",
        "accent": "#FF7457", "pillNow": "#D93A3A", "pillNext": "#4F7BFF", "pill": "#868AA6", "pillAllDay": "#4C4F66",
        "ruleToday": "#4F7BFF", "ruleDay": "#2A4DB8", "line": "#4F7BFF", "lineDim": "#2A4DB8", "info": "#A6BEFF",
        "meterOk": "#4F7BFF", "ok": "#5BC49A", "warn": "#FFB347", "alert": "#FF7457", "labelHi": "#C6C9DA", "text": "#EEF1FF", "dim": "#A9AECA",
    ],
]

private func normalizedHex(_ hex: String?) -> String? {
    guard let hex else { return nil }
    return hex.replacingOccurrences(of: "#", with: "").uppercased()
}

/// The role/hex rows under "## Titan palette snap" in docs/design/lcars-r2.md.
private func snapTable() -> [String: String]? {
    guard let text = try? String(contentsOfFile: "docs/design/lcars-r2.md", encoding: .utf8),
          let start = text.range(of: "## Titan palette snap") else { return nil }
    var table: [String: String] = [:]
    for line in text[start.lowerBound...].split(separator: "\n") {
        let cells = line.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard cells.count >= 3, !cells[1].isEmpty else { continue }
        let role = cells[1], value = cells[2]
        guard let hex = value.split(separator: " ").first.map(String.init),
              hex.count == 6, hex.allSatisfy({ $0.isHexDigit }) else { continue }
        table[role] = hex.uppercased()
    }
    return table.isEmpty ? nil : table
}

func testTitanMatchesTheSnapTable() {
    guard let snap = snapTable() else {
        check(false, "could not read the titan snap table from docs/design/lcars-r2.md")
        return
    }
    guard let titan = ThemePalettes.all["titan"] else {
        check(false, "no titan palette")
        return
    }
    check(Set(titan.keys) == Set(snap.keys), "titan roles \(titan.keys.sorted()) != snap \(snap.keys.sorted())")
    for (role, hex) in snap {
        check(normalizedHex(titan[role]) == hex, "titan \(role) \(titan[role] ?? "missing") != \(hex)")
    }
}

func testEveryPaletteHasNumeral() {
    for name in paletteNames {
        guard let palette = ThemePalettes.all[name] else {
            check(false, "missing palette \(name)")
            continue
        }
        check(palette["numeral"] != nil, "\(name) has no numeral")
    }
}

/// The few fills moved by a few steps so their ink reaches 4.5:1 (see docs/design/lcars-r2.md).
private let contrastNudges: [String: [String: String]] = [
    "enterprise": ["railTop": "#6F7796", "railAgenda": "#6F7796"],
    "grayscale": ["railCore": "#6E6E6E"],
    "picard": ["railTop": "#DB3C3C", "pillNow": "#DB3C3C"],
]

func testNonTitanPalettesAreUnchanged() {
    for (name, base) in preR2Palettes {
        var expected = base
        expected["numeral"] = base["text"]
        expected.merge(contrastNudges[name] ?? [:]) { _, new in new }
        guard let palette = ThemePalettes.all[name] else {
            check(false, "missing palette \(name)")
            continue
        }
        check(Set(palette.keys) == Set(expected.keys), "\(name) roles \(palette.keys.sorted()) != \(expected.keys.sorted())")
        for (role, hex) in expected {
            check(palette[role] == hex, "\(name) \(role) \(palette[role] ?? "missing") != \(hex)")
        }
    }
}
