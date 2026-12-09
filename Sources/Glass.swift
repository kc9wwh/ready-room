import AppKit
import SwiftUI

/// What sits behind the LCARS frame: a Liquid Glass pane (`"glass"`), the older blur-and-tint backdrop
/// (`layout.backdropOpacity` / `backdropBlur`), or nothing.
///
/// The glass pane is cut to the frame's own outline: the left corners follow the rail's outer elbows and the
/// right corners the round end caps of the top and bottom bars, so the glass edge and the LCARS edge are one line.
/// It sits flush with the frame, so turning glass on or off never changes the panel's width.
struct PanelBackdrop: View {
    let cfg: AppConfig
    /// The outer radius of the rail's elbows.
    let elbow: CGFloat
    /// The radius of the bars' round end caps.
    var cap: CGFloat = LCARSMetrics.capRadius
    /// Corner radius of the older backdrop card, unchanged from before glass.
    var legacyRadius: CGFloat? = nil
    /// Right-rail panels (`RSection`) have their outer elbows on the right and end caps on the left.
    var railOnRight = false
    @Environment(\.glassLayer) private var layer

    /// Space between the frame and the backdrop's edge: the older backdrop is a larger rounded card around the
    /// frame; glass is the frame's own shape.
    static func inset(_ cfg: AppConfig) -> CGFloat {
        !cfg.glass.on && (cfg.backdropOpacity > 0 || cfg.backdropBlur > 0) ? 10 : 0
    }

    var body: some View {
        if cfg.glass.on {
            if layer != .content {
                let radii = TodoGeometry.outline(railOnRight: railOnRight, elbow: elbow, cap: cap)
                let shape = UnevenRoundedRectangle(topLeadingRadius: radii.topLeading,
                                                   bottomLeadingRadius: radii.bottomLeading,
                                                   bottomTrailingRadius: radii.bottomTrailing,
                                                   topTrailingRadius: radii.topTrailing)
                glass(shape).overlay(shape.fill(Color.black.opacity(cfg.glass.tint)))
            }
        } else if layer != .underlay && (cfg.backdropOpacity > 0 || cfg.backdropBlur > 0) {
            let shape = RoundedRectangle(cornerRadius: legacyRadius ?? elbow)
            ZStack {
                if cfg.backdropBlur > 0 { BehindWindowBlur().clipShape(shape) }
                shape.fill(Color.black.opacity(cfg.backdropOpacity))
            }
        }
    }

    /// Liquid Glass on macOS 26 and later; the system blur before that. The `#if` keeps it building with
    /// command-line tools older than Xcode 26, whose SDK has no `glassEffect` (`#available` only checks at run time).
    @ViewBuilder
    private func glass(_ shape: UnevenRoundedRectangle) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.clear, in: shape)
        } else {
            BehindWindowBlur().clipShape(shape)
        }
        #else
        BehindWindowBlur().clipShape(shape)
        #endif
    }
}

/// Where a view tree is drawn, for glass. macOS draws glass lighter in the focused window, and a flyout takes
/// focus while the column never can. So each flyout is drawn twice: its `content` (frame, text, controls, no glass)
/// in the window that takes focus, and its `underlay` (only the glass, same layout and animation) in a window
/// behind it that never does. The column draws its glass `inline`.
enum GlassLayer {
    case inline, content, underlay
}

private struct GlassLayerKey: EnvironmentKey {
    static let defaultValue = GlassLayer.inline
}

extension EnvironmentValues {
    var glassLayer: GlassLayer {
        get { self[GlassLayerKey.self] }
        set { self[GlassLayerKey.self] = newValue }
    }
}

/// Frame measurements shared by the column, the flyouts and the glass cut to their outline.
enum LCARSMetrics {
    /// Outer radius of the column's elbows.
    static let elbow = LCARSSpec.outerElbow(rail: LCARSSpec.railColumn)
    /// Every bar ends in a half-round cap.
    static let capRadius = LCARSSpec.capRadius
}

// MARK: - Glass menu

/// "Clear ——○—— Light" slider for the Glass menu. Reports each move, and `done` when the mouse is let go.
final class GlassTintSlider: NSView {
    private let onChange: (Double, Bool) -> Void
    private let slider: NSSlider

    init(tint: Double, enabled: Bool, onChange: @escaping (Double, Bool) -> Void) {
        self.onChange = onChange
        slider = NSSlider(value: tint, minValue: 0, maxValue: GlassStyle.maxTint, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 30))
        slider.isContinuous = true
        slider.isEnabled = enabled
        slider.target = self
        slider.action = #selector(moved(_:))
        let clear = label("Clear"), light = label("Light")
        let row = NSStackView(views: [clear, slider, light])
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        [clear, light].forEach { $0.textColor = enabled ? .labelColor : .disabledControlTextColor }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func label(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .menuFont(ofSize: 0)
        return l
    }

    @objc private func moved(_ sender: NSSlider) {
        onChange(sender.doubleValue, NSApp.currentEvent?.type == .leftMouseUp)
    }
}
