import AppKit
import SwiftUI

// The seam between the browser's LCARS chrome and the web engine. The chrome only asks for a tab's page view
// and sends it commands; the engine (CEF, added on the backend branch) owns the pages, the shared profile and
// extensions such as 1Password. Until then the placeholder engine draws an LCARS standby page.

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
    /// Ends the tab's page.
    func close(_ tab: UUID)
    /// Opens the password manager's popup over the tab (1PASS), when the engine runs extensions.
    func showPasswordManager(for tab: UUID)
    /// The page's address or title changed: tab, url, title.
    var onChange: ((UUID, URL?, String) -> Void)? { get set }
}

/// No web engine yet: every load just reports its address back, so the chrome behaves end to end.
@MainActor
final class PlaceholderBrowserEngine: BrowserEngine {
    var onChange: ((UUID, URL?, String) -> Void)?

    func pageView(for tab: UUID) -> NSView? { nil }
    func load(_ url: URL, in tab: UUID) { onChange?(tab, url, "") }
    func goBack(_ tab: UUID) {}
    func goForward(_ tab: UUID) {}
    func reload(_ tab: UUID) {}
    func close(_ tab: UUID) {}
    func showPasswordManager(for tab: UUID) {}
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

/// Hosts the engine's NSView as it is; the engine sizes its page to it.
struct BrowserPageHost: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView {
        let box = NSView()
        place(view, in: box)
        return box
    }

    func updateNSView(_ box: NSView, context: Context) {
        if view.superview !== box { place(view, in: box) }
    }

    private func place(_ page: NSView, in box: NSView) {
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
