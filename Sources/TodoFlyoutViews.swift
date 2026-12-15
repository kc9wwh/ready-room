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
    static let detachedCapLength: CGFloat = 14
    var y: CGFloat
    var length: CGFloat
    var detachedCap: Bool = false

    static func make(connector: PopoutConnector, anchorY: CGFloat, panelMinY: CGFloat, scale: CGFloat) -> TodoArm {
        let s = max(scale, 0.01)
        let localY = (anchorY - panelMinY) / s
        switch connector {
        case .full(let len):
            return TodoArm(y: localY, length: len / s, detachedCap: false)
        case .stubAndCap:
            return TodoArm(y: localY, length: detachedCapLength, detachedCap: true)
        }
    }
}

struct TodoFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var store: TodoStore
    @ObservedObject var state: TodoFlyoutState
    var layer = GlassLayer.content

    static let space = "todoFlyout"

    var body: some View {
        GeometryReader { _ in
            let s = state.scale
            let r = state.panelRect
            let open = state.phase == .open
            ZStack(alignment: .topLeading) {
                Color.clear
                if let drawn = state.drawn {
                    let cascade = cascadeRect(for: drawn, in: r, scale: s)
                    let primarySize: CGSize = {
                        if case .backlogDetail = drawn, cascade != nil {
                            return CGSize(width: TodoBacklogLayout.width * s, height: r.height)
                        }
                        return r.size
                    }()
                    let primaryRect = CGRect(origin: r.origin, size: primarySize)
                    let arm = TodoArm.make(connector: state.connector, anchorY: state.anchorY,
                                           panelMinY: primaryRect.minY, scale: s)
                    primary(drawn, arm: arm, size: primarySize, hasCascade: cascade != nil, s: s)
                        .modifier(FlyoutGrow(phase: state.phase, rect: primaryRect, anchorY: state.anchorY,
                                             scale: s, armLength: arm.length * s))
                    if let cascade, open {
                        // The connector starts at the selected row's right edge, inside the backlog.
                        let lead = cascade.minX - primaryRect.maxX + TodoBacklogLayout.connectorOverlap * s
                        TodoDetailPane(model: model, store: store, state: state, cascade: true,
                               arm: TodoArm(y: ((state.cascadeY ?? primaryRect.midY) - cascade.minY) / s, length: lead / s))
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
    private func primary(_ drawn: TodoFlyoutTarget, arm: TodoArm, size: CGSize,
                         hasCascade: Bool, s: CGFloat) -> some View {
        let content = Group {
            switch drawn {
            case .detail, .new:
                TodoDetailPane(model: model, store: store, state: state, cascade: false, arm: arm)
            case .backlog, .backlogDetail:
                if case .backlogDetail = drawn, !hasCascade {
                    // Slot is too narrow for side-by-side cascade: show detail in place with a way back.
                    TodoDetailPane(model: model, store: store, state: state, cascade: true, showBack: true, arm: arm)
                } else {
                    TodoBacklogPane(model: model, store: store, state: state, arm: arm)
                }
            }
        }
        content.flyoutScaled(size: size, scale: s)
    }

    /// Where a task opened from the backlog goes: inside the assigned slot beside the backlog, or nil when compact.
    private func cascadeRect(for drawn: TodoFlyoutTarget, in slotRect: CGRect, scale s: CGFloat) -> CGRect? {
        guard case .backlogDetail = drawn else { return nil }
        let needed = (TodoBacklogLayout.width + FlyoutWindow.connector + TodoGeometry.detailSize.width) * s
        guard slotRect.width >= needed - 1 else { return nil }
        let x = slotRect.minX + (TodoBacklogLayout.width + FlyoutWindow.connector) * s
        let w = min(TodoGeometry.detailSize.width * s, max(0, slotRect.maxX - x))
        let h = min(TodoGeometry.detailSize.height * s, slotRect.height)
        return TodoGeometry.detailRect(anchorY: state.cascadeY ?? slotRect.midY, x: x,
                                       size: CGSize(width: w, height: h), bounds: slotRect)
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
