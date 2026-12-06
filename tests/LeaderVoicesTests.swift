import Foundation

let leaderVoicesTests: [(String, () throws -> Void)] = [
    ("testLoadVoices", testLoadVoices),
    ("testPickAvoidsVoicesAndNamesInUse", testPickAvoidsVoicesAndNamesInUse),
    ("testPickReusesVoiceWithFreshName", testPickReusesVoiceWithFreshName),
    ("testPickWithoutVoicesUsesFallback", testPickWithoutVoicesUsesFallback),
    ("testProfileFallsBackForUnknownVoice", testProfileFallsBackForUnknownVoice),
    ("testBundledVoicesAreComplete", testBundledVoicesAreComplete),
]

/// <dir>/<id>/default.wav, default.txt and names.txt for each id; `names: nil` leaves names.txt out.
func voiceFolder(_ voices: [(id: String, names: String?)]) -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("leader-voices-\(UUID().uuidString)", isDirectory: true)
    let wav = WAV.encode(pcm16: [0], sampleRate: 16_000)
    for (id, names) in voices {
        let sub = dir.appendingPathComponent(id, isDirectory: true)
        try! FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try! wav.write(to: sub.appendingPathComponent("default.wav"))
        try! "Hello.".write(to: sub.appendingPathComponent("default.txt"), atomically: true, encoding: .utf8)
        if let names {
            try! names.write(to: sub.appendingPathComponent("names.txt"), atomically: true, encoding: .utf8)
        }
    }
    return dir
}

func testLoadVoices() {
    let dir = voiceFolder([("ben", "# men\nBen Archer\n\nOwen Hale\n"), ("ana", "Ana Ruiz"), ("zed", nil)])
    let voices = LeaderVoices.load(directory: dir)
    check(voices.map(\.id) == ["ana", "ben"], "ids \(voices.map(\.id))")
    check(voices[1].names == ["Ben Archer", "Owen Hale"] && voices[0].profile.refText == "Hello.", "contents")
}

func testPickAvoidsVoicesAndNamesInUse() {
    let v = LeaderVoices.load(directory: voiceFolder([("v1", "Ana Ruiz\nBea Cole"), ("v2", "Cal Ng")]))
    let picked = LeaderPicker.pick(voices: v, inUse: [TeamLeader(name: "Ana Ruiz", voice: "v1")], random: { _ in 0 })
    check(picked == TeamLeader(name: "Cal Ng", voice: "v2"), "picked \(picked)")
}

func testPickReusesVoiceWithFreshName() {
    let v = LeaderVoices.load(directory: voiceFolder([("v1", "Ana Ruiz\nBea Cole"), ("v2", "Cal Ng")]))
    let used = [TeamLeader(name: "Ana Ruiz", voice: "v1"), TeamLeader(name: "Cal Ng", voice: "v2")]
    check(LeaderPicker.pick(voices: v, inUse: used, random: { _ in 0 }) == TeamLeader(name: "Bea Cole", voice: "v1"), "fresh name")
}

func testPickWithoutVoicesUsesFallback() {
    let used = [TeamLeader(name: LeaderPicker.fallbackNames[0], voice: nil)]
    check(LeaderPicker.pick(voices: [], inUse: used, random: { _ in 0 }) == TeamLeader(name: LeaderPicker.fallbackNames[1], voice: nil), "fallback")
}

func testProfileFallsBackForUnknownVoice() {
    let v = LeaderVoices.load(directory: voiceFolder([("v1", "Ana Ruiz")]))
    check(LeaderVoices.profile(for: "v1", in: v) == v[0].profile, "known")
    check(LeaderVoices.profile(for: "gone", in: v) == nil && LeaderVoices.profile(for: nil, in: v) == nil, "unknown or none is Dax's")
}

func testBundledVoicesAreComplete() {
    let voices = LeaderVoices.load(directory: URL(fileURLWithPath: "Resources/Voices"))
    check((6...8).contains(voices.count), "voices \(voices.count)")
    check(voices.allSatisfy { $0.names.count >= 4 }, "names per voice")
    let names = voices.flatMap(\.names)
    check(Set(names).count == names.count, "a name is in two voices")
}
