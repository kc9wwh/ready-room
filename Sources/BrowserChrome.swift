import AppKit
import SwiftUI

// The pieces the rail and the drawer share: the toolbar (‹ › RELOAD, the address field, 1PASS, DAX), bar
// buttons, the quick-links bar and the Library. R2 only: flush segments, flatside fields, no rounded-rect fills.

/// A square-ended bar segment that acts as a button.
struct BrowserBarButton: View {
    let theme: Theme
    let word: String
    var role = "railAgenda"
    var lit = true
    var enabled = true
    var height: CGFloat = LCARSSpec.bar
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(word.uppercased()).font(lfont(13, 700)).tracking(0.78).lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: height)
                .lcarsFill(theme, theme.hexValue(role), lit: lit || !theme.outline, Rectangle())
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// The toolbar row under a top bar: ‹ › RELOAD, the address field, then 1PASS and DAX (and SPLIT in the drawer).
struct BrowserToolbar: View {
    let theme: Theme
    @ObservedObject var store: BrowserStore
    let window: BrowserWindowKind
    var height: CGFloat = 24
    var extra: [LGroupItem] = []

    var body: some View {
        let tab = store.tabs(window).active
        HStack(spacing: 8) {
            LGroup(theme: theme, items: [
                LGroupItem("‹", role: "railCore", alwaysLit: true, width: 28, font: .system(size: 15, weight: .bold)) {
                    store.back(in: window)
                },
                LGroupItem("›", role: "railCore", alwaysLit: true, width: 28, font: .system(size: 15, weight: .bold)) {
                    store.forward(in: window)
                },
                LGroupItem("RELOAD", role: "railCore", alwaysLit: true) { store.reload(in: window) },
            ], height: height)
            .fixedSize()
            BrowserAddressField(theme: theme, store: store, window: window, url: tab?.url, height: height)
            LGroup(theme: theme, items: [
                LGroupItem("1PASS", role: "info", enabled: tab != nil, alwaysLit: true) { store.passwords(in: window) },
                LGroupItem("DAX", role: "accent", enabled: tab != nil && store.onAskDax != nil, alwaysLit: true) {
                    if let tab { store.onAskDax?(tab) }
                },
            ] + extra, height: height)
            .fixedSize()
        }
        .frame(height: height)
    }
}

/// The address: a flatside GO label, a dark inset and a 3-pt bar, accent while the caret is in it.
struct BrowserAddressField: View {
    let theme: Theme
    @ObservedObject var store: BrowserStore
    let window: BrowserWindowKind
    let url: URL?
    var height: CGFloat = 24

    var body: some View {
        HStack(spacing: 0) {
            Text("GO").font(lfont(13, 700)).tracking(0.78)
                .padding(.horizontal, 8).frame(height: height)
                .lcarsFill(theme, theme.hexValue("railCore"), LSegmentShape(first: true, last: false, radius: height / 2))
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(Color.black.opacity(0.55))
                BrowserAddressText(text: url?.absoluteString ?? "", request: store.addressFocus, window: window,
                                   textColor: NSColor(theme("text")), onSubmit: { store.navigate($0, in: window) })
                    .padding(.horizontal, 8).padding(.bottom, 3)
                Rectangle().fill(theme("railCore")).frame(height: 3)
            }
            .frame(height: height)
        }
        .help("Address or search (⌘L)")
    }
}

/// The address field's text: an AppKit field, so ⌘L can put the caret in it and Return loads.
struct BrowserAddressText: NSViewRepresentable {
    let text: String
    let request: BrowserFocusRequest
    let window: BrowserWindowKind
    let textColor: NSColor
    let onSubmit: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSubmit: onSubmit) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.textColor = textColor
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.placeholderString = "Address or search"
        field.delegate = context.coordinator
        context.coordinator.serial = request.serial
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let c = context.coordinator
        c.onSubmit = onSubmit
        // Never overwrite what's being typed.
        if field.currentEditor() == nil && field.stringValue != text { field.stringValue = text }
        guard request.serial != c.serial else { return }
        c.serial = request.serial
        guard request.window == window else { return }
        DispatchQueue.main.async {
            field.window?.makeFirstResponder(field)
            field.currentEditor()?.selectAll(nil)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onSubmit: (String) -> Void
        var serial = 0

        init(onSubmit: @escaping (String) -> Void) { self.onSubmit = onSubmit }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)) {
                onSubmit(textView.string)
                control.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }
}

/// A bottom bar of quick links, flush with its elbow's arm, ending in an end cap. `trailing` adds a last
/// button before the cap (LIBRARY in the drawer).
struct BrowserLinkBar: View {
    let theme: Theme
    let links: [BrowserLink]
    let elbowHex: String
    var trailing: (word: String, action: () -> Void)? = nil
    /// A rounded end cap; off when an elbow meets the bar's far end too (the drawer).
    var endCap = true
    let follow: (BrowserLink) -> Void

    var body: some View {
        HStack(spacing: LCARSSpec.segmentGap) {
            ForEach(Array(links.enumerated()), id: \.offset) { i, link in
                Button { follow(link) } label: {
                    Text(link.label).font(lfont(13, 700)).tracking(0.78).lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .frame(height: LCARSSpec.bar)
                        .lcarsFill(theme, i == 0 ? elbowHex : theme.hexValue(i % 2 == 0 ? "railAgenda" : "pill"),
                                   lit: !theme.outline, Rectangle())
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressDim())
                .help(link.url.absoluteString)
            }
            if links.isEmpty {
                Rectangle().fill(Color(hex: elbowHex)).frame(height: LCARSSpec.bar)
            }
            if let trailing {
                BrowserBarButton(theme: theme, word: trailing.word, role: "accent", action: trailing.action)
                    .fixedSize()
            }
            if endCap {
                Color.clear.frame(width: LCARSSpec.capMinWidth, height: LCARSSpec.bar)
                    .lcarsFill(theme, theme.hexValue("cap"), LSegmentShape(first: false, last: true,
                                                                           radius: LCARSSpec.capRadius))
            }
        }
        .frame(height: LCARSSpec.bar)
    }
}

/// The Library: bookmark groups in columns, each link a flatside button in its group's color.
struct BrowserLibraryView: View {
    let theme: Theme
    @ObservedObject var store: BrowserStore
    let window: BrowserWindowKind
    var columns = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("LIBRARY").font(lfont(22, 700)).tracking(1.4).foregroundColor(theme("accent"))
                Spacer(minLength: 8)
                if let add = store.onAddBookmark, let tab = store.tabs(window).active {
                    LPill(theme: theme, label: "+ ADD THIS PAGE", role: "pillNext", height: 22) { add(tab) }
                }
                LPill(theme: theme, label: "CLOSE ▴", role: "cap", height: 22) { store.library = nil }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: columns),
                      alignment: .leading, spacing: 16) {
                ForEach(Array(store.libraryGroups.enumerated()), id: \.offset) { _, group in
                    groupView(group)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.black.opacity(0.72))
    }

    private func groupView(_ group: BrowserLibraryGroup) -> some View {
        let hex = theme.hexValue(group.role)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(group.name).font(lfont(13, 700)).tracking(0.9).foregroundColor(Color(hex: hex))
                Text(String(format: "%02d", group.links.count)).font(lfont(10, 600)).foregroundColor(theme("dim"))
            }
            ForEach(Array(group.links.enumerated()), id: \.offset) { _, link in
                Button { store.follow(link, in: window) } label: {
                    HStack(spacing: 0) {
                        Rectangle().fill(Color(hex: hex)).frame(width: 10)
                        Text(link.label).font(lfont(14, 600)).tracking(0.7).lineLimit(1)
                            .foregroundColor(theme("text"))
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 26)
                    .background(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                                       bottomTrailingRadius: 13, topTrailingRadius: 13)
                        .fill(Color(hex: theme.hexValue("pillAllDay"))))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressDim())
                .help(link.url.absoluteString)
            }
        }
    }
}
