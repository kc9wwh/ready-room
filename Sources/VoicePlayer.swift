import AVFoundation

// Plays her reply: WAV chunks from mlx-audio scheduled in order on one player node, at one rate. A tap on
// the main mixer feeds the same SpectrumAnalyzer the AUDIO section uses, so the COMMS panel's bars move
// with her voice. The engine runs only while there's something to play.

@MainActor
final class VoicePlayer: CommsPlayer {
    private let spectrum: SpectrumMonitor
    private var engine: AVAudioEngine?
    private var node: AVAudioPlayerNode?
    private var format: AVAudioFormat?
    private var pending = 0
    private var whenDone: (() -> Void)?
    /// Bumped by stop(), so callbacks from buffers that were cut off (and spectrum frames still on their
    /// way) are ignored.
    private var generation = 0

    init(spectrum: SpectrumMonitor) {
        self.spectrum = spectrum
    }

    func enqueue(_ wav: Data) throws {
        guard let pcm = WAV.decode(wav), let chunk = AudioResample.buffer(pcm.samples, rate: pcm.sampleRate) else {
            throw MLXAudioError.badReply
        }
        if engine == nil { try startEngine(rate: pcm.sampleRate) }
        // The engine keeps the reply's first rate; a later chunk at another is converted, not restarted on.
        guard let node, let format, let buffer = AudioResample.convert(chunk, to: format) else { throw MLXAudioError.badReply }
        pending += 1
        let gen = generation
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async { self?.played(gen) }
        }
        if !node.isPlaying { node.play() }
    }

    func finish(_ done: @escaping () -> Void) {
        whenDone = done
        if pending == 0 { drainThenFinish() }
    }

    func stop() {
        generation += 1
        node?.stop()
        pending = 0
        teardown(settle: true)
        let done = whenDone
        whenDone = nil
        done?()
    }

    private func played(_ gen: Int) {
        guard gen == generation else { return }
        pending = max(0, pending - 1)
        if pending == 0 && whenDone != nil { drainThenFinish() }
    }

    /// The Mac has rendered the last buffer, but the speaker may still be playing it: an AirPlay speaker
    /// buffers about two seconds. The engine keeps running that long before letting go, so her last words
    /// aren't cut off and ducked media doesn't come back up over them.
    private func drainThenFinish() {
        let gen = generation
        let wait = engine == nil ? 0 : OutputLatency.current() + OutputLatency.margin
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, gen == self.generation, self.pending == 0, let done = self.whenDone else { return }
            self.whenDone = nil
            self.teardown(settle: true)
            done()
        }
    }

    private func startEngine(rate: Double) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { throw MLXAudioError.badReply }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        let mixer = engine.mainMixerNode
        let tapFormat = mixer.outputFormat(forBus: 0)
        if let analyzer = SpectrumAnalyzer() {
            let spectrum = self.spectrum
            let rate = tapFormat.sampleRate
            // The bars move when the speaker plays the sound, not when the Mac renders it (two seconds apart
            // on AirPlay). Frames still on their way when she's stopped are dropped.
            let delay = OutputLatency.current()
            let gen = generation
            mixer.installTap(onBus: 0, bufferSize: 1024, format: tapFormat) { [weak self] buffer, _ in
                guard let ch = buffer.floatChannelData, buffer.frameLength > 0 else { return }
                let samples = UnsafeBufferPointer(start: ch[0], count: Int(buffer.frameLength))
                guard let frame = analyzer.feed(samples, rate: rate) else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    MainActor.assumeIsolated {
                        guard self?.generation == gen else { return }
                        spectrum.show(frame)
                    }
                }
            }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
        self.node = node
        self.format = format
    }

    private func teardown(settle: Bool) {
        engine?.mainMixerNode.removeTap(onBus: 0)
        node?.stop()
        engine?.stop()
        engine = nil
        node = nil
        format = nil
        if settle { spectrum.settleToSilence() }
    }
}
