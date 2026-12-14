import SwiftUI

// The MEDIA section's own views: the AUDIO / VIDEO tabs on its rail, the animated AUDIO <-> VIDEO container,
// and the gap VIDEO leaves for the player.

/// A tab drawn on a section's rail, under its code. The panel draws it; MediaTabsWindow takes its clicks.
struct RailTab: Identifiable {
    let label: String
    let active: Bool
    var activeHex = "accent"
    /// The small code at the top of the first tab.
    var code: String? = nil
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

/// Identifies audio vs. video slots in MediaSlotLayout so missing Spotify never shifts subview indices.
struct MediaSlotKind: LayoutValueKey {
    static let defaultValue = 0
}

/// Smoothly interpolates MEDIA's content height between AUDIO and VIDEO, pinning AUDIO at the bottom and
/// letting VIDEO report its live growing/shrinking slot frame to VideoWindow.
struct MediaSlotLayout: Layout {
    let expansion: Double
    let hasAudio: Bool
    let minAudioHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 280
        let audioView = subviews.first { $0[MediaSlotKind.self] == 0 }
        let measured = audioView?.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
        let h = MediaSection.slotHeight(width: w, aspect: VideoSlot.aspect, audioHeight: measured,
                                        hasAudio: hasAudio, minAudioHeight: minAudioHeight, expansion: expansion)
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let audioView = subviews.first { $0[MediaSlotKind.self] == 0 }
        let videoView = subviews.first { $0[MediaSlotKind.self] == 1 }
        if let audioView {
            let measured = audioView.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            let audioH = hasAudio ? max(minAudioHeight, measured) : 0
            audioView.place(at: CGPoint(x: bounds.minX, y: bounds.maxY - audioH),
                            proposal: ProposedViewSize(width: bounds.width, height: audioH))
        }
        if let videoView {
            videoView.place(at: CGPoint(x: bounds.minX, y: bounds.minY),
                            proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
        }
    }
}

struct MediaPanel: View {
    @ObservedObject var model: Model
    var deckStub = false

    var body: some View {
        let p = model.mediaExpansion
        // Content height when the rail forces its minimum, avoiding a jump if the analyzer is off.
        let minAudioHeight = MediaSection.railMinHeight(tabs: 2, elbow: LCARSSpec.outerElbow(rail: LCARSSpec.railColumn))
        MediaSlotLayout(expansion: p, hasAudio: model.showSpotify, minAudioHeight: minAudioHeight) {
            if p < 1 {
                SpotifyPanel(model: model)
                    .padding(.top, 6)
                    .padding(.bottom, 10)
                    .padding(.leading, 14)
                    .padding(.trailing, 4)
                    .opacity(max(0, 1 - p * 2.5))
                    .layoutValue(key: MediaSlotKind.self, value: 0)
            }
            VideoSlot(model: model)
                .opacity(p)
                .layoutValue(key: MediaSlotKind.self, value: 1)
        }
        .overlay(alignment: .bottomTrailing) {
            if deckStub {
                LSegmentShape(first: false, last: true, radius: FlyoutWindow.barHeight / 2)
                    .fill(model.theme("pillNext"))
                    .frame(width: 14, height: FlyoutWindow.barHeight)
                    .padding(.bottom, 12)
            }
        }
        .clipped()
    }
}

/// The player's gap: about twice AUDIO's height, the shape that worked in the spike (320 × 260).
/// Until a player covers it, it hugs the 22 pt inner corner and reads NO SIGNAL.
struct VideoSlot: View {
    @ObservedObject var model: Model

    static let aspect: CGFloat = 4.0 / 3.0

    var body: some View {
        let t = model.theme
        let corner = t.outline ? 0 : MediaSection.innerCorner
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                VStack(spacing: 4) {
                    Text("NO SIGNAL").font(lfont(16)).tracking(1.2)
                    Text("VIEWSCREEN STANDBY").font(lfont(11)).tracking(0.9).opacity(0.7)
                }
                .foregroundColor(t("dim"))
            }
            .overlay(
                UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: corner,
                                       bottomTrailingRadius: 0, topTrailingRadius: 0)
                    .stroke(t("dim").opacity(0.3), lineWidth: 1)
            )
            .background(GeometryReader { g in
                Color.clear.preference(key: VideoSlotFrame.self, value: g.frame(in: .named(RootView.space)))
            })
    }
}
