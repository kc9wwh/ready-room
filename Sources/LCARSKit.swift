import SwiftUI

// The shared LCARS R2 components: one pill, button groups, segmented bars and end caps. Geometry comes
// from LCARSSpec and the rules from docs/design/lcars-r2.md. Every piece takes a Theme and role names.

extension Theme {
    /// R2 ink on a fill: black on light, the theme's `numeral` (starlight on titan) on dark.
    func r2Ink(onHex hex: String) -> Color { Color(hex: LCARSInk.inkHex(onHex: hex, darkInk: hexValue("numeral"))) }
}

/// The fill and ink for a piece: filled with its ink when lit (or when the theme isn't outline),
/// stroked in the role's color when an outline theme leaves it unlit.
struct LCARSFill<S: Shape>: ViewModifier {
    let theme: Theme
    let hex: String
    let lit: Bool
    let shape: S

    func body(content: Content) -> some View {
        let stroked = theme.outline && !lit
        content
            .foregroundColor(stroked ? Color(hex: hex) : theme.r2Ink(onHex: hex))
            .background {
                if stroked {
                    shape.stroke(Color(hex: hex), lineWidth: 2)
                } else {
                    shape.fill(Color(hex: hex))
                }
            }
    }
}

extension View {
    func lcarsFill<S: Shape>(_ theme: Theme, _ hex: String, lit: Bool = true, _ shape: S) -> some View {
        modifier(LCARSFill(theme: theme, hex: hex, lit: lit, shape: shape))
    }
}

/// A pill's outline: half-round on the outer ends only, so a group's segments sit flush.
func LSegmentShape(first: Bool, last: Bool, radius: CGFloat) -> UnevenRoundedRectangle {
    UnevenRoundedRectangle(topLeadingRadius: first ? radius : 0,
                           bottomLeadingRadius: first ? radius : 0,
                           bottomTrailingRadius: last ? radius : 0,
                           topTrailingRadius: last ? radius : 0)
}

// MARK: - Pill

/// The one pill: fully rounded ends, a bold 13 uppercase label at the right, and black or starlight
/// ink from the luminance rule. A nil action makes it a read-only chip.
struct LPill: View {
    let theme: Theme
    let label: String
    var role = "pill"
    var lit = true
    var height: CGFloat = 20
    var width: CGFloat? = nil
    var enabled = true
    var action: (() -> Void)? = nil

    private var fill: String { theme.hexValue(lit ? role : "pillAllDay") }
    private var shape: Capsule { Capsule(style: .continuous) }

    var body: some View {
        Group {
            if let action {
                Button(action: action) { content }
                    .buttonStyle(PressDim())
                    .disabled(!enabled)
            } else {
                content
            }
        }
        .opacity(enabled ? 1 : 0.4)
    }

    private var content: some View {
        Text(label.uppercased())
            .font(lfont(13, 700)).tracking(0.78).lineLimit(1)
            .padding(.horizontal, 8)
            .frame(width: width, height: height, alignment: .trailing)
            .lcarsFill(theme, fill, lit: lit, shape)
            .contentShape(shape)
    }
}

// MARK: - Button group

struct LGroupItem {
    let label: String
    var role: String
    var enabled: Bool
    /// Lit whatever the group's selection says: a primary action, or a pill that stays on.
    var alwaysLit: Bool
    /// A fixed segment width; nil hugs the label.
    var width: CGFloat?
    /// Horizontal padding inside a fixed-width segment; defaults to 8.
    var textPadding: CGFloat
    /// A glyph font for a symbol label such as "+", which Antonio draws too small.
    var font: Font?
    /// Blink like the JOIN pill while this segment wants attention.
    var pulse: Bool
    let action: () -> Void

    init(_ label: String, role: String = "accent", enabled: Bool = true, alwaysLit: Bool = false,
         width: CGFloat? = nil, textPadding: CGFloat = 8, font: Font? = nil, pulse: Bool = false,
         action: @escaping () -> Void) {
        self.label = label
        self.role = role
        self.enabled = enabled
        self.alwaysLit = alwaysLit
        self.width = width
        self.textPadding = textPadding
        self.font = font
        self.pulse = pulse
        self.action = action
    }
}

/// Flush segments 4 apart, only the outer ends rounded. The selected segment takes its role's color;
/// the rest take `unlitRole`.
struct LGroup: View {
    let theme: Theme
    let items: [LGroupItem]
    var selected: Int? = nil
    var height: CGFloat = 20
    var unlitRole = "pillAllDay"

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                let lit = item.alwaysLit || selected == i
                let fill = theme.hexValue(lit ? item.role : unlitRole)
                Button(action: item.action) {
                    Text(item.label.uppercased())
                        .font(item.font ?? lfont(13, 700)).tracking(item.font == nil ? 0.78 : 0).lineLimit(1)
                        .padding(.horizontal, item.font == nil ? item.textPadding : 0)
                        .frame(width: item.width, height: height)
                        .lcarsFill(theme, fill, lit: lit,
                                   LSegmentShape(first: i == 0, last: i == items.count - 1, radius: height / 2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressDim())
                .disabled(!item.enabled)
                .opacity(item.enabled ? 1 : 0.4)
                .modifier(Pulse(active: item.pulse, low: 0.35, period: 0.5))
            }
        }
    }
}

// MARK: - Bar segments and end cap

/// A bar split into colored segments 8 apart, its outer ends half-round. Text is bold 13, right-aligned
/// in its segment, in the ink the luminance rule picks.
struct LBarSegments: View {
    let theme: Theme
    let segments: [LBarSegment]
    var height: CGFloat = LCARSSpec.bar
    /// A bar that grows out of a rail is square on that end; the rail's inner corner curves it.
    var leadingCap = true
    var trailingCap = true

    var body: some View {
        HStack(spacing: LCARSSpec.segmentGap) {
            ForEach(Array(segments.enumerated()), id: \.offset) { i, segment in
                let fill = segment.hex ?? theme.hexValue(segment.role)
                Text(segment.text.uppercased())
                    .font(lfont(13, 700)).tracking(0.78).lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 10)
                    .frame(height: height)
                    .frame(width: segment.width, alignment: .trailing)
                    .frame(maxWidth: segment.width == nil ? .infinity : nil, alignment: .trailing)
                    .lcarsFill(theme, fill, lit: !theme.outline,
                               LSegmentShape(first: i == 0 && leadingCap,
                                             last: i == segments.count - 1 && trailingCap,
                                             radius: height / 2))
                    .fixedSize(horizontal: segment.width != nil, vertical: false)
            }
        }
        .frame(height: height)
    }
}

/// The word at a bar's end: CLOSE or HIDE, as a real button, half-round on its outer end.
struct LEndCap: View {
    let theme: Theme
    let word: String
    /// Which side of the bar it caps: leading on a right-rail panel, trailing on a left-rail one.
    var edge: HorizontalEdge = .trailing
    var role = "cap"
    var height: CGFloat = LCARSSpec.bar
    let action: () -> Void

    private var fill: String { theme.hexValue(role) }

    var body: some View {
        Button(action: action) {
            Text(word.uppercased())
                .font(lfont(13, 700)).tracking(0.78).lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minWidth: LCARSSpec.capMinWidth, maxHeight: .infinity)
                .frame(height: height)
                .lcarsFill(theme, fill, LSegmentShape(first: edge == .leading, last: edge == .trailing,
                                                     radius: height / 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
    }
}
