import AVFoundation

// Plays her reply: WAV chunks from mlx-audio scheduled in order on one player node. A tap on the main mixer
// feeds the same SpectrumAnalyzer the AUDIO section uses, so the COMMS panel's bars move with her voice.
// The engine runs only while there's something to play.

@MainActor
final class VoicePlayer: CommsPlayer {
    private let spectrum: SpectrumMonitor
    private var engine: AVAudioEngine?
    private var node: AVAudioPlayerNode?
    private var format: AVAudioFormat?
    private var pending = 0
    private var whenDone: (() -> Void)?
    /// Bumped by stop(), so callbacks from buffers that were cut off are ignored.
    private var generation = 0

    init(spectrum: SpectrumMonitor) {
        self.spectrum = spectrum
    }

    func enqueue(_ wav: Data) throws {
        guard let pcm = WAV.decode(wav), !pcm.samples.isEmpty else { throw MLXAudioError.badReply }
        if engine == nil || format?.sampleRate != pcm.sampleRate {
            teardown(settle: false)
            try startEngine(rate: pcm.sampleRate)
        }
        guard let node, let format, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.samples.count)),
              let channel = buffer.floatChannelData?[0] else { throw MLXAudioError.badReply }
        pcm.samples.withUnsafeBufferPointer { src in
            channel.update(from: src.baseAddress!, count: src.count)
        }
        buffer.frameLength = AVAudioFrameCount(pcm.samples.count)
        pending += 1
        let gen = generation
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async { self?.played(gen) }
        }
        if !node.isPlaying { node.play() }
    }

    func finish(_ done: @escaping () -> Void) {
        if pending == 0 {
            teardown(settle: true)
            done()
        } else {
            whenDone = done
        }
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
        guard pending == 0, let done = whenDone else { return }
        whenDone = nil
        teardown(settle: true)
        done()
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
            mixer.installTap(onBus: 0, bufferSize: 1024, format: tapFormat) { buffer, _ in
                guard let ch = buffer.floatChannelData, buffer.frameLength > 0 else { return }
                let samples = UnsafeBufferPointer(start: ch[0], count: Int(buffer.frameLength))
                guard let frame = analyzer.feed(samples, rate: rate) else { return }
                DispatchQueue.main.async { spectrum.show(frame) }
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
