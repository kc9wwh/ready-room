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
    /// When below `y`, the bridge curves down to meet `targetY` (Terminal displaced above Slack).
    var targetY: CGFloat? = nil
    /// Keeps the curved junction's bottom edge flush with Slack's horizontal bar when both are open.
    var stacked: Bool = false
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
                        // The connector starts at the selected row's right edge, inside the backlog.
                        let lead = cascade.minX - r.maxX + TodoBacklogLayout.connectorOverlap * s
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

/// A secondary LCARS field label, in labelHi.
func todoLabel(_ text: String, _ t: Theme) -> some View {
    Text(text).font(lfont(12, 600)).tracking(1).foregroundColor(t("labelHi"))
}
