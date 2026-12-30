import CoreGraphics
import Foundation

/// One overflowing row the Mini-Elbow hover card can show.
struct DaxHoverItem: Equatable, Identifiable {
    let id: String
    /// The readout bar label, e.g. "INFO · 06 · FULL READOUT".
    let readout: String
    /// The short label on the colored mini-elbow bar.
    let elbowLabel: String
    let text: String
    let tone: DaxPanelTone
}

/// What the hover controller should do with its timers after a state transition.
enum DaxHoverAction: Equatable {
    case none
    case scheduleShow(after: TimeInterval)
    case scheduleHide(after: TimeInterval)
    case cancelTimers
}

enum DaxHoverPhase: Equatable {
    case hidden
    case showing(DaxHoverItem)
    case visible(DaxHoverItem)
    case hiding(DaxHoverItem)
}

struct DaxHoverTransition: Equatable {
    let phase: DaxHoverPhase
    let action: DaxHoverAction
}

/// Pure timing rules for the Mini-Elbow hover card: a 120 ms dwell before showing, an immediate switch between
/// overflowing rows, a 250 ms grace period before hiding, and immediate dismissal on explicit guards.
struct DaxHoverStateMachine: Equatable {
    static let showDelay: TimeInterval = 0.12
    static let hideDelay: TimeInterval = 0.25

    private(set) var phase: DaxHoverPhase = .hidden

    /// The item the card should be drawn for, if any.
    var visibleItem: DaxHoverItem? {
        switch phase {
        case .visible(let item), .hiding(let item): return item
        case .hidden, .showing: return nil
        }
    }

    @discardableResult
    mutating func enter(_ item: DaxHoverItem) -> DaxHoverTransition {
        switch phase {
        case .hidden:
            return settle(.showing(item), .scheduleShow(after: Self.showDelay))
        case .showing(let current):
            guard current != item else { return DaxHoverTransition(phase: phase, action: .none) }
            return settle(.showing(item), .scheduleShow(after: Self.showDelay))
        case .visible(let current):
            guard current != item else { return DaxHoverTransition(phase: phase, action: .none) }
            return settle(.visible(item), .none)
        case .hiding:
            return settle(.visible(item), .cancelTimers)
        }
    }

    @discardableResult
    mutating func exit(_ item: DaxHoverItem) -> DaxHoverTransition {
        switch phase {
        case .showing(let current) where current == item:
            return settle(.hidden, .cancelTimers)
        case .visible(let current) where current == item:
            return settle(.hiding(item), .scheduleHide(after: Self.hideDelay))
        default:
            return DaxHoverTransition(phase: phase, action: .none)
        }
    }

    @discardableResult
    mutating func showTimerFired(for item: DaxHoverItem) -> DaxHoverTransition {
        guard case .showing(let current) = phase, current == item else {
            return DaxHoverTransition(phase: phase, action: .none)
        }
        return settle(.visible(item), .none)
    }

    @discardableResult
    mutating func hideTimerFired(for item: DaxHoverItem) -> DaxHoverTransition {
        guard case .hiding(let current) = phase, current == item else {
            return DaxHoverTransition(phase: phase, action: .none)
        }
        return settle(.hidden, .none)
    }

    @discardableResult
    mutating func dismiss() -> DaxHoverTransition {
        guard phase != .hidden else { return DaxHoverTransition(phase: .hidden, action: .none) }
        return settle(.hidden, .cancelTimers)
    }

    private mutating func settle(_ next: DaxHoverPhase, _ action: DaxHoverAction) -> DaxHoverTransition {
        phase = next
        return DaxHoverTransition(phase: next, action: action)
    }
}

/// Screen-space placement of the hover card: aligned with the OPS content column, 6 pt above the hovered row,
/// flipping below near the top of the screen, and clamped strictly within the visible frame.
enum DaxHoverCardGeometry {
    static let gapAboveRow: CGFloat = 6
    static let screenMargin: CGFloat = 6

    /// The ops panel's body content column in screen coordinates (bottom-left origin), matching
    /// `RSection.bodyContent`'s 8 pt leading padding and excluding the right rail, `contentInset`, and connector.
    static func panelContentColumn(windowFrame: CGRect, railWidth: CGFloat, backdropInset: CGFloat,
                                   scale: CGFloat) -> CGRect {
        let s = max(scale, 0.0001)
        let totalW = windowFrame.width / s
        let connector = min(DaxPanelMetrics.connector, totalW)
        let panelW = max(0, totalW - connector)
        let bodyW = DaxPanelSizing.bodyContentWidth(panelWidth: panelW, railWidth: railWidth,
                                                    backdropInset: backdropInset)
        return CGRect(x: windowFrame.minX + (backdropInset + 8) * s, y: windowFrame.minY,
                      width: bodyW * s, height: windowFrame.height)
    }

    static func frame(anchorRow: CGRect, panelContent: CGRect, cardSize: CGSize, visible: CGRect,
                      scale: CGFloat) -> CGRect {
        let margin = screenMargin * scale
        let inset = visible.insetBy(dx: margin, dy: margin)
        let bounds = inset.width > 0 && inset.height > 0 ? inset : visible
        let width = min(max(0, cardSize.width), bounds.width)
        let height = min(max(0, cardSize.height), bounds.height)
        let x = min(max(panelContent.minX, bounds.minX), max(bounds.minX, bounds.maxX - width))
        let gap = gapAboveRow * scale
        var y = anchorRow.maxY + gap
        let maxY = max(bounds.minY, bounds.maxY - height)
        if y > maxY {
            y = anchorRow.minY - gap - height
        }
        y = min(max(y, bounds.minY), maxY)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

/// Unscaled measurements of the Mini-Elbow hover card and the resting geometry of its LCARS elbow.
enum DaxHoverCardMetrics {
    static let spine: CGFloat = 14
    static let bar: CGFloat = 20
    static let outerRadius: CGFloat = 18
    static let innerRadius: CGFloat = 12
    static let bottomSpineCorner: CGFloat = 10
    static let elbowBarGap: CGFloat = 5
    static let elbowLeadingPadding: CGFloat = 16
    static let elbowTrailingPadding: CGFloat = 10
    static let readoutHorizontalPadding: CGFloat = 10
    static let minElbowWidth: CGFloat = 64
    static let maxElbowWidth: CGFloat = 160
    static let minWidth: CGFloat = 300
    static let maxWidth: CGFloat = 620
    static let bodyTop: CGFloat = 10
    static let bodyLeading: CGFloat = 12
    static let bodyTrailing: CGFloat = 14
    static let footerTop: CGFloat = 8
    static let footerHeight: CGFloat = 4
    static let footerBottom: CGFloat = 10
    static let bodyCorner: CGFloat = 12
    static let shadowRoom: CGFloat = 14
    static let textChrome: CGFloat = spine + bodyLeading + bodyTrailing
}

/// Pure CoreGraphics builder for the Mini-Elbow's single closed path with a concave LCARS inner fillet.
enum DaxMiniElbowPath {
    static func cgPath(width: CGFloat, height: CGFloat,
                       spine: CGFloat = DaxHoverCardMetrics.spine,
                       bar: CGFloat = DaxHoverCardMetrics.bar,
                       outer: CGFloat = DaxHoverCardMetrics.outerRadius,
                       inner: CGFloat = DaxHoverCardMetrics.innerRadius,
                       bottomCorner: CGFloat = DaxHoverCardMetrics.bottomSpineCorner) -> CGPath {
        let w = max(spine, width)
        let h = max(bar, height)
        let topR = min(outer, w, h)
        let innerR = min(inner, max(0, w - spine), max(0, h - bar))
        let botR = min(bottomCorner, spine, max(0, h - topR), max(0, h - bar - innerR))
        let startY = (topR + (h - botR)) / 2
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: startY))
        p.addArc(tangent1End: .zero, tangent2End: CGPoint(x: w, y: 0), radius: topR)
        p.addLine(to: CGPoint(x: w, y: 0))
        p.addLine(to: CGPoint(x: w, y: bar))
        p.addArc(tangent1End: CGPoint(x: spine, y: bar), tangent2End: CGPoint(x: spine, y: h), radius: innerR)
        p.addLine(to: CGPoint(x: spine, y: h))
        p.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: .zero, radius: botR)
        p.closeSubpath()
        return p
    }
}

/// Resolved sizes of one hover card.
struct DaxHoverCardLayout: Equatable {
    let size: CGSize
    let elbowWidth: CGFloat
    let readoutWidth: CGFloat
    let textWidth: CGFloat
    let textHeight: CGFloat
}
