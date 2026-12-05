import AVFoundation

let audioResampleTests: [(String, () throws -> Void)] = [
    ("testResampleKeepsTheDuration", testResampleKeepsTheDuration),
]

func testResampleKeepsTheDuration() {
    // 0.1 s of tone at 24 kHz, played by an engine already running at 48 kHz.
    let tone = (0..<2400).map { sin(Float($0) * 0.05) * 0.5 }
    guard let src = AudioResample.buffer(tone, rate: 24_000),
          let fast = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1),
          let out = AudioResample.convert(src, to: fast) else { return check(false, "no buffer") }
    check(src.frameLength == 2400 && src.format.sampleRate == 24_000, "source \(src.frameLength) @ \(src.format.sampleRate)")
    check(out.format.sampleRate == 48_000 && abs(Int(out.frameLength) - 4800) <= 64, "converted \(out.frameLength) @ \(out.format.sampleRate)")
    let peak = (0..<Int(out.frameLength)).map { abs(out.floatChannelData![0][$0]) }.max() ?? 0
    check(peak > 0.4 && peak < 0.6, "level kept: \(peak)")
    check(AudioResample.convert(src, to: src.format) === src, "same rate should pass through")
    check(AudioResample.buffer([], rate: 24_000) == nil, "empty chunk made a buffer")
}
