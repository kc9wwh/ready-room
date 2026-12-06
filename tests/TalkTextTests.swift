import Foundation

let talkTextTests: [(String, () throws -> Void)] = [
    ("testFenceGatePassesProseAtOnce", testFenceGatePassesProseAtOnce),
    ("testFenceGateStopsAtFence", testFenceGateStopsAtFence),
    ("testFenceGateHidesUnclosedBlock", testFenceGateHidesUnclosedBlock),
]

func testFenceGatePassesProseAtOnce() {
    var g = FenceGate()
    check(g.append("Done. The lab") == "Done. The lab" && g.append("el's fixed, use `x` here.") == "el's fixed, use `x` here.", "prose and inline code")
}

func testFenceGateStopsAtFence() {
    var g = FenceGate()
    let out = g.append("Done.\n`") + g.append("``mission-result\n{\"summary\":\"x\"}\n```\nmore")
    check(out == "Done.\n" && g.flush() == "", "out \(out)")
}

func testFenceGateHidesUnclosedBlock() {
    check(FenceGate.visible("Fixed it.\n\n```mission-result\n{\"summary\":") == "Fixed it.\n\n", "unclosed")
    var g = FenceGate()
    check(g.append("Ok.\n``") == "Ok.\n" && g.flush() == "``", "held start released")
}
