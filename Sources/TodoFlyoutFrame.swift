import SwiftUI

/// An LCARS R2 flyout frame: a 40-pt rail whose elbows sweep into a top bar (ending in the CLOSE cap) and
/// a bottom bar. Each elbow is one path in one color, and its bar's first segment starts flush at the
/// arm's end in that color. The body is transparent, like the panel, unless the config turns on its backdrop.
/// TASKS, COMMS, ON DECK and MISSION LOGS all use it.
struct TodoPanelFrame<Content: View>: View {
    let theme: Theme
    let cfg: AppConfig
    let title: String
    var footer = ""
    var back: (() -> Void)? = nil
    var arm: TodoArm? = nil
    /// The arm leaves the panel's right edge instead of its left rail (pop-outs that open leftward).
    var armTrailing = false
    /// The rail runs down the panel's right edge, with the bars mirrored to match.
    var railTrailing = false
    /// The content fades in once the panel has grown, and out before it shrinks.
    var contentShown = true
    /// Text content gets the panel's legibility halo; hosted AppKit pages (Slack) opt out.
    var contentHalo = true
    /// The rail, elbows and bars in another color than `railCore` (COMMS colors them by state).
    var railOverride: String? = nil
    /// The top bar's segments; empty draws `title` as one segment.
    var titleSegments: [LBarSegment] = []
    /// The bottom bar's segments before its cap; empty draws `footer` as one segment.
    var footerSegments: [LBarSegment] = []
    /// Rail panels, top to bottom; empty draws one plain rail. The first takes the top elbow's color and
    /// the last the bottom elbow's.
    var railPanels: [TodoRailPanel] = []
    /// The bridge's color, to match the rail panel it lands on; nil takes the frame's.
    var armHex: String? = nil
    /// Aligns the glass/backdrop leading edge with the CLOSE cap's radius, matching TerminalPanelFrame.
    var alignCapBackdrop = false
    /// Extra dark shade behind the frame's gaps and interior (Slack's #12151C).
    var backdropShadeHex: String? = nil
    var backdropShadeOpacity: Double = 0
    /// A DOCK ▸ cap before PIN, when set (COMMS: moves her to the side panel).
    var dock: (() -> Void)? = nil
    /// A PIN toggle before the close cap, when set (COMMS).
    var pinned: Bool? = nil
    var togglePin: (() -> Void)? = nil
    let close: () -> Void
    @ViewBuilder let content: Content

    @Environment(\.glassLayer) private var layer

    private let rail = LCARSSpec.railFlyout
    private let elbow = LCARSSpec.outerElbow(rail: LCARSSpec.railFlyout)
    private let bar = LCARSSpec.bar

    @ViewBuilder
    var body: some View {
        if layer == .underlay {
            // The glass alone, at the frame's size, for the unfocused window behind the flyout.
            Color.clear.background { backdrop }
        } else {
            framed
        }
    }

    private var framed: some View {
        let railHex = railOverride ?? theme.hexValue("railCore")
        let alignCap = alignCapBackdrop && railTrailing
        let leadPad = alignCap ? LCARSMetrics.capRadius : 0
        let clickShape = UnevenRoundedRectangle(
            topLeadingRadius: alignCap ? 0 : elbow,
            bottomLeadingRadius: alignCap ? 0 : elbow,
            bottomTrailingRadius: elbow,
            topTrailingRadius: elbow
        )
        return ZStack(alignment: .topLeading) {
            if !cfg.glass.on, alignCap, let shadeHex = backdropShadeHex {
                Color(hex: shadeHex)
                    .padding(.top, bar)
                    .padding(.bottom, bar)
                    .padding(.leading, LCARSMetrics.capRadius)
                    .padding(.trailing, rail)
                    .opacity(contentShown ? 1 : 0)
                    .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
                    .allowsHitTesting(false)
            }
            // Rail, elbows, bars and arm composited first, so they cast one shadow as one shape and
            // no piece shades another where they meet.
            shell(railHex).compositingGroup().modifier(Raised())
            Group {
                if contentHalo {
                    content.modifier(Halo())
                } else {
                    content
                }
            }
            .padding(.leading, railTrailing ? 8 : rail + LCARSSpec.contentInset)
            .padding(.trailing, railTrailing ? rail + LCARSSpec.contentInset : 8)
            .padding(.top, bar + 10).padding(.bottom, bar + 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(contentShown ? 1 : 0)
                .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
        }
        .background { backdrop }
        .background { clickShape.fill(clickCatcher).padding(.leading, leadPad) }
        .foregroundColor(theme("text"))
    }

    private func column(_ railHex: String) -> [TodoRailPanel] {
        railPanels.isEmpty ? [TodoRailPanel(label: "", hex: railHex)] : railPanels
    }

    private func shell(_ railHex: String) -> some View {
        let panels = column(railHex)
        return ZStack(alignment: .topLeading) {
            TodoRailColumn(theme: theme, panels: panels, mirrored: railTrailing)
            VStack(spacing: 0) {
                topBar(panels.first?.hex ?? railHex)
                Spacer(minLength: 0)
                bottomBar(panels.last?.hex ?? railHex)
            }
            .padding(railTrailing ? .trailing : .leading, LCARSElbow.armEnd(rail: rail))
        }
        .background(alignment: armTrailing ? .topTrailing : .topLeading) {
            if let arm {
                armBar(arm, hex: armHex ?? railHex)
            }
        }
    }

    /// The bridge: from what opened the panel into the middle of the rail.
    private func armBar(_ arm: TodoArm, hex: String) -> some View {
        Color.clear
            .frame(width: arm.length + rail / 2, height: FlyoutWindow.barHeight)
            .surface(theme, hex)
            .offset(x: armTrailing ? arm.length : -arm.length, y: arm.y - FlyoutWindow.barHeight / 2)
    }

    /// The segments in drawing order: the elbow's segment sits next to the rail, so a right rail
    /// draws them reversed.
    private func ordered(_ segments: [LBarSegment]) -> [LBarSegment] {
        railTrailing ? segments.reversed() : segments
    }

    private func topBar(_ elbowHex: String) -> some View {
        let given = titleSegments.isEmpty ? [LBarSegment(title, role: "railCore")] : titleSegments
        let titles = LBarSegments(theme: theme, segments: ordered(LCARSFrameBar.resolve(given, elbowHex: elbowHex)),
                                  leadingCap: false, trailingCap: false)
        return HStack(spacing: LCARSSpec.segmentGap) {
            if railTrailing {
                closeButton
                pinButton
                dockButton
                backButton
                titles
            } else {
                titles
                backButton
                dockButton
                pinButton
                closeButton
            }
        }
        .frame(height: bar)
    }

    private func bottomBar(_ elbowHex: String) -> some View {
        let given = footerSegments.isEmpty ? [LBarSegment(footer, role: "railCore")] : footerSegments
        let segments = LCARSFrameBar.resolve(given, elbowHex: elbowHex)
            + [LBarSegment("", role: "cap", width: LCARSSpec.capMinWidth)]
        return LBarSegments(theme: theme, segments: ordered(segments), leadingCap: railTrailing, trailingCap: !railTrailing)
            .frame(height: bar)
    }

    @ViewBuilder
    private var backButton: some View {
        if let back {
            barButton("◂ BACKLOG", hex: theme.hexValue("pillNext"), action: back)
                .help("Back to the backlog")
        }
    }

    @ViewBuilder
    private var dockButton: some View {
        if let dock {
            barButton("DOCK ▸", hex: theme.hexValue("pill"), action: dock)
                .help("Dock: move it to the side panel")
        }
    }

    @ViewBuilder
    private var pinButton: some View {
        if let pinned, let togglePin {
            barButton("PIN", hex: theme.hexValue(pinned ? "pillNow" : "pill"), lit: pinned, action: togglePin)
                .help(pinned ? "Pinned: stays open. Click to let it close by itself" : "Pin: keep it open")
        }
    }

    /// A square-ended segment of the top bar that acts as a button.
    private func barButton(_ word: String, hex: String, lit: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(word).font(lfont(13, 700)).tracking(0.78).lineLimit(1).padding(.horizontal, 10)
                .frame(maxHeight: .infinity)
                .lcarsFill(theme, hex, lit: lit || !theme.outline, Rectangle())
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
    }

    private var closeButton: some View {
        LEndCap(theme: theme, word: "CLOSE", edge: railTrailing ? .leading : .trailing, action: close)
            .help("Close (Esc)")
    }

    /// The same backdrop the panel uses: glass, or the blur and tint from `layout`.
    @ViewBuilder
    private var backdrop: some View {
        if alignCapBackdrop && railTrailing {
            let glass = cfg.glass.on
            let radii = TodoGeometry.outline(railOnRight: true, elbow: elbow, cap: glass ? 0 : LCARSMetrics.capRadius)
            let outline = UnevenRoundedRectangle(topLeadingRadius: radii.topLeading,
                                               bottomLeadingRadius: radii.bottomLeading,
                                               bottomTrailingRadius: radii.bottomTrailing,
                                               topTrailingRadius: radii.topTrailing)
            ZStack {
                PanelBackdrop(cfg: cfg, elbow: elbow, cap: glass ? 0 : LCARSMetrics.capRadius, railOnRight: true)
                if glass && layer != .content, let shadeHex = backdropShadeHex, backdropShadeOpacity > 0 {
                    outline.fill(Color(hex: shadeHex).opacity(backdropShadeOpacity))
                }
            }
            .padding(.leading, glass ? LCARSMetrics.capRadius : 0)
        } else {
            PanelBackdrop(cfg: cfg, elbow: elbow, railOnRight: railTrailing)
        }
    }
}
