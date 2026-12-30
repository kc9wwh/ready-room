import Foundation

let commsVoiceTests: [(String, () throws -> Void)] = [
    ("testVoiceSynthesizesNextWhileOnePlays", testVoiceSynthesizesNextWhileOnePlays),
    ("testVoiceDrainWaitsForPlayback", testVoiceDrainWaitsForPlayback),
    ("testVoiceErrorStopsIt", testVoiceErrorStopsIt),
    ("testVoiceHushDropsQueueAndCarriesOn", testVoiceHushDropsQueueAndCarriesOn),
    ("testVoiceStopIsFinal", testVoiceStopIsFinal),
]

/// Speech whose every `speak` waits until `release()`, so a test can hold a chunk mid-synthesis.
@MainActor final class GatedSpeech: CommsSpeech {
    private(set) var asked: [String] = []
    var failOn: String?
    private var gates: [CheckedContinuation<Void, Never>] = []
    var waiting: Int { gates.count }
    func transcribe(_ wav: Data) async throws -> String { "" }
    func speak(_ text: String, play: @escaping @MainActor (Data) throws -> Void) async throws {
        asked.append(text)
        await withCheckedContinuation { gates.append($0) }
        if text == failOn { throw MLXAudioError.offline }
        try play(WAV.encode(pcm16: [0, 0, 0], sampleRate: 24_000))
    }
    func release() {
        guard !gates.isEmpty else { return }
        gates.removeFirst().resume()
    }
}

@MainActor private struct VoiceRig {
    let speech = GatedSpeech()
    let player = FakePlayer()
    let voice: CommsVoice
    let playing = Box<[Bool]>([])
    init(hold: Bool = true) {
        player.holdFinish = hold
        voice = CommsVoice(speech: speech, player: player)
        let log = playing
        voice.onPlaying = { log.value.append($0) }
    }
}

func testVoiceSynthesizesNextWhileOnePlays() {
    onMain {
        let r = VoiceRig()
        r.voice.say("First sentence.")
        r.voice.say("Second sentence.")
        check(spin { r.speech.waiting == 1 }, "first not asked")
        check(r.speech.asked == ["First sentence."], "two requests at once: \(r.speech.asked)")
        r.speech.release()
        check(spin { r.player.enqueued == 1 }, "first not queued to play")
        check(r.playing.value == [true] && r.voice.isPlaying, "didn't report playing: \(r.playing.value)")
        // The second is made while the first plays.
        check(spin { r.speech.asked == ["First sentence.", "Second sentence."] }, "second not asked while the first plays")
        r.speech.release()
        check(spin { r.player.enqueued == 2 }, "second not queued")
        check(r.playing.value == [true], "reported twice: \(r.playing.value)")
        r.player.playOut()
        check(spin { r.playing.value == [true, false] }, "didn't report running out: \(r.playing.value)")
        check(!r.voice.isBusy, "still busy")
    }
}

func testVoiceDrainWaitsForPlayback() {
    onMain {
        let r = VoiceRig()
        let drained = Box(false)
        r.voice.say("Only one.")
        check(spin { r.speech.waiting == 1 }, "not asked")
        Task { @MainActor in
            await r.voice.drain()
            drained.value = true
        }
        spin(0.05) { false }
        check(!drained.value, "drained before synthesis")
        r.speech.release()
        check(spin { r.player.enqueued == 1 }, "not queued")
        spin(0.05) { false }
        check(!drained.value, "drained while playing")
        r.player.playOut()
        check(spin { drained.value }, "drain never returned")

        // Nothing to say: at once.
        let idle = VoiceRig()
        let done = Box(false)
        Task { @MainActor in
            await idle.voice.drain()
            done.value = true
        }
        check(spin { done.value }, "idle drain waited")
    }
}

func testVoiceErrorStopsIt() {
    onMain {
        let r = VoiceRig(hold: false)
        r.speech.failOn = "Two."
        r.voice.say("One.")
        r.voice.say("Two.")
        r.voice.say("Three.")
        check(spin { r.speech.waiting == 1 }, "first not asked")
        r.speech.release()
        check(spin { r.speech.asked.count == 2 && r.speech.waiting == 1 }, "second not asked")
        r.speech.release()
        let drained = Box(false)
        Task { @MainActor in
            await r.voice.drain()
            drained.value = true
        }
        check(spin { drained.value }, "drain hung after an error")
        check(r.voice.error as? MLXAudioError == .offline, "error \(String(describing: r.voice.error))")
        check(r.speech.asked == ["One.", "Two."], "kept going after the error: \(r.speech.asked)")
        r.voice.say("Four.")
        spin(0.05) { false }
        check(r.speech.asked.count == 2, "said more after the error")
    }
}

func testVoiceHushDropsQueueAndCarriesOn() {
    onMain {
        let r = VoiceRig()
        r.voice.say("One.")
        r.voice.say("Two.")
        check(spin { r.speech.waiting == 1 }, "first not asked")
        r.speech.release()
        check(spin { r.player.enqueued == 1 }, "not playing")
        check(spin { r.speech.asked.count == 2 && r.speech.waiting == 1 }, "second not in synthesis")
        let stops = r.player.stopped
        r.voice.hush()
        check(r.player.stopped == stops + 1, "playback not stopped")
        check(!r.voice.isPlaying && r.playing.value == [true, false], "still playing: \(r.playing.value)")
        // The chunk that was being made is dropped when it arrives.
        r.speech.release()
        spin(0.05) { false }
        check(r.player.enqueued == 1, "hushed chunk played")
        // Later words are spoken.
        r.voice.say("Three.")
        check(spin { r.speech.asked.last == "Three." && r.speech.waiting == 1 }, "nothing after hush: \(r.speech.asked)")
        r.speech.release()
        check(spin { r.player.enqueued == 2 }, "third not played")
    }
}

func testVoiceStopIsFinal() {
    onMain {
        let r = VoiceRig()
        r.voice.say("One.")
        check(spin { r.speech.waiting == 1 }, "not asked")
        r.voice.stop()
        r.speech.release()
        r.voice.say("Two.")
        spin(0.05) { false }
        check(r.player.enqueued == 0 && r.speech.asked == ["One."], "spoke after stop: \(r.speech.asked)")
        check(!r.voice.isBusy, "busy after stop")
    }
}
