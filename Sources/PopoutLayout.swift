import CoreGraphics
import Foundation

/// Every desktop pop-out managed by the shared 2D lane layout.
enum PopoutID: String, Hashable, CaseIterable {
    case weather
    case plex
    case todo
    case comms
    case daxOps
    case debrief
    case missionLogs
    case terminal
}

/// Which desktop panel a pop-out grows out of.
enum PopoutSide: Equatable {
    case left
    case right
}

/// How an open pop-out visually connects back to its source button (Option B3 hybrid).
enum PopoutConnector: Equatable {
    /// Unobstructed continuous LCARS bridge from source edge to the pop-out's rail.
    case full(length: CGFloat)
    /// Path is blocked by an inner pop-out or vertically shifted: rounded stub at source + matching rail cap.
    case stubAndCap
}

/// How a pop-out prefers to align vertically against its source button's midpoint.
enum PopoutAnchorAlign: Equatable {
    case center
    case fromBottom(CGFloat)
    case fromTop(CGFloat)
}

/// Layout request for a single open (or opening) pop-out in screen coordinates (bottom-left origin, scaled).
struct PopoutSpec: Equatable {
    let id: PopoutID
    let side: PopoutSide
    let anchorY: CGFloat
    let preferredSize: CGSize
    let minSize: CGSize
    var anchorAlign: PopoutAnchorAlign = .center
    /// Existing lane for stability while already open; nil for a newly opening pop-out.
    var preferredLane: Int? = nil
    var order: Int = 0
}

/// Resolved placement and connector style for a single pop-out.
struct PopoutSlot: Equatable {
    let id: PopoutID
    let side: PopoutSide
    let lane: Int
    let rect: CGRect
    let anchorY: CGFloat
    let connector: PopoutConnector
    let connectorY: CGFloat
}

/// Result of laying out all open pop-outs inside the available middle strip.
struct PopoutLayoutResult: Equatable {
    let slots: [PopoutID: PopoutSlot]
    let accepted: Bool
}

/// Pure 2D lane packer for non-overlapping pop-outs on both sides of the screen.
enum PopoutLayout {
    static let verticalGap: CGFloat = 14
    static let centerGap: CGFloat = 18
    static let edgeMargin: CGFloat = 14
    /// Minimum fill ratio required to stack vertically in Lane 0 before expanding into an outer lane.
    static let comfortableLaneZeroFill: CGFloat = 0.80

    private struct Candidate {
        let lanes: [PopoutSide: [[PopoutSpec]]]
        let placedLane: Int
        let sideLaneCount: Int
        let worstFill: CGFloat
        let laneZeroComfortable: Bool
    }

    private struct DraftSlot {
        let spec: PopoutSpec
        let lane: Int
        let rect: CGRect
        let fillRatio: CGFloat
    }

    /// Computes non-overlapping screen rects and Option B3 connectors inside `strip`.
    static func solve(requests: [PopoutSpec], strip: CGRect, scale: CGFloat) -> PopoutLayoutResult {
        guard !requests.isEmpty else { return PopoutLayoutResult(slots: [:], accepted: true) }
        guard strip.width > 0, strip.height > 0, scale > 0 else {
            return PopoutLayoutResult(slots: [:], accepted: false)
        }

        // Compact already-open pop-outs inward so closing an inner lane slides outer lanes in.
        var lanesBySide: [PopoutSide: [[PopoutSpec]]] = [
            .left: compactExisting(requests.filter { $0.side == .left && $0.preferredLane != nil }),
            .right: compactExisting(requests.filter { $0.side == .right && $0.preferredLane != nil }),
        ]

        let newRequests = requests
            .filter { $0.preferredLane == nil }
            .sorted { $0.order < $1.order }

        if newRequests.isEmpty {
            // Reflow of existing pop-outs (e.g. after a close, scale change, or resize).
            if let placed = solveFixed(lanesBySide: lanesBySide, strip: strip, scale: scale) {
                return PopoutLayoutResult(slots: finalize(placed, strip: strip, scale: scale), accepted: true)
            }
            if let rebalanced = rebalance(requests: requests, strip: strip, scale: scale),
               let placed = solveFixed(lanesBySide: rebalanced, strip: strip, scale: scale) {
                return PopoutLayoutResult(slots: finalize(placed, strip: strip, scale: scale), accepted: true)
            }
            return PopoutLayoutResult(slots: [:], accepted: false)
        }

        for incoming in newRequests {
            let side = incoming.side
            let currentSideLanes = lanesBySide[side] ?? []
            var best: Candidate?

            for targetLane in 0...currentSideLanes.count {
                var trial = lanesBySide
                var sideLanes = trial[side] ?? []
                if targetLane == sideLanes.count {
                    sideLanes.append([incoming])
                } else {
                    sideLanes[targetLane].append(incoming)
                }
                trial[side] = sideLanes
                guard let placed = solveFixed(lanesBySide: trial, strip: strip, scale: scale) else { continue }

                let worstFill = placed.values.map(\.fillRatio).min() ?? 1
                let laneZeroFills = placed.values
                    .filter { $0.spec.side == side && $0.lane == 0 }
                    .map(\.fillRatio)
                let comfortable = targetLane == 0 && (laneZeroFills.min() ?? 0) >= comfortableLaneZeroFill
                let candidate = Candidate(
                    lanes: trial,
                    placedLane: targetLane,
                    sideLaneCount: sideLanes.count,
                    worstFill: worstFill,
                    laneZeroComfortable: comfortable
                )
                if isBetter(candidate, than: best) { best = candidate }
            }

            if let best {
                lanesBySide = best.lanes
            } else {
                // Fixed lanes couldn't fit the new pop-out; try rebalancing all items before refusing.
                let committedSoFar = (lanesBySide[.left] ?? []).flatMap { $0 }
                    + (lanesBySide[.right] ?? []).flatMap { $0 }
                    + [incoming]
                if let rebalanced = rebalance(requests: committedSoFar, strip: strip, scale: scale) {
                    lanesBySide = rebalanced
                } else {
                    return PopoutLayoutResult(slots: [:], accepted: false)
                }
            }
        }

        guard let placed = solveFixed(lanesBySide: lanesBySide, strip: strip, scale: scale) else {
            return PopoutLayoutResult(slots: [:], accepted: false)
        }
        return PopoutLayoutResult(slots: finalize(placed, strip: strip, scale: scale), accepted: true)
    }

    private static func isBetter(_ a: Candidate, than current: Candidate?) -> Bool {
        guard let b = current else { return true }
        if a.laneZeroComfortable != b.laneZeroComfortable { return a.laneZeroComfortable }
        if abs(a.worstFill - b.worstFill) > 0.015 { return a.worstFill > b.worstFill }
        if a.sideLaneCount != b.sideLaneCount { return a.sideLaneCount < b.sideLaneCount }
        return a.placedLane < b.placedLane
    }

    private static func compactExisting(_ specs: [PopoutSpec]) -> [[PopoutSpec]] {
        let grouped = Dictionary(grouping: specs) { $0.preferredLane ?? 0 }
        return grouped.keys.sorted().map { lane in
            (grouped[lane] ?? []).sorted { $0.order < $1.order }
        }
    }

    // MARK: Fixed-lane 2D solver

    private static func solveFixed(lanesBySide: [PopoutSide: [[PopoutSpec]]], strip: CGRect,
                                   scale: CGFloat) -> [PopoutID: DraftSlot]? {
        let leftLanes = lanesBySide[.left] ?? []
        let rightLanes = lanesBySide[.right] ?? []
        let allLanes = leftLanes.map { (PopoutSide.left, $0) } + rightLanes.map { (PopoutSide.right, $0) }
        guard !allLanes.isEmpty else { return [:] }

        let bridgeGap = LCARSSpec.bridgeGap * scale
        let farGap = (!leftLanes.isEmpty && !rightLanes.isEmpty ? centerGap : edgeMargin) * scale
        let availW = strip.width - CGFloat(allLanes.count) * bridgeGap - farGap
        guard availW > 0 else { return nil }

        let laneWidths = allocateLaneWidths(lanes: allLanes.map(\.1), available: availW)
        guard let laneWidths else { return nil }

        let leftWidths = Array(laneWidths.prefix(leftLanes.count))
        let rightWidths = Array(laneWidths.suffix(rightLanes.count))

        var out: [PopoutID: DraftSlot] = [:]

        var cursorLeft = strip.minX
        for (laneIndex, lane) in leftLanes.enumerated() {
            let laneX = cursorLeft + bridgeGap
            let laneW = leftWidths[laneIndex]
            guard let items = placeLane(lane, laneIndex: laneIndex, side: .left, laneEdgeX: laneX,
                                        laneWidth: laneW, strip: strip, scale: scale) else { return nil }
            for item in items { out[item.spec.id] = item }
            cursorLeft = laneX + laneW
        }

        var cursorRight = strip.maxX
        for (laneIndex, lane) in rightLanes.enumerated() {
            let laneRight = cursorRight - bridgeGap
            let laneW = rightWidths[laneIndex]
            guard let items = placeLane(lane, laneIndex: laneIndex, side: .right, laneEdgeX: laneRight,
                                        laneWidth: laneW, strip: strip, scale: scale) else { return nil }
            for item in items { out[item.spec.id] = item }
            cursorRight = laneRight - laneW
        }

        return out
    }

    private static func allocateLaneWidths(lanes: [[PopoutSpec]], available: CGFloat) -> [CGFloat]? {
        let prefs = lanes.map { $0.map(\.preferredSize.width).max() ?? 0 }
        let mins = lanes.map { $0.map(\.minSize.width).max() ?? 0 }
        let minSum = mins.reduce(0, +)
        guard minSum <= available + 0.01 else { return nil }
        let prefSum = prefs.reduce(0, +)
        if prefSum <= available { return prefs }
        let extra = max(0, available - minSum)
        let flexes = zip(prefs, mins).map { max(0, $0 - $1) }
        let flexSum = flexes.reduce(0, +)
        guard flexSum > 0 else { return mins }
        return zip(mins, flexes).map { minW, flex in
            (minW + extra * (flex / flexSum)).rounded(.down)
        }
    }

    private static func placeLane(_ specs: [PopoutSpec], laneIndex: Int, side: PopoutSide,
                                  laneEdgeX: CGFloat, laneWidth: CGFloat,
                                  strip: CGRect, scale: CGFloat) -> [DraftSlot]? {
        let sorted = specs.sorted {
            if $0.anchorY != $1.anchorY { return $0.anchorY > $1.anchorY }
            return $0.order < $1.order
        }
        let vGap = verticalGap * scale
        let availH = strip.height - vGap * CGFloat(max(0, sorted.count - 1))
        let prefHs = sorted.map { min(strip.height, $0.preferredSize.height) }
        let minHs = sorted.map(\.minSize.height)
        let minHSum = minHs.reduce(0, +)
        guard availH > 0, minHSum <= availH + 0.01 else { return nil }

        let heights: [CGFloat]
        let prefHSum = prefHs.reduce(0, +)
        if prefHSum <= availH {
            heights = prefHs
        } else {
            let extra = max(0, availH - minHSum)
            let flexes = zip(prefHs, minHs).map { max(0, $0 - $1) }
            let flexSum = flexes.reduce(0, +)
            if flexSum > 0 {
                heights = zip(minHs, flexes).map { ( $0 + extra * ($1 / flexSum) ).rounded(.down) }
            } else {
                heights = minHs
            }
        }

        // Initial ideal Y positions clamped inside strip.
        var minYs = sorted.enumerated().map { i, spec -> CGFloat in
            let h = heights[i]
            let raw: CGFloat
            switch spec.anchorAlign {
            case .center: raw = spec.anchorY - h / 2
            case .fromBottom(let offset): raw = spec.anchorY - offset
            case .fromTop(let offset): raw = spec.anchorY + offset - h
            }
            return min(max(strip.minY, raw), strip.maxY - h)
        }

        // Pass 1 (top-down): keep lower neighbors clear by at least vGap.
        if sorted.count > 1 {
            for i in 1..<sorted.count {
                let ceiling = minYs[i - 1] - vGap - heights[i]
                if minYs[i] > ceiling { minYs[i] = ceiling }
            }
            // Pass 2 (bottom-up): push upper neighbors up if bottom overflowed strip.minY.
            if minYs[sorted.count - 1] < strip.minY {
                minYs[sorted.count - 1] = strip.minY
                for i in stride(from: sorted.count - 2, through: 0, by: -1) {
                    let floorY = minYs[i + 1] + heights[i + 1] + vGap
                    if minYs[i] < floorY { minYs[i] = floorY }
                }
            }
        }

        guard minYs.first.map({ $0 + heights[0] <= strip.maxY + 0.5 }) ?? true else { return nil }

        return sorted.enumerated().map { i, spec in
            let w = min(spec.preferredSize.width, max(spec.minSize.width, laneWidth)).rounded()
            let h = heights[i].rounded()
            let x = side == .left ? laneEdgeX.rounded() : laneEdgeX.rounded() - w
            let rect = CGRect(x: x, y: minYs[i].rounded(), width: w, height: h)
            let wFill = spec.preferredSize.width > 0 ? rect.width / spec.preferredSize.width : 1
            let hFill = spec.preferredSize.height > 0 ? rect.height / spec.preferredSize.height : 1
            return DraftSlot(spec: spec, lane: laneIndex, rect: rect, fillRatio: min(wFill, hFill))
        }
    }

    // MARK: Global rebalance fallback

    private static func rebalance(requests: [PopoutSpec], strip: CGRect,
                                  scale: CGFloat) -> [PopoutSide: [[PopoutSpec]]]? {
        let left = requests.filter { $0.side == .left }.sorted { $0.anchorY > $1.anchorY }
        let right = requests.filter { $0.side == .right }.sorted { $0.anchorY > $1.anchorY }
        let leftPartitions = partitions(of: left)
        let rightPartitions = partitions(of: right)

        var bestLanes: [PopoutSide: [[PopoutSpec]]]?
        var bestFill: CGFloat = -1
        var bestTotalLanes = Int.max

        for lp in leftPartitions {
            for rp in rightPartitions {
                let candidate: [PopoutSide: [[PopoutSpec]]] = [.left: lp, .right: rp]
                guard let placed = solveFixed(lanesBySide: candidate, strip: strip, scale: scale) else { continue }
                let fill = placed.values.map(\.fillRatio).min() ?? 1
                let count = lp.count + rp.count
                if fill > bestFill + 0.015 || (abs(fill - bestFill) <= 0.015 && count < bestTotalLanes) {
                    bestFill = fill
                    bestTotalLanes = count
                    bestLanes = candidate
                }
            }
        }
        return bestLanes
    }

    /// Generates all ways to split `specs` across 1..N lanes (kept compact for up to 4 items per side).
    private static func partitions(of specs: [PopoutSpec]) -> [[[PopoutSpec]]] {
        guard !specs.isEmpty else { return [[]] }
        var result: [[[PopoutSpec]]] = []
        func build(_ index: Int, _ lanes: [[PopoutSpec]]) {
            if index == specs.count {
                result.append(lanes)
                return
            }
            let item = specs[index]
            for i in 0..<lanes.count {
                var next = lanes
                next[i].append(item)
                build(index + 1, next)
            }
            var newLane = lanes
            newLane.append([item])
            build(index + 1, newLane)
        }
        build(0, [])
        return result
    }

    // MARK: Option B3 hybrid connector resolution

    private static func finalize(_ placed: [PopoutID: DraftSlot], strip: CGRect, scale: CGFloat) -> [PopoutID: PopoutSlot] {
        let halfBar = (LCARSSpec.bridgeHeight / 2) * scale
        let bridgeGap = LCARSSpec.bridgeGap * scale
        let allRects = placed.mapValues(\.rect)
        var out: [PopoutID: PopoutSlot] = [:]

        for (id, draft) in placed {
            let rect = draft.rect
            let spec = draft.spec
            let pad = min(halfBar + 4 * scale, rect.height / 2)
            let clampedY = min(max(spec.anchorY, rect.minY + pad), rect.maxY - pad)
            let aligned = abs(clampedY - spec.anchorY) <= 1.5 * scale

            let connector: PopoutConnector
            let connectorY: CGFloat
            if !aligned {
                connector = .stubAndCap
                connectorY = clampedY
            } else if draft.lane == 0 {
                connector = .full(length: bridgeGap)
                connectorY = clampedY
            } else {
                let sourceX = spec.side == .left ? strip.minX : strip.maxX
                let railX = spec.side == .left ? rect.minX : rect.maxX
                let span = abs(railX - sourceX)
                let corridor = CGRect(
                    x: min(sourceX, railX) + 1,
                    y: spec.anchorY - halfBar - 2 * scale,
                    width: max(0, span - 2),
                    height: (LCARSSpec.bridgeHeight + 4) * scale
                )
                let blocked = allRects.contains { otherID, otherRect in
                    otherID != id && otherRect.intersects(corridor)
                }
                if blocked {
                    connector = .stubAndCap
                    connectorY = clampedY
                } else {
                    connector = .full(length: span)
                    connectorY = spec.anchorY
                }
            }

            out[id] = PopoutSlot(
                id: id,
                side: spec.side,
                lane: draft.lane,
                rect: rect,
                anchorY: spec.anchorY,
                connector: connector,
                connectorY: connectorY
            )
        }
        return out
    }
}
