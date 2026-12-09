import SwiftUI

// The kit's small pieces: rail panels, indicator lights, rules and the data cascade.

/// Which side a rail panel's text hugs: trailing on the column's left rail, leading on a right rail.
enum LRailAlignment {
    case leading, trailing
}

/// A rail panel: the small code at the top, the label at the bottom, both on the side the rail faces.
struct LRailPanel: View {
    let theme: Theme
    var code: String? = nil
    let label: String
    var role = "railCore"
    /// A fill color that overrides `role`, so a rail panel can match its section's rail exactly.
    var fillHex: String? = nil
    var alignment: LRailAlignment = .trailing
    var minHeight: CGFloat = 44
    var codeSize: CGFloat = 10
    /// Filled even in the outline theme, for a selected tab that must read as lit.
    var solid = false
    /// The panel's outline: a plain rectangle, or a frame's elbow-rounded shape.
    var shape: AnyShape = AnyShape(Rectangle())

    private var fill: String { fillHex ?? theme.hexValue(role) }
    private var leading: Bool { alignment == .leading }

    var body: some View {
        VStack(alignment: leading ? .leading : .trailing, spacing: 4) {
            if let code {
                Text(code.uppercased())
                    .font(lfont(codeSize, 600)).tracking(0.8).lineLimit(1)
            }
            Spacer(minLength: 2)
            Text(label.uppercased())
                .font(lfont(13, 700)).tracking(0.78).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity,
               alignment: leading ? .topLeading : .topTrailing)
        .lcarsFill(theme, fill, lit: solid || !theme.outline, shape)
    }
}

/// How an indicator's unlit square is drawn: an outline, or a solid dim block in dense rows.
enum LIndicatorStyle {
    case outline, solid
}

/// A square indicator light, replacing checkboxes and pin icons: warn amber when lit, railCore outlined
/// (or pillAllDay solid) when not.
struct LIndicator: View {
    let theme: Theme
    var lit = false
    var size: CGFloat = 12
    var style: LIndicatorStyle = .outline

    var body: some View {
        Group {
            if lit {
                Rectangle().fill(theme("warn"))
            } else if style == .solid {
                Rectangle().fill(theme("pillAllDay"))
            } else {
                Rectangle().strokeBorder(theme("railCore"), lineWidth: 2)
            }
        }
        .frame(width: size, height: size)
    }
}

/// An 8-pt rule: a short rounded cap at each end, 4 apart from a pillAllDay middle.
struct LRule: View {
    let theme: Theme

    var body: some View {
        HStack(spacing: 4) {
            cap
            Rectangle().fill(theme("pillAllDay")).frame(maxWidth: .infinity, maxHeight: .infinity)
            cap
        }
        .frame(height: 8)
    }

    private var cap: some View {
        Capsule(style: .continuous).fill(theme("cap")).frame(width: 12, height: 8)
    }
}

/// The data cascade: 11-pt rows, wide tracking, alternating accent and numeral colors.
struct LCascade: View {
    let theme: Theme
    let rows: [String]
    var spacing: CGFloat = 2
    var alignment: Alignment = .leading

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                Text(row.uppercased())
                    .font(lfont(11, 600)).tracking(1.54).lineLimit(1)
                    .foregroundColor(theme(i.isMultiple(of: 2) ? "accent" : "numeral"))
                    .frame(maxWidth: .infinity, alignment: alignment)
            }
        }
    }
}
