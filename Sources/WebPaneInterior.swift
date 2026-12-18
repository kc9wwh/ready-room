import AppKit
import SwiftUI
import WebKit

// The interior of a web pane (Slack, Messages): one hosted WKWebView clipped to the R2 frame's
// interior — square left corners, quarter-circle cutouts at the right rail's inner elbow curves.
// Both panes re-host their page here while the pane is out; the geometry is SlackDockGeometry's,
// which the Messages pane shares (it sits in the Slack pane's slot).

/// Re-hosts a pane's page in the frame, masked to the 44pt right inner elbows, without reloading it.
struct WebPaneRepresentable: NSViewRepresentable {
    let page: WKWebView
    let innerRadius: CGFloat

    func makeNSView(context: Context) -> WebPaneContainer { WebPaneContainer() }

    func updateNSView(_ container: WebPaneContainer, context: Context) {
        container.innerRadius = innerRadius
        guard page.superview !== container else { return }
        page.removeFromSuperview()
        container.addSubview(page)
        page.frame = container.bounds
        page.autoresizingMask = [.width, .height]
    }
}

/// Hosts a pane's WKWebView and clips it with a CAShapeLayer matching the right rail's inner elbow curves.
final class WebPaneContainer: NSView {
    private let maskLayer = CAShapeLayer()
    var innerRadius: CGFloat = LCARSSpec.innerCorner {
        didSet {
            if abs(oldValue - innerRadius) > 0.01 { updateMask() }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.mask = maskLayer
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsLayer, layer?.mask !== maskLayer { layer?.mask = maskLayer }
        updateMask()
    }

    override func layout() {
        super.layout()
        if wantsLayer, layer?.mask !== maskLayer { layer?.mask = maskLayer }
        updateMask()
    }

    private func updateMask() {
        maskLayer.frame = bounds
        maskLayer.path = SlackDockGeometry.interiorMaskPath(size: bounds.size, innerCorner: innerRadius)
    }
}

/// The frame interior as a SwiftUI shape, for clipping offline mocks.
struct WebInteriorShape: Shape {
    let innerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(SlackDockGeometry.interiorMaskPath(size: rect.size, innerCorner: innerRadius))
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
