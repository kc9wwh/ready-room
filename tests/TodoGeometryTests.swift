import CoreGraphics

let geometryTests: [(String, () throws -> Void)] = [
    ("testGeometryClamps", testGeometryClamps),
    ("testPanelOutlineFollowsRail", testPanelOutlineFollowsRail),
]

func testGeometryClamps() {
    let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
    for s in [CGFloat(1), 1.5] {
        let detail = CGSize(width: 340 * s, height: 300 * s)
        let low = TodoGeometry.detailRect(anchorY: 20, x: 400, size: detail, bounds: bounds)
        check(low.minY == 0, "detail near bottom not clamped: \(low) at scale \(s)")
        let mid = TodoGeometry.detailRect(anchorY: 450, x: 400, size: detail, bounds: bounds)
        check(mid.midY == 450 && mid.size == detail, "detail not centered: \(mid)")
        let high = TodoGeometry.detailRect(anchorY: 890, x: 400, size: detail, bounds: bounds)
        check(high.maxY == 900, "detail near top not clamped: \(high)")

        let tall = TodoGeometry.backlogRect(headerBottomY: 200, x: 400, size: CGSize(width: 380 * s, height: 2000), bounds: bounds)
        check(tall.minY == 200 && tall.maxY == 900, "tall backlog: \(tall)")
        let short = TodoGeometry.backlogRect(headerBottomY: 200, x: 400, size: CGSize(width: 380 * s, height: 300), bounds: bounds)
        check(short.minY == 200 && short.maxY == 500, "short backlog: \(short)")
        let right = TodoGeometry.backlogRect(headerBottomY: 200, x: 1300, size: CGSize(width: 380 * s, height: 300), bounds: bounds)
        check(right.maxX <= 1440 && right.width == 380 * s, "backlog off the right edge: \(right)")
        check(bounds.contains(right) && bounds.contains(tall) && bounds.contains(low) && bounds.contains(high), "outside bounds at \(s)")
    }
}

func testPanelOutlineFollowsRail() {
    let elbow = LCARSSpec.outerElbow(rail: LCARSSpec.railFlyout)
    let cap = LCARSSpec.capRadius
    let left = TodoGeometry.outline(railOnRight: false, elbow: elbow, cap: cap)
    check(left == TodoGeometry.PanelOutline(topLeading: elbow, bottomLeading: elbow, bottomTrailing: cap, topTrailing: cap),
          "left rail outline \(left)")
    let right = TodoGeometry.outline(railOnRight: true, elbow: elbow, cap: cap)
    check(right == TodoGeometry.PanelOutline(topLeading: cap, bottomLeading: cap, bottomTrailing: elbow, topTrailing: elbow),
          "right rail outline \(right)")
}
