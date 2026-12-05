import Foundation

/// The glass pane behind the panel, from `"glass"` (on/off) and `"glassTint"` in config.json.
/// Both are set from the menu bar's Glass menu: a switch and a tint slider.
struct GlassStyle: Equatable {
    /// Clear glass, the lightest setting.
    static let defaultTint = 0.05
    /// The darkest the slider goes. Past this the glass reads as a dark card rather than glass.
    static let maxTint = 0.2
    /// Named levels are accepted too: `"glass": "light"` is glass on at that tint.
    private static let named: [String: Double] = ["clear": 0.05, "light": 0.2, "medium": 0.2, "dark": 0.2]

    var on: Bool
    /// Black laid over the glass, 0 (clear) to `maxTint`.
    var tint: Double

    init(on: Bool, tint: Double) {
        self.on = on
        self.tint = min(max(tint, 0), GlassStyle.maxTint)
    }

    /// From the config's raw values: `glass` may be a Bool or one of the earlier names.
    init(on raw: Any?, tint rawTint: Double?) {
        let name = (raw as? String)?.lowercased()
        let on = (raw as? Bool) ?? (name.map { $0 != "off" && GlassStyle.named[$0] != nil } ?? false)
        self.init(on: on, tint: rawTint ?? name.flatMap { GlassStyle.named[$0] } ?? GlassStyle.defaultTint)
    }
}
