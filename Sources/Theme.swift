import SwiftUI

/// Color roles for the panel. Pick a theme with "theme" in config.json; override any role with "colors".
struct Theme {
    static let names = ["titan", "enterprise", "grayscale", "outline", "picard"]

    static let palettes: [String: [String: String]] = [
        // Titan.DS: slate and gunmetal frames, steel blue, peach and coral.
        "titan": [
            "railTop": "#54596E", "railAtmos": "#2B4E66", "railCore": "#6F748C", "railAgenda": "#54596E", "subAgenda": "#F29D7D", "cap": "#98A0B8",
            "accent": "#F29D7D", "pillNow": "#EF7257", "pillNext": "#3E6F92", "pill": "#6F748C", "pillAllDay": "#313749",
            "ruleToday": "#F29D7D", "ruleDay": "#54596E", "line": "#3E6F92", "lineDim": "#313749", "info": "#78C0E8",
            "meterOk": "#78C0E8", "warn": "#F6B26B", "alert": "#EF5A3C", "labelHi": "#98A0B8", "text": "#D6D9E4", "dim": "#8A90A6",
        ],
        // Enterprise-G: lavender-gray and navy frames, sky-blue linework, orange accents.
        "enterprise": [
            "railTop": "#6B7392", "railAtmos": "#2C4A78", "railCore": "#4F5674", "railAgenda": "#6B7392", "subAgenda": "#F0643C", "cap": "#9AA1BD",
            "accent": "#FF7A45", "pillNow": "#F0643C", "pillNext": "#3F7FD0", "pill": "#5C6383", "pillAllDay": "#2B3046",
            "ruleToday": "#FF7A45", "ruleDay": "#3F7FD0", "line": "#3F7FD0", "lineDim": "#2C3C5C", "info": "#6FB8F0",
            "meterOk": "#4A9AE8", "warn": "#FFB347", "alert": "#FF4F2E", "labelHi": "#B7BDD6", "text": "#E6E9F5", "dim": "#949AB8",
        ],
        // Grayscale: Titan.DS with the color drained out.
        "grayscale": [
            "railTop": "#8A8A8A", "railAtmos": "#5C5C5C", "railCore": "#707070", "railAgenda": "#8A8A8A", "subAgenda": "#D0D0D0", "cap": "#A8A8A8",
            "accent": "#FFFFFF", "pillNow": "#F2F2F2", "pillNext": "#BDBDBD", "pill": "#6E6E6E", "pillAllDay": "#3C3C3C",
            "ruleToday": "#E0E0E0", "ruleDay": "#7A7A7A", "line": "#9A9A9A", "lineDim": "#4A4A4A", "info": "#D6D6D6",
            "meterOk": "#CFCFCF", "warn": "#FFFFFF", "alert": "#FFFFFF", "labelHi": "#C8C8C8", "text": "#F2F2F2", "dim": "#9A9A9A",
        ],
        // Outline: the frame drawn as strokes; only the current event is solid.
        "outline": [
            "railTop": "#E8E8E8", "railAtmos": "#9A9A9A", "railCore": "#9A9A9A", "railAgenda": "#E8E8E8", "subAgenda": "#9A9A9A", "cap": "#9A9A9A",
            "accent": "#FFFFFF", "pillNow": "#F2F2F2", "pillNext": "#E8E8E8", "pill": "#8A8A8A", "pillAllDay": "#5A5A5A",
            "ruleToday": "#E8E8E8", "ruleDay": "#8A8A8A", "line": "#9A9A9A", "lineDim": "#5A5A5A", "info": "#D6D6D6",
            "meterOk": "#E0E0E0", "warn": "#FFD27A", "alert": "#FF6A4D", "labelHi": "#C8C8C8", "text": "#F2F2F2", "dim": "#9A9A9A",
        ],
        // Picard: red, blue and gray.
        "picard": [
            "railTop": "#D93A3A", "railAtmos": "#4F7BFF", "railCore": "#868AA6", "railAgenda": "#A8232B", "subAgenda": "#868AA6", "cap": "#868AA6",
            "accent": "#FF7457", "pillNow": "#D93A3A", "pillNext": "#4F7BFF", "pill": "#868AA6", "pillAllDay": "#4C4F66",
            "ruleToday": "#4F7BFF", "ruleDay": "#2A4DB8", "line": "#4F7BFF", "lineDim": "#2A4DB8", "info": "#A6BEFF",
            "meterOk": "#4F7BFF", "warn": "#FFB347", "alert": "#FF7457", "labelHi": "#C6C9DA", "text": "#EEF1FF", "dim": "#A9AECA",
        ],
    ]

    let name: String
    let outline: Bool
    private let hex: [String: String]

    init(name: String, overrides: [String: String] = [:]) {
        let key = Theme.palettes[name] == nil ? "titan" : name
        self.name = key
        self.outline = key == "outline"
        self.hex = (Theme.palettes[key] ?? [:]).merging(overrides) { _, new in new }
    }

    func hexValue(_ role: String) -> String { hex[role] ?? "#888888" }

    /// `theme("accent")`
    func callAsFunction(_ role: String) -> Color { Color(hex: hexValue(role)) }

    /// Dark text on light surfaces, the theme's text color on dark ones.
    func ink(onHex h: String) -> Color {
        Theme.luminance(h) > 0.3 ? Color(hex: "#07080D") : self("text")
    }

    static func luminance(_ h: String) -> Double {
        guard let v = UInt32(h.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) else { return 0 }
        func lin(_ c: UInt32) -> Double {
            let x = Double(c) / 255
            return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin((v >> 16) & 255) + 0.7152 * lin((v >> 8) & 255) + 0.0722 * lin(v & 255)
    }
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x888888
        self.init(.sRGB,
                  red: Double((v >> 16) & 255) / 255,
                  green: Double((v >> 8) & 255) / 255,
                  blue: Double(v & 255) / 255,
                  opacity: 1)
    }
}
