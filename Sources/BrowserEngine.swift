import AppKit
import SwiftUI

// The seam between the browser's LCARS chrome and the web engine. The chrome only asks for a tab's page view
// and sends it commands; the engine owns the pages and shared profile. The placeholder draws an LCARS standby
// page for offline renders and engine-free previews.

/// What the chrome needs from a web engine. Tab ids are the store's; a page is made on the first ask and kept,
/// live, until its tab closes, whichever window shows it.
@MainActor
protocol BrowserEngine: AnyObject {
    /// The tab's live page, or nil when the engine draws none (the placeholder).
    func pageView(for tab: UUID) -> NSView?
    func load(_ url: URL, in tab: UUID)
    func goBack(_ tab: UUID)
    func goForward(_ tab: UUID)
    func reload(_ tab: UUID)
    /// Returns keyboard focus to a page after chrome commands and tab changes.
    func focus(_ tab: UUID)
    /// Ends the tab's page.
    func close(_ tab: UUID)
    /// Opens the password manager over the tab (1PASS), then puts the page back in focus.
    func showPasswordManager(for tab: UUID)
    /// Text selected on the page, or the page's readable text for Dax.
    func selectedText(for tab: UUID) async -> String
    func pageText(for tab: UUID) async -> String
    /// The page's address or title changed: tab, url, title.
    var onChange: ((UUID, URL?, String) -> Void)? { get set }
    /// Popup opener, new tab and initial URL; false when the window is full.
    var onPopup: ((UUID, UUID, URL?) -> Bool)? { get set }
    /// window.close(): popup and opener.
    var onPageClose: ((UUID, UUID?) -> Void)? { get set }
    /// A browser command from the focused native page.
    var onKey: ((UUID, BrowserKeyCommand) -> Void)? { get set }
    /// A page took a click: its pane has the keys now.
    var onFocus: ((UUID) -> Void)? { get set }
}

/// No web engine yet: every load just reports its address back, so the chrome behaves end to end.
@MainActor
final class PlaceholderBrowserEngine: BrowserEngine {
    var onChange: ((UUID, URL?, String) -> Void)?
    var onPopup: ((UUID, UUID, URL?) -> Bool)?
    var onPageClose: ((UUID, UUID?) -> Void)?
    var onKey: ((UUID, BrowserKeyCommand) -> Void)?
    var onFocus: ((UUID) -> Void)?

    func pageView(for tab: UUID) -> NSView? { nil }
    func load(_ url: URL, in tab: UUID) { onChange?(tab, url, "") }
    func goBack(_ tab: UUID) {}
    func goForward(_ tab: UUID) {}
    func reload(_ tab: UUID) {}
    func focus(_ tab: UUID) {}
    func close(_ tab: UUID) {}
    func showPasswordManager(for tab: UUID) {}
    func selectedText(for tab: UUID) async -> String { "" }
    func pageText(for tab: UUID) async -> String { "" }
}

/// A tab's page: the engine's view when it has one, else the LCARS standby page.
struct BrowserPage: View {
    let theme: Theme
    let engine: BrowserEngine
    let tab: BrowserTab?

    var body: some View {
        if let tab, let view = engine.pageView(for: tab.id) {
            BrowserPageHost(view: view).id(tab.id)
        } else {
            BrowserStandbyPage(theme: theme, tab: tab)
        }
    }
}

private final class BrowserPageContainer: NSView {}

/// Hosts the engine's NSView as it is; the engine sizes its page to it. WebKit-owned fullscreen parents are left alone.
struct BrowserPageHost: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView {
        let box = BrowserPageContainer()
        place(view, in: box)
        return box
    }

    func updateNSView(_ box: NSView, context: Context) {
        if view.superview !== box { place(view, in: box) }
    }

    /// A page leaving this host goes with the engine, not the view tree: the next host re-parents it.
    static func dismantleNSView(_ box: NSView, coordinator: ()) {
        box.subviews.forEach { $0.removeFromSuperview() }
    }

    private func place(_ page: NSView, in box: NSView) {
        guard page.superview == nil || page.superview is BrowserPageContainer else { return }
        box.subviews.forEach { $0.removeFromSuperview() }
        page.removeFromSuperview()
        page.frame = box.bounds
        page.autoresizingMask = [.width, .height]
        box.addSubview(page)
    }
}

/// What a page shows before there's an engine: the address it would load, over a faint grid.
struct BrowserStandbyPage: View {
    let theme: Theme
    let tab: BrowserTab?

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
            grid.opacity(0.18)
            VStack(alignment: .leading, spacing: 8) {
                Text(tab == nil ? "NO PAGE" : "STANDBY").font(lfont(28, 700)).tracking(1.6)
                    .foregroundColor(theme("accent"))
                Text(tab?.url?.absoluteString ?? "Type an address, or pick a launcher.")
                    .font(lfont(15)).tracking(0.6).foregroundColor(theme("text")).lineLimit(2)
                Text("WEB ENGINE OFFLINE · PAGES LOAD ONCE THE ENGINE IS CONNECTED")
                    .font(lfont(12, 600)).tracking(0.9).foregroundColor(theme("dim"))
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .clipped()
    }

    private var grid: some View {
        Canvas { ctx, size in
            var path = Path()
            let step: CGFloat = 32
            for x in stride(from: CGFloat(0), through: size.width, by: step) {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat(0), through: size.height, by: step) {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(path, with: .color(theme("info")), lineWidth: 0.5)
        }
    }
}
