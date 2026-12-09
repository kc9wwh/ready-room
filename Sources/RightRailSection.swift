import SwiftUI

// LSection mirrored for the COMMS side panel, which sits at the right edge of the screen: the rail runs down
// the right, the elbows sweep top-right and bottom-right, and title bars run leftward from the rail.

/// A button at the left end of an RSection's title bar.
struct RSectionCap {
    let label: String
    let action: () -> Void
}

struct RSection<Content: View>: View {
    let theme: Theme
    let railWidth: CGFloat
    let railHex: String
    let code: String
    var top = false
    var bottom = false
    var barText = ""
    /// Buttons at the bar's left end, in order; the first takes the rounded end cap.
    var barCaps: [RSectionCap] = []
    @ViewBuilder let content: Content

    private var elbow: CGFloat { LCARSSpec.outerElbow(rail: LCARSSpec.railColumn) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if top { bar }
                content
                    .padding(.top, top ? 10 : 6)
                    .padding(.bottom, bottom ? 10 : 6)
                    .padding(.leading, 4)
                    .padding(.trailing, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .modifier(Halo())
                    .overlay(alignment: .topTrailing) {
                        if top && !theme.outline { innerCorner(top: true) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if bottom && !theme.outline { innerCorner(top: false) }
                    }
                if bottom { bar }
            }
            Color.clear.frame(width: railWidth)
        }
        .background(alignment: .trailing) { rail.frame(width: railWidth) }
    }

    /// InnerCorner flipped left to right, for a bar that meets the rail on its right.
    private func innerCorner(top: Bool) -> some View {
        InnerCorner(top: top).fill(Color(hex: railHex))
            .frame(width: LCARSSpec.innerCorner, height: LCARSSpec.innerCorner)
            .scaleEffect(x: -1, y: 1)
    }

    private var rail: some View {
        // Inset from the content side only, as in the mockups, so a code as long as MISSIONS fits the rail.
        Text(code)
            .font(lfont(13, 600)).tracking(0.8).lineLimit(1)
            .padding(.leading, 8)
            .padding(bottom ? .top : .bottom, 4)
            .frame(maxWidth: .infinity, minHeight: 24, maxHeight: .infinity, alignment: bottom ? .topLeading : .bottomLeading)
            .surface(theme, railHex, UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                                           bottomTrailingRadius: bottom ? elbow : 0, topTrailingRadius: top ? elbow : 0))
    }

    private var bar: some View {
        HStack(spacing: 4) {
            if barCaps.isEmpty {
                Color.clear.frame(width: LCARSSpec.capMinWidth).surface(theme, theme.hexValue("cap"), endCap)
            }
            ForEach(Array(barCaps.enumerated()), id: \.offset) { i, cap in
                capButton(cap, first: i == 0)
            }
            Text(barText)
                .font(lfont(13, 600)).tracking(1).lineLimit(1)
                .padding(.trailing, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .surface(theme, railHex)
        }
        .frame(height: LCARSSpec.bar)
    }

    /// The first cap is the bar's rounded end in `cap`; the ones after it are square, in `pillNext`.
    private func capButton(_ cap: RSectionCap, first: Bool) -> some View {
        let shape = first ? AnyShape(endCap) : AnyShape(Rectangle())
        return Button(action: cap.action) {
            Text(cap.label)
                .font(lfont(13, 600)).tracking(1).lineLimit(1).fixedSize()
                .padding(.leading, first ? 12 : 8).padding(.trailing, 8)
                .frame(maxHeight: .infinity)
                .surface(theme, theme.hexValue(first ? "cap" : "pillNext"), shape)
                .contentShape(shape)
        }
        .buttonStyle(PressDim())
    }

    private var endCap: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: LCARSSpec.capRadius, bottomLeadingRadius: LCARSSpec.capRadius,
                               bottomTrailingRadius: 0, topTrailingRadius: 0)
    }
}
