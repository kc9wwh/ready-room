import Foundation

/// Her voice for one turn. Chunks are synthesized one at a time, in the order she said them, and each piece of
/// audio is queued to play as it's made, so the next is made while the one before plays. One request at a time
/// keeps ahead of playback (Qwen3-TTS runs about 2x realtime) without two requests sharing the GPU.
@MainActor
final class CommsVoice {
    /// true when her audio starts playing, false once everything queued so far has played (more may still be
    /// on its way).
    var onPlaying: ((Bool) -> Void)?
    private(set) var isPlaying = false
    /// The first synthesis error. Nothing more is said after it; the turn reports it at its end.
    private(set) var error: Error?

    private let speech: CommsSpeech
    private let player: CommsPlayer
    private var queue: [String] = []
    private var worker: Task<Void, Never>?
    /// Bumped by hush() and stop(), so a chunk that was being made when she was cut off is dropped.
    private var generation = 0
    private var stopped = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(speech: CommsSpeech, player: CommsPlayer) {
        self.speech = speech
        self.player = player
    }

    /// Something is still being made or played.
    var isBusy: Bool { worker != nil || isPlaying }

    func say(_ chunk: String) {
        guard !stopped, error == nil, !chunk.isEmpty else { return }
        queue.append(chunk)
        guard worker == nil else { return }
        let gen = generation
        worker = Task { [weak self] in await self?.work(gen) }
    }

    /// Returns once everything said so far has been made and played, or she was stopped.
    func drain() async {
        guard isBusy else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Stops her voice and drops what's queued; later chunks are still spoken (mute, then unmute).
    func hush() {
        generation += 1
        worker?.cancel()
        worker = nil
        queue = []
        player.stop()
        playing(false)
        wakeIfIdle()
    }

    /// Stops her voice for good: the turn is over.
    func stop() {
        stopped = true
        hush()
    }

    private func work(_ gen: Int) async {
        while gen == generation, error == nil, !queue.isEmpty {
            let chunk = queue.removeFirst()
            var failure: Error?
            do {
                try await speech.speak(chunk) { [weak self] audio in
                    guard let self, gen == self.generation else { return }
                    try self.player.enqueue(audio)
                    self.playing(true)
                }
            } catch {
                failure = error
            }
            guard gen == generation else { return }
            if let failure {
                error = failure
                queue = []
            }
            // After an error too: what was queued before it still plays out.
            if isPlaying { player.finish { [weak self] in self?.ranOut(gen) } }
        }
        // A newer worker owns the queue after a hush.
        guard gen == generation else { return }
        worker = nil
        wakeIfIdle()
    }

    private func ranOut(_ gen: Int) {
        guard gen == generation else { return }
        playing(false)
        wakeIfIdle()
    }

    private func playing(_ on: Bool) {
        guard on != isPlaying else { return }
        isPlaying = on
        onPlaying?(on)
    }

    private func wakeIfIdle() {
        guard !isBusy, !waiters.isEmpty else { return }
        let w = waiters
        waiters = []
        w.forEach { $0.resume() }
    }
}
