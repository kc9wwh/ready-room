import AppKit
import CoreGraphics
import Foundation

/// Measures text with the app's bundled Antonio fonts, matching the fonts and tracking the ops panel draws with.
enum DaxPanelTextMeasure {
    private static let taggedItemAttrs: [NSAttributedString.Key: Any] = [
        .font: font("Antonio-Regular", size: 14, weight: .regular),
    ]
    private static let tagPillAttrs: [NSAttributedString.Key: Any] = [
        .font: font("Antonio-Bold", size: 13, weight: .bold),
        .kern: 0.78,
    ]
    private static let readoutAttrs: [NSAttributedString.Key: Any] = [
        .font: font("Antonio-Bold", size: 12, weight: .bold),
        .kern: 0.78,
    ]
    private static let missionTitleAttrs: [NSAttributedString.Key: Any] = [
        .font: font("Antonio-Regular", size: 14, weight: .regular),
        .kern: 0.7,
    ]
    private static let hoverBodyAttrs: [NSAttributedString.Key: Any] = [
        .font: font("Antonio-Regular", size: 15, weight: .regular),
    ]

    static func measure(_ text: String, style: DaxPanelTextStyle) -> CGFloat {
        (text as NSString).size(withAttributes: attributes(style)).width
    }

    static func wrappedHeight(_ text: String, style: DaxPanelTextStyle, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let attributed = NSAttributedString(string: text, attributes: attributes(style))
        let rect = attributed.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                           options: [.usesLineFragmentOrigin, .usesFontLeading])
        return ceil(rect.height)
    }

    static func hoverLayout(for item: DaxHoverItem,
                            maxWidth: CGFloat = DaxHoverCardMetrics.maxWidth) -> DaxHoverCardLayout {
        let M = DaxHoverCardMetrics.self
        let label = item.elbowLabel.uppercased()
        let elbowWidth = min(M.maxElbowWidth,
                             max(M.minElbowWidth,
                                 ceil(measure(label, style: .tagPill))
                                     + M.elbowLeadingPadding + M.elbowTrailingPadding))
        let readoutWidth = ceil((item.readout.uppercased() as NSString).size(withAttributes: readoutAttrs).width)
            + 2 * M.readoutHorizontalPadding
        let topRowWidth = elbowWidth + M.elbowBarGap + readoutWidth
        let naturalTextWidth = ceil(measure(item.text, style: .hoverBody))
        let naturalWidth = max(topRowWidth, naturalTextWidth + M.textChrome)
        let capWidth = max(M.minWidth, maxWidth)
        let width = min(capWidth, max(M.minWidth, naturalWidth))
        let textWidth = max(0, width - M.textChrome)
        let textHeight = wrappedHeight(item.text, style: .hoverBody, width: textWidth) + 4
        let height = M.bar + M.bodyTop + textHeight + M.footerTop + M.footerHeight + M.footerBottom
        return DaxHoverCardLayout(size: CGSize(width: ceil(width), height: ceil(height)),
                                  elbowWidth: elbowWidth, readoutWidth: readoutWidth,
                                  textWidth: textWidth, textHeight: textHeight)
    }

    static func hoverCardSize(for item: DaxHoverItem,
                              maxWidth: CGFloat = DaxHoverCardMetrics.maxWidth) -> CGSize {
        hoverLayout(for: item, maxWidth: maxWidth).size
    }

    private static func attributes(_ style: DaxPanelTextStyle) -> [NSAttributedString.Key: Any] {
        switch style {
        case .taggedItem: return taggedItemAttrs
        case .tagPill, .linkLabel: return tagPillAttrs
        case .missionTitle: return missionTitleAttrs
        case .hoverBody: return hoverBodyAttrs
        }
    }

    private static func font(_ name: String, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
    }
}
