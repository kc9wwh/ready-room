import AppKit
import SwiftUI

/// The always-on Slack strip under the TUI pane: a small desktop-level panel hosting the strip view,
/// placed by SlackDockGeometry and shown whenever the side panel is out and the dock is closed.
/// Clicking it opens the dock (its content is a button); it never takes the keyboard itself.
@MainActor
final class SlackStripWindow: NSObject, NSWindowDelegate {
    private var panel: FlyoutPanel!

    init(model: Model, slack: SlackModel, onOpen: @escaping () -> Void) {
        super.init()
        panel = makeFlyoutPanel(width: SlackDockMetrics.stripDesiredWidth,
                                content: SlackStripView(model: model, slack: slack, onOpen: onOpen),
                                delegate: self) {}
        panel.hasShadow = true
        panel.level = OverlayLevel.desktop.windowLevel
    }

    func place(frame: CGRect, shown: Bool) {
        panel.setFrame(frame, display: false)
        if shown {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }
}
