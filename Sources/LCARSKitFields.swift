import AppKit
import SwiftUI

// The kit's input pieces: the field that replaces TextField/TextEditor chrome, and the date readouts
// that replace the system date field.

/// A field in the R2 style: a flatside label pill (round left, square right), a dark inset, and a 3-pt
/// underline in accent while focused, railCore while idle. No rounded-rectangle fill, no system chrome.
struct LField: View {
    let theme: Theme
    let label: String
    @Binding var text: String
    var multiline = false
    var focused = false
    var onFocus: (Bool) -> Void = { _ in }
    var height: CGFloat = 22

    private var labelFill: String { theme.hexValue("railCore") }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label.uppercased())
                .font(lfont(13, 600)).tracking(0.78).lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: height)
                .lcarsFill(theme, labelFill,
                           LSegmentShape(first: true, last: false, radius: height / 2))
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(Color.black.opacity(0.5))
                field.padding(.bottom, 3)
                Rectangle().fill(theme(focused ? "accent" : "railCore")).frame(height: 3)
            }
        }
        .frame(maxHeight: multiline ? .infinity : nil)
    }

    @ViewBuilder
    private var field: some View {
        if multiline {
            TextEditor(text: $text)
                .font(lfont(15))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 5).padding(.vertical, 3)
                .simultaneousGesture(TapGesture().onEnded { onFocus(true) })
        } else {
            TextField("", text: $text, onEditingChanged: onFocus)
                .textFieldStyle(.plain)
                .font(lfont(15))
                .padding(.horizontal, 6)
        }
    }
}

/// MM · DD · YYYY readouts: click a segment to step it up, right-click or scroll down to step it back.
/// Writes the stepped Date back through the binding.
struct LDateSegments: View {
    let theme: Theme
    @Binding var date: Date?
    var calendar: Calendar = .current
    var height: CGFloat = 20

    private var parts: DateComponents? { date.map { LCARSDate.parts(of: $0, calendar: calendar) } }

    var body: some View {
        HStack(spacing: 4) {
            segment("MM", .month, parts?.month, width: 34)
            segment("DD", .day, parts?.day, width: 34)
            segment("YYYY", .year, parts?.year, width: 52)
        }
    }

    private func segment(_ placeholder: String, _ part: LCARSDatePart, _ value: Int?, width: CGFloat) -> some View {
        let text = value.map { part == .year ? String(format: "%04d", $0) : String(format: "%02d", $0) } ?? placeholder
        return ZStack {
            Text(text)
                .font(lfont(15, 600)).tracking(0.8).lineLimit(1)
                .frame(width: width, height: height)
                .background(Capsule(style: .continuous).fill(Color(hex: theme.hexValue("pillAllDay"))))
                .foregroundColor(theme("numeral"))
            LStepCatcher { delta in step(part, delta) }
        }
        .frame(width: width, height: height)
    }

    private func step(_ part: LCARSDatePart, _ delta: Int) {
        guard let current = date else { date = Date(); return }
        date = LCARSDate.step(current, part, by: delta, calendar: calendar)
    }
}

/// Catches clicks and scrolls over a date segment without drawing anything.
struct LStepCatcher: NSViewRepresentable {
    let onStep: (Int) -> Void

    func makeNSView(context: Context) -> StepView {
        let view = StepView()
        view.onStep = onStep
        return view
    }

    func updateNSView(_ nsView: StepView, context: Context) {
        nsView.onStep = onStep
    }

    final class StepView: NSView {
        var onStep: ((Int) -> Void)?

        override func mouseDown(with event: NSEvent) { onStep?(1) }
        override func rightMouseDown(with event: NSEvent) { onStep?(-1) }

        override func scrollWheel(with event: NSEvent) {
            guard event.scrollingDeltaY != 0 else { return }
            onStep?(event.scrollingDeltaY > 0 ? 1 : -1)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            bounds.contains(point) ? self : nil
        }
    }
}
