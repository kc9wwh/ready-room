import CoreGraphics

let commsSidePanelTests: [(String, () throws -> Void)] = [
    ("testSidePanelFrame", testSidePanelFrame),
    ("testRevealDelays", testRevealDelays),
]

func testSidePanelFrame() {
    let vis = CGRect(x: 0, y: 80, width: 1728, height: 1000)
    check(CommsSidePanelMetrics.frame(in: vis, scale: 1) == CGRect(x: 1728 - 14 - 390, y: 80 + 14, width: 390, height: 1000 - 6 - 14), "scale 1")
    let big = CommsSidePanelMetrics.frame(in: CGRect(x: 0, y: 0, width: 600, height: 500), scale: 2)
    check(big.minX >= 0 && big.maxX <= 600 && big.minY >= 0 && big.maxY <= 500, "left the screen: \(big)")
}

func testRevealDelays() {
    check(CommsSidePanelMetrics.openDelay(0) == 0 && abs(CommsSidePanelMetrics.openDelay(4) - 0.36) < 1e-9, "open stagger")
    check(abs(CommsSidePanelMetrics.closeDelay(0) - 0.2) < 1e-9 && CommsSidePanelMetrics.closeDelay(4) == 0, "close order")
    check(abs(CommsSidePanelMetrics.closeTotal - 0.4) < 1e-9, "close total")
}
