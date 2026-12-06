import Foundation

let mediaDuckTests: [(String, () throws -> Void)] = [
    ("testDuckedSpotifyVolume", testDuckedSpotifyVolume),
    ("testSpotifyDuckStateNormalCycle", testSpotifyDuckStateNormalCycle),
    ("testSpotifyDuckStateCancelsInFlightRead", testSpotifyDuckStateCancelsInFlightRead),
    ("testSpotifyDuckStateIgnoresDuplicateDuckAndNotPlaying", testSpotifyDuckStateIgnoresDuplicateDuckAndNotPlaying),
    ("testSpotifyDuckStateHandlesReadFailureOrZeroVolume", testSpotifyDuckStateHandlesReadFailureOrZeroVolume),
    ("testShouldRestoreSpotifyTolerance", testShouldRestoreSpotifyTolerance),
    ("testPlexDuckScripts", testPlexDuckScripts),
]

func testDuckedSpotifyVolume() {
    check(MediaDuck.duckedSpotify(from: 80, factor: 0.2) == 16, "80 * 0.2 -> 16")
    check(MediaDuck.duckedSpotify(from: 51, factor: 0.2) == 10, "51 * 0.2 -> 10 (rounded)")
    check(MediaDuck.duckedSpotify(from: 0, factor: 0.2) == nil, "zero volume")
    check(MediaDuck.duckedSpotify(from: -5, factor: 0.2) == nil, "negative volume clamped to 0")
    check(MediaDuck.duckedSpotify(from: 150, factor: 0.2) == 20, "volume > 100 clamped to 100")
    check(MediaDuck.duckedSpotify(from: 80, factor: 1.0) == nil, "factor 1.0 does not duck")
    check(MediaDuck.duckedSpotify(from: 80, factor: 1.5) == nil, "factor > 1.0 clamped to 1.0")
    check(MediaDuck.duckedSpotify(from: 1, factor: 0.9) == nil, "rounded target >= volume returns nil")
    check(MediaDuck.duckedSpotify(from: 80, factor: -0.5) == 0, "negative factor clamped to 0")
}

func testSpotifyDuckStateNormalCycle() {
    var state = SpotifyDuckState()
    check(!state.isDucked, "starts idle")

    let a1 = state.duck(factor: 0.2, spotifyPlaying: true)
    check(a1 == .readVolume(token: 1), "duck triggers read: \(a1)")
    check(!state.isDucked, "not ducked until volume is set")

    let a2 = state.didReadVolume(80, token: 1)
    check(a2 == .setVolume(16), "read sets ducked volume: \(a2)")
    check(state.isDucked, "now ducked")

    let a3 = state.restore()
    check(a3 == .restoreVolume(original: 80, expectedDucked: 16), "restore returns original and expected: \(a3)")
    check(!state.isDucked, "no longer ducked")
}

func testSpotifyDuckStateCancelsInFlightRead() {
    var state = SpotifyDuckState()
    check(state.duck(factor: 0.2, spotifyPlaying: true) == .readVolume(token: 1), "starts reading")
    check(state.restore() == .none, "restore while reading cancels without touching volume")
    check(state.didReadVolume(80, token: 1) == .none, "stale read ignored")
    check(!state.isDucked, "stays idle")

    // Subsequent duck gets a new token and works normally.
    let next = state.duck(factor: 0.2, spotifyPlaying: true)
    check(next == .readVolume(token: 2), "next duck increments token: \(next)")
    check(state.didReadVolume(80, token: 1) == .none, "old token ignored even while reading again")
    check(state.didReadVolume(80, token: 2) == .setVolume(16), "current token succeeds")
}

func testSpotifyDuckStateIgnoresDuplicateDuckAndNotPlaying() {
    var state = SpotifyDuckState()
    check(state.duck(factor: 0.2, spotifyPlaying: false) == .none, "ignores when not playing")
    check(state.restore() == .none, "restore from idle is none")

    check(state.duck(factor: 0.2, spotifyPlaying: true) == .readVolume(token: 1), "first duck")
    check(state.duck(factor: 0.2, spotifyPlaying: true) == .none, "ignores duplicate duck while reading")
    check(state.didReadVolume(50, token: 1) == .setVolume(10), "sets volume")
    check(state.duck(factor: 0.2, spotifyPlaying: true) == .none, "never double-ducks while already ducked")
}

func testSpotifyDuckStateHandlesReadFailureOrZeroVolume() {
    var state = SpotifyDuckState()
    check(state.duck(factor: 0.2, spotifyPlaying: true) == .readVolume(token: 1), "starts read 1")
    check(state.didReadVolume(nil, token: 1) == .none, "nil read returns none")
    check(!state.isDucked, "back to idle after nil")

    check(state.duck(factor: 0.2, spotifyPlaying: true) == .readVolume(token: 2), "later duck works")
    check(state.didReadVolume(0, token: 2) == .none, "zero volume returns none")
    check(!state.isDucked, "back to idle after zero")

    check(state.duck(factor: 0.2, spotifyPlaying: true) == .readVolume(token: 3), "later duck still works")
    check(state.didReadVolume(70, token: 3) == .setVolume(14), "succeeds")
}

func testShouldRestoreSpotifyTolerance() {
    check(MediaDuck.shouldRestoreSpotify(current: 16, expectedDucked: 16), "exact match")
    check(MediaDuck.shouldRestoreSpotify(current: 14, expectedDucked: 16), "-2 within tolerance")
    check(MediaDuck.shouldRestoreSpotify(current: 18, expectedDucked: 16), "+2 within tolerance")
    check(!MediaDuck.shouldRestoreSpotify(current: 13, expectedDucked: 16), "-3 outside tolerance")
    check(!MediaDuck.shouldRestoreSpotify(current: 19, expectedDucked: 16), "+3 outside tolerance")
}

func testPlexDuckScripts() {
    let s = MediaDuck.plexDuckScript(factor: 0.2)
    check(s.contains("0.200"), "formatted factor: \(s)")
    check(s.contains("rrDuckOrig") && s.contains("rrDuckSet"), "dataset keys")
    check(s.contains("m.paused") && s.contains("m.muted"), "skips paused and muted elements")

    check(MediaDuck.plexDuckScript(factor: 1.0) == "true", "factor 1.0 is no-op")
    check(MediaDuck.plexDuckScript(factor: 1.5) == "true", "factor > 1 is no-op")

    let r = MediaDuck.plexRestoreScript
    check(r.contains("rrDuckOrig") && r.contains("rrDuckSet"), "restore reads dataset keys")
    check(r.contains("delete m.dataset.rrDuckOrig") && r.contains("delete m.dataset.rrDuckSet"), "clears dataset keys")
    check(!r.contains("m.paused"), "restore does not skip paused media")
}
