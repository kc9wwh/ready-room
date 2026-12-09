import CoreGraphics
import Foundation

let lcarsElbowTests: [(String, () throws -> Void)] = [
    ("testArmEndIsRailPlusInnerCorner", testArmEndIsRailPlusInnerCorner),
    ("testColumnElbowMatchesTheSpecPath", testColumnElbowMatchesTheSpecPath),
    ("testDownwardElbowMirrorsTheUpwardOne", testDownwardElbowMirrorsTheUpwardOne),
    ("testTopFrameHasASmallCornerAndABottomElbow", testTopFrameHasASmallCornerAndABottomElbow),
    ("testFirstSegmentStartsAtTheArmEndInTheElbowColor", testFirstSegmentStartsAtTheArmEndInTheElbowColor),
]

func testArmEndIsRailPlusInnerCorner() {
    check(LCARSElbow.armEnd(rail: 72) == 116, "column arm ends at \(LCARSElbow.armEnd(rail: 72))")
    check(LCARSElbow.armEnd(rail: 40) == 84, "flyout arm ends at \(LCARSElbow.armEnd(rail: 40))")
    check(LCARSElbow.height == 66, "elbow height \(LCARSElbow.height)")
}

/// `M0 66 V48 A48 48 0 0 1 48 0 H116 V22 A44 44 0 0 0 72 66 Z`, sampled: one filled shape, fillet included.
func testColumnElbowMatchesTheSpecPath() {
    let p = LCARSElbow.railPath(rail: 72, height: 66, top: .elbow, bottom: .square)
    let box = p.boundingBoxOfPath
    check(box.minX == 0 && box.minY == 0, "box origin \(box.origin)")
    check(abs(box.maxX - 116) < 0.01 && abs(box.maxY - 66) < 0.01, "box \(box)")
    let inside: [(CGFloat, CGFloat, String)] = [
        (60, 10, "arm"), (114, 20, "arm end"), (74, 24, "fillet by the rail"), (36, 60, "rail"), (48, 2, "outer curve top"),
    ]
    for (x, y, what) in inside { check(p.contains(CGPoint(x: x, y: y)), "\(what) (\(x), \(y)) should be filled") }
    let outside: [(CGFloat, CGFloat, String)] = [
        (3, 3, "outside the outer radius"), (110, 60, "inside the inner radius"), (100, 30, "inner curve"), (117, 10, "past the arm"),
    ]
    for (x, y, what) in outside { check(!p.contains(CGPoint(x: x, y: y)), "\(what) (\(x), \(y)) should be empty") }
}

func testDownwardElbowMirrorsTheUpwardOne() {
    let up = LCARSElbow.railPath(rail: 72, height: 200, top: .elbow, bottom: .square)
    let down = LCARSElbow.railPath(rail: 72, height: 200, top: .square, bottom: .elbow)
    for (x, y) in [(60.0, 10.0), (74.0, 24.0), (3.0, 3.0), (110.0, 60.0), (100.0, 30.0), (30.0, 120.0)] {
        check(up.contains(CGPoint(x: x, y: y)) == down.contains(CGPoint(x: x, y: 200 - y)),
              "(\(x), \(y)) is not mirrored")
    }
}

func testTopFrameHasASmallCornerAndABottomElbow() {
    let p = LCARSElbow.railPath(rail: 72, height: 160, top: .corner(LCARSElbow.panelCorner), bottom: .elbow)
    check(!p.contains(CGPoint(x: 1, y: 1)), "the top-left corner should be rounded")
    check(p.contains(CGPoint(x: 8, y: 8)), "the top-left corner is a small 16 corner, not the 48 elbow")
    check(p.contains(CGPoint(x: 100, y: 150)), "the bottom arm should run under the content")
    check(!p.contains(CGPoint(x: 100, y: 5)), "the top has no arm")
    check(!p.contains(CGPoint(x: 3, y: 157)), "the bottom-left is the 48 outer elbow")
}

/// Every column frame bar: its first segment starts at the elbow's arm end and takes the elbow's color.
func testFirstSegmentStartsAtTheArmEndInTheElbowColor() {
    let atmos = "1C3C55", top = "52596E"
    let bars: [(String, [LBarSegment], String)] = [
        ("top frame", ColumnChrome.conditionBar(condition: "OPERATIONS", conditionRole: "railTop", registry: "NX-76884"), top),
        ("main top", ColumnChrome.mainTopBar(), atmos),
        ("main bottom", ColumnChrome.bottomBar(stardate: "80924.9"), atmos),
    ]
    for rail: CGFloat in [72, 40] {
        let path = LCARSElbow.railPath(rail: rail, height: 120, top: .elbow, bottom: .square)
        check(abs(path.boundingBoxOfPath.maxX - LCARSFrameBar.firstSegmentX(rail: rail)) < 0.01,
              "the arm ends at \(path.boundingBoxOfPath.maxX), the bar starts at \(LCARSFrameBar.firstSegmentX(rail: rail))")
    }
    for (name, bar, elbow) in bars {
        let resolved = LCARSFrameBar.resolve(bar, elbowHex: elbow)
        check(resolved.first?.hex == elbow, "\(name): first segment \(resolved.first?.hex ?? "nil") is not the elbow's \(elbow)")
        check(resolved.dropFirst().elementsEqual(bar.dropFirst()), "\(name): later segments changed")
    }
}
