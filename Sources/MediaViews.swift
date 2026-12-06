import SwiftUI

// The MEDIA section's own views: the AUDIO / VIDEO tabs on its rail, and the gap VIDEO leaves for the player.

/// A tab drawn on a section's rail, under its code. The panel draws it; MediaTabsWindow takes its clicks.
struct RailTab: Identifiable {
    let label: String
    let active: Bool
    var id: String { label }
}

/// Reports where the rail drew its tabs.
struct RailTabsFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

/// Reports where VIDEO left room for the player.
struct VideoSlotFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

/// The player's gap: about twice AUDIO's height, the shape that worked in the spike (320 × 260).
/// Until a player covers it, it reads NO SIGNAL.
struct VideoSlot: View {
    @ObservedObject var model: Model

    static let aspect: CGFloat = 320.0 / 260.0

    var body: some View {
        let t = model.theme
        Color.clear
            .aspectRatio(VideoSlot.aspect, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                VStack(spacing: 4) {
                    Text("NO SIGNAL").font(lfont(16)).tracking(1.2)
                    Text("VIEWSCREEN STANDBY").font(lfont(11)).tracking(0.9).opacity(0.7)
                }
                .foregroundColor(t("dim"))
            }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(t("dim").opacity(0.3), lineWidth: 1))
            .background(GeometryReader { g in
                Color.clear.preference(key: VideoSlotFrame.self, value: g.frame(in: .named(RootView.space)))
            })
    }
}
