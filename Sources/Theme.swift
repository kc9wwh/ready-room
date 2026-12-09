import SwiftUI

/// Color roles for the panel. Pick a theme with "theme" in config.json; override any role with "colors".
struct Theme {
    static let names = ["titan", "enterprise", "grayscale", "outline", "picard"]

    let name: String
    let outline: Bool
    private let hex: [String: String]

    init(name: String, overrides: [String: String] = [:]) {
        let key = ThemePalettes.all[name] == nil ? "titan" : name
        self.name = key
        self.outline = key == "outline"
        self.hex = (ThemePalettes.all[key] ?? [:]).merging(overrides) { _, new in new }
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
