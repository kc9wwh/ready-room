import Foundation

let outputLatencyTests: [(String, () throws -> Void)] = [
    ("testOutputLatencyFromCoreAudio", testOutputLatencyFromCoreAudio),
]

func testOutputLatencyFromCoreAudio() {
    // An AirPlay speaker: Core Audio puts its buffering in the stream latency (two seconds at 44.1 kHz).
    let airplay = OutputLatency.seconds(device: 0, safety: 0, buffer: 512, stream: 88_200, rate: 44_100)
    check(abs(airplay - 2.0116) < 0.001, "AirPlay \(airplay)")
    // Built-in speakers: a few milliseconds.
    let builtIn = OutputLatency.seconds(device: 32, safety: 144, buffer: 512, stream: 0, rate: 48_000)
    check(builtIn > 0.01 && builtIn < 0.02, "built-in \(builtIn)")
    check(OutputLatency.seconds(device: 10, safety: 0, buffer: 0, stream: 0, rate: 0) == 0, "no rate")
    // A nonsense figure is capped, so a bad driver can't hold her voice (and Spotify) for minutes.
    check(OutputLatency.seconds(device: 0, safety: 0, buffer: 0, stream: .max, rate: 44_100) == OutputLatency.maximum, "capped")
    check(OutputLatency.current() >= 0 && OutputLatency.current() <= OutputLatency.maximum, "live figure \(OutputLatency.current())")
}
