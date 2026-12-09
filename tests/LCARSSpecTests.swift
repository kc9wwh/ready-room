import Foundation

let lcarsSpecTests: [(String, () throws -> Void)] = [
    ("testOuterElbowOnColumnRail", testOuterElbowOnColumnRail),
    ("testOuterElbowOnFlyoutRail", testOuterElbowOnFlyoutRail),
    ("testInnerCornerIsTwoBars", testInnerCornerIsTwoBars),
    ("testSpecTokens", testSpecTokens),
]

func testOuterElbowOnColumnRail() {
    check(LCARSSpec.outerElbow(rail: 72) == 48, "72 rail elbow \(LCARSSpec.outerElbow(rail: 72))")
}

func testOuterElbowOnFlyoutRail() {
    check(LCARSSpec.outerElbow(rail: 40) == 28, "40 rail elbow \(LCARSSpec.outerElbow(rail: 40))")
}

func testInnerCornerIsTwoBars() {
    check(LCARSSpec.innerCorner == 2 * LCARSSpec.bar, "inner corner \(LCARSSpec.innerCorner) is not 2 × \(LCARSSpec.bar)")
}

func testSpecTokens() {
    check(LCARSSpec.railColumn == 72, "column rail \(LCARSSpec.railColumn)")
    check(LCARSSpec.railFlyout == 40, "flyout rail \(LCARSSpec.railFlyout)")
    check(LCARSSpec.bar == 22, "bar \(LCARSSpec.bar)")
    check(LCARSSpec.capRadius == 11, "cap radius \(LCARSSpec.capRadius)")
    check(LCARSSpec.panelGap == 5, "panel gap \(LCARSSpec.panelGap)")
    check(LCARSSpec.segmentGap == 8, "segment gap \(LCARSSpec.segmentGap)")
    check(LCARSSpec.frameDivider == 10, "frame divider \(LCARSSpec.frameDivider)")
    check(LCARSSpec.bridgeHeight == 14, "bridge height \(LCARSSpec.bridgeHeight)")
    check(LCARSSpec.bridgeGap == 26, "bridge gap \(LCARSSpec.bridgeGap)")
    check(LCARSSpec.contentInset == 24, "content inset \(LCARSSpec.contentInset)")
    check(LCARSSpec.capMinWidth == 34, "cap min width \(LCARSSpec.capMinWidth)")
}
