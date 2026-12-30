import CoreGraphics
import Foundation

/// A text style the ops panel measures when sizing itself and deciding whether a row still overflows.
enum DaxPanelTextStyle: Hashable {
    case taggedItem
    case tagPill
    case missionTitle
    case linkLabel
    case hoverBody
}

/// Measures a string in the given style; the app supplies Antonio glyph widths, tests a deterministic stub.
typealias DaxPanelTextMeasurer = (String, DaxPanelTextStyle) -> CGFloat

/// Bounded auto-sizing for the Dax ops sub-panel: the panel widens up to `DaxPanelMetrics.maxWidth` to fit
/// single-line rows, and reports which rows still need horizontal scroll + the hover readout.
enum DaxPanelSizing {
    static let tagSpacing = DaxPanelMetrics.tagSpacing
    static let tagPadding = DaxPanelMetrics.tagHorizontalPadding
    static let missionCodeWidth = DaxPanelMetrics.missionCodeWidth
    static let missionGap = DaxPanelMetrics.missionGap
    /// Conservative width for CANCEL / DEBRIEF so status changes don't jitter the panel width.
    static let missionPillBudget: CGFloat = 74
    static let itemSlack: CGFloat = 6
    static let tagSlack: CGFloat = 4
    static let linkPadding: CGFloat = 16
    static let linkSpacing: CGFloat = 4
    static let linkSlack: CGFloat = 4

    /// Untrimmed / empty tags don't reserve a column. All pills in a list share the widest tag's width,
    /// clamped to `minTagWidth...maxTagWidth`.
    static func tagWidth(for items: [DaxPanelListItem], measure: DaxPanelTextMeasurer) -> CGFloat {
        let widths = items.compactMap { item -> CGFloat? in
            guard let tag = tagText(item) else { return nil }
            return requiredTagWidth(tag, measure: measure)
        }
        guard let required = widths.max() else { return 0 }
        return min(DaxPanelMetrics.maxTagWidth, max(DaxPanelMetrics.minTagWidth, required))
    }

    /// The trimmed, non-empty tag a row displays, if any.
    static func tagText(_ item: DaxPanelListItem) -> String? {
        guard let tag = item.tag?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty else { return nil }
        return tag
    }

    static func tagOverflows(_ tag: String, tagWidth: CGFloat, measure: DaxPanelTextMeasurer) -> Bool {
        requiredTagWidth(tag, measure: measure) > tagWidth
    }

    static func itemOverflows(_ item: DaxPanelListItem, contentWidth: CGFloat, tagWidth: CGFloat,
                              measure: DaxPanelTextMeasurer) -> Bool {
        let rowChrome = tagText(item) != nil ? tagWidth + tagSpacing : 0
        let available = max(0, contentWidth - rowChrome)
        return ceil(measure(item.text, .taggedItem)) > available
    }

    static func missionTitleOverflows(_ title: String, contentWidth: CGFloat, measure: DaxPanelTextMeasurer) -> Bool {
        let available = max(0, contentWidth - missionCodeWidth - 2 * missionGap - missionPillBudget)
        return ceil(measure(title.uppercased(), .missionTitle)) > available
    }

    /// The widest single-line row the payload wants, excluding outer panel chrome. Wrapping blocks
    /// (fields, checklist, code, approval text) are left out on purpose.
    static func requiredContentWidth(payload: DaxPanelPayload, missionTitles: [String: String],
                                     measure: DaxPanelTextMeasurer) -> CGFloat {
        var required: CGFloat = 0

        if !payload.items.isEmpty {
            let tags = tagWidth(for: payload.items, measure: measure)
            for item in payload.items {
                let rowChrome = tagText(item) != nil ? tags + tagSpacing : 0
                let width = rowChrome + ceil(measure(item.text, .taggedItem)) + itemSlack
                required = max(required, width)
            }
        }

        for id in payload.missionIDs {
            if let title = missionTitles[id] {
                let width = missionCodeWidth + 2 * missionGap + missionPillBudget
                    + ceil(measure(title.uppercased(), .missionTitle)) + 4
                required = max(required, width)
            } else {
                let closed = "\(id) · CLOSED"
                required = max(required, missionCodeWidth + missionGap + ceil(measure(closed, .missionTitle)) + 4)
            }
        }

        for start in stride(from: 0, to: payload.links.count, by: 3) {
            let row = payload.links[start..<min(start + 3, payload.links.count)]
            var width = linkSlack
            for (index, link) in row.enumerated() {
                if index > 0 { width += linkSpacing }
                width += ceil(measure(link.label.uppercased(), .linkLabel)) + linkPadding
            }
            required = max(required, width)
        }

        return required
    }

    /// The unscaled panel width: the 520 baseline unless a payload is shown and its single-line rows need more,
    /// capped at `DaxPanelMetrics.maxWidth` (2 × 520 = 1040).
    static func panelWidth(payload: DaxPanelPayload?, missionTitles: [String: String], railWidth: CGFloat,
                           backdropInset: CGFloat, measure: DaxPanelTextMeasurer) -> CGFloat {
        guard let payload else { return DaxPanelMetrics.width }
        let content = requiredContentWidth(payload: payload, missionTitles: missionTitles, measure: measure)
        let chrome = 2 * backdropInset + railWidth + DaxPanelMetrics.contentHorizontalPadding
        return min(DaxPanelMetrics.maxWidth, max(DaxPanelMetrics.width, ceil(content + chrome)))
    }

    /// Width available inside an `RSection`'s body content for the rendered panel width.
    static func bodyContentWidth(panelWidth: CGFloat, railWidth: CGFloat, backdropInset: CGFloat) -> CGFloat {
        max(0, panelWidth - 2 * backdropInset - railWidth - DaxPanelMetrics.contentHorizontalPadding)
    }

    private static func requiredTagWidth(_ tag: String, measure: DaxPanelTextMeasurer) -> CGFloat {
        ceil(measure(tag.uppercased(), .tagPill) + tagPadding + tagSlack)
    }
}
