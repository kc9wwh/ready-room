import SwiftUI

// The flyout's drawing: an LCARS bar runs from the TASKS column to the panel, then the panel paints
// itself in from the left. A task opened from the backlog grows a second panel beside it.

/// Just enough alpha for the window server to hand a transparent area's clicks to its window
/// (fully clear pixels click through). Applied once per area, outside any shadow, so it stays invisible.
let clickCatcher = Color.black.opacity(0.012)

/// A soft drop shadow, so LCARS frame pieces sit raised off the desktop.
struct Raised: ViewModifier {
    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 2)
            .shadow(color: .black.opacity(0.3), radius: 7, x: 0, y: 4)
    }
}

/// Shows `progress` (0…1) of the content's width, from the leading edge: a panel painting itself in.
/// `lead` keeps room to the left for the panel's connector arm.
struct Reveal: ViewModifier, Animatable {
    var progress: CGFloat
    var lead: CGFloat = 0
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    /// Room past the content's edges for its drop shadow, so the reveal never crops it.
    static let margin: CGFloat = 14

    func body(content: Content) -> some View {
        content.mask(alignment: .topLeading) {
            GeometryReader { g in
                let left = progress > 0 ? lead + Reveal.margin : 0
                Rectangle()
                    .frame(width: progress > 0 ? g.size.width * progress + left + Reveal.margin : 0,
                           height: g.size.height + Reveal.margin * 2)
                    .offset(x: -left, y: -Reveal.margin)
            }
        }
    }
}

extension AnyTransition {
    static func paintIn(lead: CGFloat) -> AnyTransition {
        .modifier(active: Reveal(progress: 0, lead: lead), identity: Reveal(progress: 1, lead: lead))
    }
}

/// The bar joining a panel to what opened it, drawn as an arm of the panel's rail so the two share one
/// outline and one shadow. In the panel's own unscaled points: `y` is the bar's middle, `length` how far
/// it reaches left of the panel.
struct TodoArm: Equatable {
    var y: CGFloat
    var length: CGFloat
}

struct TodoFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var store: TodoStore
    @ObservedObject var state: TodoFlyoutState
    var layer = GlassLayer.content

    static let space = "todoFlyout"

    var body: some View {
        GeometryReader { g in
            let s = state.scale
            let r = state.panelRect
            let open = state.phase == .open
            ZStack(alignment: .topLeading) {
                Color.clear
                if let drawn = state.drawn {
                    primary(drawn, window: g.size, s: s)
                        .modifier(FlyoutGrow(phase: state.phase, rect: r, anchorY: state.anchorY, scale: s))
                    if case .backlogDetail = drawn, open, let cascade = cascadeRect(in: g.size) {
                        let lead = cascade.minX - r.maxX + 6 * s
                        TodoDetailPane(model: model, store: store, state: state, cascade: true,
                               arm: TodoArm(y: ((state.cascadeY ?? r.midY) - cascade.minY) / s, length: lead / s))
                    .flyoutScaled(size: cascade.size, scale: s)
                            .offset(x: cascade.minX, y: cascade.minY)
                            .transition(.paintIn(lead: lead))
                    }
                }
            }
            .animation(.easeInOut(duration: 0.25), value: state.panelRect)
            .animation(.easeOut(duration: 0.3), value: state.drawn)
        }
        .coordinateSpace(name: Self.space)
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
        // The underlay draws no rows, so it reports no anchor: only the content may set it.
        .onPreferenceChange(TodoCascadeAnchor.self) { if layer != .underlay { state.cascadeY = $0 } }
    }

    @ViewBuilder
    private func primary(_ drawn: TodoFlyoutTarget, window: CGSize, s: CGFloat) -> some View {
        let r = state.panelRect
        // Reaches back to the flyout window's left edge, which is the TASKS column's right edge.
        let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: r.minX / s)
        let content = Group {
            switch drawn {
            case .detail, .new:
                TodoDetailPane(model: model, store: store, state: state, cascade: false, arm: arm)
            case .backlog, .backlogDetail:
                if case .backlogDetail = drawn, cascadeRect(in: window) == nil {
                    // No room beside the backlog: the task takes its place, with a way back.
                    TodoDetailPane(model: model, store: store, state: state, cascade: true, showBack: true, arm: arm)
                } else {
                    TodoBacklogPane(model: model, store: store, state: state, arm: arm)
                }
            }
        }
        content.flyoutScaled(size: r.size, scale: s)
    }

    /// Where a task opened from the backlog goes: beside the backlog, centered on its row, kept on screen.
    /// nil when the screen is too narrow for both.
    private func cascadeRect(in window: CGSize) -> CGRect? {
        let s = state.scale
        let r = state.panelRect
        let size = CGSize(width: TodoGeometry.detailSize.width * s, height: TodoGeometry.detailSize.height * s)
        let x = r.maxX + FlyoutWindow.connector * s
        guard x + size.width <= window.width else { return nil }
        let bounds = CGRect(origin: .zero, size: window)
        return TodoGeometry.detailRect(anchorY: state.cascadeY ?? r.midY, x: x, size: size, bounds: bounds)
    }
}

/// Reports the selected backlog row's middle, in flyout coordinates.
struct TodoCascadeAnchor: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = nextValue() ?? value }
}

/// An LCARS panel built like the column's own sections: a rail on the left whose elbows sweep into a
/// title bar on top (with the close cap) and a bar along the bottom. The body is transparent, like the
/// panel, unless the config turns on its backdrop.
struct TodoPanelFrame<Content: View>: View {
    let theme: Theme
    let cfg: AppConfig
    let title: String
    var footer = ""
    var back: (() -> Void)? = nil
    var arm: TodoArm? = nil
    /// The content fades in once the panel has grown, and out before it shrinks.
    var contentShown = true
    /// The rail, elbows and bars in another color than `railCore` (COMMS colors them by state).
    var railOverride: String? = nil
    /// A DOCK ▸ cap before PIN, when set (COMMS: moves her to the side panel).
    var dock: (() -> Void)? = nil
    /// A PIN toggle before the close cap, when set (COMMS).
    var pinned: Bool? = nil
    var togglePin: (() -> Void)? = nil
    let close: () -> Void
    @ViewBuilder let content: Content

    @Environment(\.glassLayer) private var layer

    private let rail: CGFloat = 26
    private let elbow: CGFloat = 28
    private let bar: CGFloat = 20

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
        return ZStack(alignment: .topLeading) {
            // Rail, elbows, bars and arm composited first, so they cast one shadow as one shape and
            // no piece shades another where they meet.
            shell(railHex).compositingGroup().modifier(Raised())
            content
                .padding(.leading, rail + 14).padding(.trailing, 6)
                .padding(.top, bar + 10).padding(.bottom, bar + 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .modifier(Halo())
                .opacity(contentShown ? 1 : 0)
                .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
        }
        .background { backdrop }
        .background(RoundedRectangle(cornerRadius: elbow).fill(clickCatcher))
        .foregroundColor(theme("text"))
    }

    private func shell(_ railHex: String) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: rail)
            VStack(spacing: 0) {
                topBar(railHex)
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topLeading) {
                        if !theme.outline { InnerCorner(top: true).fill(Color(hex: railHex)).frame(width: 18, height: 18) }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if !theme.outline { InnerCorner(top: false).fill(Color(hex: railHex)).frame(width: 18, height: 18) }
                    }
                bottomBar(railHex)
            }
        }
        .background(alignment: .leading) {
            Color.clear.frame(width: rail)
                .surface(theme, railHex, UnevenRoundedRectangle(topLeadingRadius: elbow, bottomLeadingRadius: elbow,
                                                                bottomTrailingRadius: 0, topTrailingRadius: 0))
        }
        .background(alignment: .topLeading) {
            if let arm {
                // Runs from the column into the middle of the rail.
                Color.clear
                    .frame(width: arm.length + rail / 2, height: FlyoutWindow.barHeight)
                    .surface(theme, railHex)
                    .offset(x: -arm.length, y: arm.y - FlyoutWindow.barHeight / 2)
            }
        }
    }

    private func topBar(_ railHex: String) -> some View {
        HStack(spacing: 4) {
            if let back {
                Button(action: back) {
                    Text("‹ BACKLOG").font(lfont(13, 600)).tracking(1).padding(.horizontal, 8)
                        .frame(maxHeight: .infinity).surface(theme, theme.hexValue("pillNext"))
                }
                .buttonStyle(PressDim())
            }
            Text(title)
                .font(lfont(14, 600)).tracking(1).lineLimit(1)
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .surface(theme, railHex)
            if let dock {
                Button(action: dock) {
                    Text("DOCK ▸").font(lfont(13, 600)).tracking(1).padding(.horizontal, 8)
                        .frame(maxHeight: .infinity)
                        .surface(theme, theme.hexValue("pill"))
                }
                .buttonStyle(PressDim())
                .help("Dock: move it to the side panel")
            }
            if let pinned, let togglePin {
                Button(action: togglePin) {
                    Text("PIN").font(lfont(13, 600)).tracking(1).padding(.horizontal, 8)
                        .frame(maxHeight: .infinity)
                        .surface(theme, theme.hexValue(pinned ? "pillNow" : "pill"), solid: pinned)
                }
                .buttonStyle(PressDim())
                .help(pinned ? "Pinned: stays open. Click to let it close by itself" : "Pin: keep it open")
            }
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    .frame(width: 30)
                    .frame(maxHeight: .infinity)
                    .surface(theme, theme.hexValue("cap"), endCap)
                    .contentShape(endCap)
            }
            .buttonStyle(PressDim())
            .help("Close (Esc)")
        }
        .frame(height: bar)
    }

    private func bottomBar(_ railHex: String) -> some View {
        HStack(spacing: 4) {
            Text(footer)
                .font(lfont(13, 600)).tracking(1).lineLimit(1)
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .surface(theme, railHex)
            Color.clear.frame(width: 30).surface(theme, theme.hexValue("cap"), endCap)
        }
        .frame(height: bar)
    }

    private var endCap: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 10, topTrailingRadius: 10)
    }

    /// The same backdrop the panel uses: glass, or the blur and tint from `layout`.
    private var backdrop: some View { PanelBackdrop(cfg: cfg, elbow: elbow) }
}

/// A small LCARS button pill.
struct TodoPill: View {
    let theme: Theme
    let label: String
    var hex: String? = nil
    var on = false
    var enabled = true
    var width: CGFloat? = nil
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        Button(action: action) {
            Text(label)
                .font(lfont(13, 600)).tracking(0.8).lineLimit(1)
                .padding(.horizontal, 8)
                .frame(width: width, height: 19)
                .surface(theme, on ? (hex ?? theme.hexValue("pillNow")) : theme.hexValue("pillAllDay"), shape, solid: on)
                .contentShape(shape)
                .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(PressDim())
        .disabled(!enabled)
    }
}

/// A dim LCARS field label.
func todoLabel(_ text: String, _ t: Theme) -> some View {
    Text(text).font(lfont(12, 600)).tracking(1).foregroundColor(t("dim"))
}
