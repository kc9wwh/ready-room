import SwiftUI

// The flyout's drawing: an LCARS bar runs from the TASKS column to the panel, then the panel paints
// itself in from the left. A task opened from the backlog grows a second panel beside it.

/// Shows `progress` (0…1) of the content's width, from the leading edge: a panel painting itself in.
struct Reveal: ViewModifier, Animatable {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.mask(alignment: .leading) {
            GeometryReader { g in Rectangle().frame(width: g.size.width * progress) }
        }
    }
}

extension AnyTransition {
    static var paintIn: AnyTransition { .modifier(active: Reveal(progress: 0), identity: Reveal(progress: 1)) }
}

struct TodoFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var store: TodoStore
    @ObservedObject var state: TodoFlyoutState

    static let space = "todoFlyout"
    static let barHeight: CGFloat = 14

    var body: some View {
        GeometryReader { g in
            let t = model.theme
            let s = state.scale
            let r = state.panelRect
            let open = state.phase == .open
            let barH = Self.barHeight * s
            ZStack(alignment: .topLeading) {
                Color.clear
                // The bar from the column to the panel, tucked under the panel's rail.
                Rectangle().fill(t("railCore"))
                    .frame(width: state.phase == .closed ? 0 : max(0, r.minX + 12 * s), height: barH)
                    .offset(y: state.anchorY - barH / 2)
                if let drawn = state.drawn {
                    primary(drawn, window: g.size, s: s)
                        .frame(width: open ? r.width : 0, height: open ? r.height : barH, alignment: .topLeading)
                        .clipped()
                        .offset(x: r.minX, y: open ? r.minY : state.anchorY - barH / 2)
                    if case .backlogDetail = drawn, open, let cascade = cascadeRect(in: g.size) {
                        cascadeBar(t: t, s: s)
                        panelContent(TodoDetailPane(model: model, store: store, state: state, cascade: true), size: cascade.size, s: s)
                            .offset(x: cascade.minX, y: cascade.minY)
                            .transition(.paintIn)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.25), value: state.panelRect)
            .animation(.easeOut(duration: 0.3), value: state.drawn)
        }
        .coordinateSpace(name: Self.space)
        .environment(\.colorScheme, .dark)
        .onPreferenceChange(TodoCascadeAnchor.self) { state.cascadeY = $0 }
    }

    @ViewBuilder
    private func primary(_ drawn: TodoFlyoutTarget, window: CGSize, s: CGFloat) -> some View {
        let size = state.panelRect.size
        let content = Group {
            switch drawn {
            case .detail, .new:
                TodoDetailPane(model: model, store: store, state: state, cascade: false)
            case .backlog, .backlogDetail:
                if case .backlogDetail = drawn, cascadeRect(in: window) == nil {
                    // No room beside the backlog: the task takes its place, with a way back.
                    TodoDetailPane(model: model, store: store, state: state, cascade: true, showBack: true)
                } else {
                    TodoBacklogPane(model: model, store: store, state: state)
                }
            }
        }
        panelContent(content.opacity(state.phase == .open ? 1 : 0)
            .animation(.easeIn(duration: 0.1).delay(0.2), value: state.phase), size: size, s: s)
    }

    /// Lays scale-1 content out at the panel's size, then scales it.
    private func panelContent<V: View>(_ v: V, size: CGSize, s: CGFloat) -> some View {
        v.frame(width: size.width / s, height: size.height / s)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// Where a task opened from the backlog goes: beside the backlog, centered on its row, kept on screen.
    /// nil when the screen is too narrow for both.
    private func cascadeRect(in window: CGSize) -> CGRect? {
        let s = state.scale
        let r = state.panelRect
        let size = CGSize(width: TodoGeometry.detailSize.width * s, height: TodoGeometry.detailSize.height * s)
        let x = r.maxX + TodoFlyoutWindow.connector * s
        guard x + size.width <= window.width else { return nil }
        let bounds = CGRect(origin: .zero, size: window)
        return TodoGeometry.detailRect(anchorY: state.cascadeY ?? r.midY, x: x, size: size, bounds: bounds)
    }

    private func cascadeBar(t: Theme, s: CGFloat) -> some View {
        let r = state.panelRect
        let barH = Self.barHeight * s
        return Rectangle().fill(t("railCore"))
            .frame(width: TodoFlyoutWindow.connector * s + 12 * s, height: barH)
            .offset(x: r.maxX - 6 * s, y: (state.cascadeY ?? r.midY) - barH / 2)
            .transition(.paintIn)
    }
}

/// Reports the selected backlog row's middle, in flyout coordinates.
struct TodoCascadeAnchor: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = nextValue() ?? value }
}

/// An LCARS panel: a rounded rail on the left, a title bar with a close cap, and a dark body.
struct TodoPanelFrame<Content: View>: View {
    let theme: Theme
    let title: String
    var back: (() -> Void)? = nil
    let close: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        let rail = theme.hexValue("railCore")
        let body = RoundedRectangle(cornerRadius: 18)
        HStack(spacing: 4) {
            Color.clear.frame(width: 20)
                .surface(theme, rail, UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18,
                                                             bottomTrailingRadius: 0, topTrailingRadius: 0))
            VStack(spacing: 0) {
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
                        .surface(theme, rail)
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                            .frame(width: 30)
                            .frame(maxHeight: .infinity)
                            .surface(theme, theme.hexValue("cap"),
                                     UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                                            bottomTrailingRadius: 10, topTrailingRadius: 10))
                    }
                    .buttonStyle(PressDim())
                    .help("Close (Esc)")
                }
                .frame(height: 20)
                content
                    .padding(.horizontal, 10).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(body.fill(Color.black.opacity(0.88)))
        .foregroundColor(theme("text"))
    }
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
                .background(shape.fill(Color.black.opacity(0.02)))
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
