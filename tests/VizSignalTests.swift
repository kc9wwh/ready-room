import Foundation

let vizSignalTests: [(String, () throws -> Void)] = [
    ("testMirroredBands", testMirroredBands),
    ("testSmoothingFallsSlowly", testSmoothingFallsSlowly),
    ("testEnergiesSplit", testEnergiesSplit),
    ("testTaperZeroAtEnds", testTaperZeroAtEnds),
    ("testHistoryCapsAndIndexes", testHistoryCapsAndIndexes),
    ("testMeshRipplesFromCentre", testMeshRipplesFromCentre),
    ("testStillModesDontAnimate", testStillModesDontAnimate),
    ("testVisualizerSizes", testVisualizerSizes),
    ("testListeningShapeIsFlatter", testListeningShapeIsFlatter),
    ("testEngineKeeps28BandsForAnyInput", testEngineKeeps28BandsForAnyInput),
    ("testWorkingPulseGoesIntoHistoryOnly", testWorkingPulseGoesIntoHistoryOnly),
    ("testWorkingPulseStillRipplesTheMesh", testWorkingPulseStillRipplesTheMesh),
    ("testVizModeFromDebriefState", testVizModeFromDebriefState),
    ("testSpeakingReachesFullScaleAndSnapsBack", testSpeakingReachesFullScaleAndSnapsBack),
    ("testReactiveListeningJumpsAcrossBands", testReactiveListeningJumpsAcrossBands),
]

func testMirroredBands() {
    check(VizSignal.mirroredBand(bar: 0, of: 112) == 0 && VizSignal.mirroredBand(bar: 56, of: 112) == 27, "bass at the top, highs at the bottom")
    check((0..<56).allSatisfy { VizSignal.mirroredBand(bar: $0, of: 112) == VizSignal.mirroredBand(bar: 111 - $0, of: 112) }, "halves mirror")
    check(VizSignal.mirroredBand(bar: 27, of: 112) == 13 && VizSignal.mirroredBand(bar: 20, of: 40) == 27, "spread over 28 bands, mini count")
}

func testSmoothingFallsSlowly() {
    check(VizSignal.smooth([0.2, 0.9], previous: [1, 0.1], decay: 0.84) == [0.84, 0.9], "rise fast, fall at 0.84")
}

func testEnergiesSplit() {
    var b = [Float](repeating: 0, count: 28)
    for i in 0...6 { b[i] = 0.7 }
    for i in 18...27 { b[i] = 0.2 }
    let e = VizSignal.energies(b)
    check(abs(e.low - 0.7) < 1e-5 && e.mid == 0 && abs(e.high - 0.2) < 1e-5, "energies \(e)")
}

func testTaperZeroAtEnds() {
    check(abs(VizSignal.taper(0)) < 1e-9 && abs(VizSignal.taper(1)) < 1e-9 && abs(VizSignal.taper(0.5) - 1) < 1e-9, "taper")
}

func testHistoryCapsAndIndexes() {
    let engine = VizEngine()
    var f = engine.step(VizInput(mode: .speaking, bands: [Float](repeating: 1, count: 28), level: 0))
    for _ in 0..<99 { f = engine.step(VizInput(mode: .speaking, bands: [Float](repeating: 0, count: 28), level: 0)) }
    check(f.history.count == 80, "history \(f.history.count)")
    check(VizSignal.historyIndex(distance: 0.39) == 1 && VizSignal.historyIndex(distance: 100) == 79, "index")
}

func testMeshRipplesFromCentre() {
    let engine = VizEngine()
    let f = engine.step(VizInput(mode: .speaking, bands: [Float](repeating: 0.9, count: 28), level: 0))
    let h = VizSignal.meshHeights(f, noise: [Double](repeating: 1, count: 41 * 24))
    let centre = 10 * 41 + 20, corner = 23 * 41 + 0   // z row 10 = 5.3 (d = 0.1), x column 20 = 0
    check(h.count == 41 * 24 && h[centre] > h[corner] + 0.1, "centre \(h[centre]) corner \(h[corner])")
}

func testStillModesDontAnimate() {
    check(!VizMode.standby.animates && !VizMode.approval.animates && !VizMode.error.animates, "still modes animate")
    check(VizMode(.awaitingApproval(ask("r1"))) == .approval && VizMode(CommsState.transcribing) == .working, "mapping")
    check(VizMode.approval.label == "APPROVAL" && VizMode.error.label == "FAULT", "labels")
}

func testVisualizerSizes() {
    check(VizSignal.size(of: .ring, height: VizSignal.panelHeight(.ring)) == CGSize(width: 260, height: 260), "ring")
    check(VizSignal.size(of: .mesh, height: VizSignal.panelHeight(.mesh)) == CGSize(width: 306, height: 204), "mesh")
    check(VizSignal.size(of: .scope, height: VizSignal.panelHeight(.scope)) == CGSize(width: 306, height: 170), "scope")
}

func testListeningShapeIsFlatter() {
    let b = VizSignal.listeningBands(level: 1)
    check(b.count == 28 && b[13] > b[0] && abs(b[0] - 0.4) < 1e-5, "listening shape \(b[0]) \(b[13])")
}

func testEngineKeeps28BandsForAnyInput() {
    for count in [0, 5, 40] {
        let engine = VizEngine()
        let f = engine.step(VizInput(mode: .speaking, bands: [Float](repeating: 0.5, count: count), level: 0))
        check(f.bands.count == 28, "\(count) bands in, \(f.bands.count) out")
        check(f.loudness.isFinite && f.history.allSatisfy { $0.isFinite }, "non-finite loudness for \(count) bands")
    }
}

func testWorkingPulseGoesIntoHistoryOnly() {
    // The first working step (t = 1/30 s) lands on a pulse. The pulse feeds the mesh's history, but loudness stays the
    // band mean, so the ring's loudness arc doesn't flash while she works.
    let engine = VizEngine()
    let pulse = engine.step(VizInput(mode: .working, bands: [], level: 0))
    check(pulse.loudness == 0, "working pulse set loudness \(pulse.loudness)")
    check(abs(pulse.history[0] - 0.55) < 1e-6, "working pulse missing from history: \(pulse.history[0])")
    var later = pulse
    for _ in 0..<9 { later = engine.step(VizInput(mode: .working, bands: [], level: 0)) }
    check(later.loudness == 0 && later.history[0] == 0, "between pulses: \(later.loudness) \(later.history[0])")
    check(abs(later.history[9] - 0.55) < 1e-6, "the pulse didn't travel back through the history")
}

func testWorkingPulseStillRipplesTheMesh() {
    // Ten working steps in, the first pulse (steps 1-3) sits at history 7-9, so it has travelled out to d = 1.4-2.0.
    let engine = VizEngine()
    var f = VizFrame.still(.working)
    for _ in 0..<10 { f = engine.step(VizInput(mode: .working, bands: [], level: 0)) }
    var calm = f
    calm.history = [Float](repeating: 0, count: VizSignal.historyLength)
    let ones = [Double](repeating: 1, count: 41 * 24)
    let h = VizSignal.meshHeights(f, noise: ones), flat = VizSignal.meshHeights(calm, noise: ones)
    let ring = 14 * 41 + 20, centre = 10 * 41 + 20   // z row 14 = 6.78 (d = 1.58), z row 10 = 5.3 (d = 0.1); x = 0
    check(h[ring] - flat[ring] > 0.05, "no pulse ring at d = 1.58: \(h[ring]) vs \(flat[ring])")
    check(abs(h[centre] - flat[centre]) < 1e-9, "the centre moved between pulses: \(h[centre]) vs \(flat[centre])")
}

func testVizModeFromDebriefState() {
    check(VizMode(DebriefState.standby) == .standby, "standby")
    check(VizMode(DebriefState.listening) == .listening, "listening")
    check(VizMode(DebriefState.transcribing) == .working, "transcribing")
    check(VizMode(DebriefState.working) == .working, "working")
    check(VizMode(DebriefState.speaking) == .speaking, "speaking")
    check(VizMode(DebriefState.error("x")) == .error, "error")
}

func testSpeakingReachesFullScaleAndSnapsBack() {
    let engine = VizEngine()
    var speech = [Float](repeating: 0.02, count: 28)
    for i in 4...16 { speech[i] = 0.45 }
    let hot = engine.step(VizInput(mode: .speaking, bands: speech, level: 0))
    check((hot.bands.max() ?? 0) >= 0.9, "peak \(hot.bands.max() ?? 0)")
    check(hot.loudness >= 0.5, "loudness \(hot.loudness)")

    var settled = hot
    for _ in 0..<6 {
        settled = engine.step(VizInput(mode: .speaking, bands: [Float](repeating: 0, count: 28), level: 0))
    }
    check((settled.bands.max() ?? 1) < 0.25, "snap back \(settled.bands.max() ?? 1)")
}

func testReactiveListeningJumpsAcrossBands() {
    check(VizSignal.reactiveListeningBands(level: 0, t: 1.0).allSatisfy { $0 == 0 }, "silence")
    let engine = VizEngine()
    var f1 = VizFrame.still(.listening)
    for _ in 0..<5 { f1 = engine.step(VizInput(mode: .listening, bands: [], level: 0.7)) }
    var f2 = f1
    for _ in 0..<5 { f2 = engine.step(VizInput(mode: .listening, bands: [], level: 0.7)) }
    let hi = f1.bands.max() ?? 0, lo = f1.bands.min() ?? 1
    check(hi >= 0.85, "listening peak \(hi)")
    check(hi - lo > 0.25, "spread \(hi - lo)")
    check(f1.bands != f2.bands, "bands stay static over time")
}
