import AVFoundation
import Combine
import Foundation

/// Playback state for the weather bulletin announcement.
enum WeatherAudioState: Equatable {
    case idle
    case tone(String)
    case speaking(String)
    case paused(String)

    var alertID: String? {
        switch self {
        case .idle: return nil
        case .tone(let id), .speaking(let id), .paused(let id): return id
        }
    }

    var isActive: Bool { self != .idle }
}

/// Plays a spoken NOAA-style weather bulletin using macOS `AVSpeechSynthesizer` with an optional
/// 1050 Hz attention tone lead-in generated via `AVAudioEngine`.
@MainActor
final class WeatherAudioPlayer: ObservableObject {
    @Published private(set) var state: WeatherAudioState = .idle
    @Published var toneEnabled = true
    var voicePreference = ""
    var onAudioFocus: ((Bool) -> Void)?
    var onWillStart: (() -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private let delegateBridge = SpeechDelegateBridge()
    private var toneEngine: AVAudioEngine?
    private var toneNode: AVAudioPlayerNode?
    private var generation = 0
    private var currentUtteranceID: ObjectIdentifier?
    private var hasFocus = false

    init() {
        synthesizer.delegate = delegateBridge
        delegateBridge.onEnd = { [weak self] utteranceID in
            self?.speechEnded(utteranceID: utteranceID)
        }
    }

    func play(alert: WxAlert) {
        let script = WeatherBulletin.speechScript(for: alert)
        guard !script.isEmpty else { return }

        stop()
        let gen = generation
        onWillStart?()
        acquireFocus()

        if toneEnabled, startTone(generation: gen, onDone: { [weak self] in
            self?.toneFinished(script: script, alertID: alert.id, generation: gen)
        }) {
            state = .tone(alert.id)
        } else {
            speakScript(script, alertID: alert.id, generation: gen)
        }
    }

    func togglePause() {
        switch state {
        case .speaking(let id):
            synthesizer.pauseSpeaking(at: .word)
            state = .paused(id)
            releaseFocus()
        case .paused(let id):
            onWillStart?()
            acquireFocus()
            state = .speaking(id)
            synthesizer.continueSpeaking()
        case .idle, .tone:
            break
        }
    }

    func stop() {
        generation += 1
        currentUtteranceID = nil
        teardownTone()
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        state = .idle
        releaseFocus()
    }

    // MARK: Tone & speech sequencing

    private func startTone(generation gen: Int, onDone: @escaping @MainActor () -> Void) -> Bool {
        let samples = WeatherTone.samples()
        let sampleRate: Double = 44_100
        guard !samples.isEmpty,
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else {
            return false
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        if let channel = buffer.floatChannelData?[0] {
            samples.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    channel.update(from: base, count: samples.count)
                }
            }
        }

        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)

        do {
            engine.prepare()
            try engine.start()
        } catch {
            engine.stop()
            return false
        }

        toneEngine = engine
        toneNode = node
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    onDone()
                }
            }
        }
        node.play()
        // If the engine somehow stopped immediately before scheduling, generation guards will ignore stale callbacks.
        return self.generation == gen
    }

    private func toneFinished(script: String, alertID: String, generation gen: Int) {
        guard self.generation == gen else { return }
        teardownTone()
        speakScript(script, alertID: alertID, generation: gen)
    }

    private func speakScript(_ script: String, alertID: String, generation gen: Int) {
        guard self.generation == gen else { return }
        let utterance = AVSpeechUtterance(string: script)
        utterance.voice = preferredVoice()
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.96
        utterance.postUtteranceDelay = 0.08
        currentUtteranceID = ObjectIdentifier(utterance)
        state = .speaking(alertID)
        synthesizer.speak(utterance)
    }

    private func speechEnded(utteranceID: ObjectIdentifier) {
        guard currentUtteranceID == utteranceID else { return }
        currentUtteranceID = nil
        state = .idle
        releaseFocus()
    }

    private func teardownTone() {
        toneNode?.stop()
        toneEngine?.stop()
        toneNode = nil
        toneEngine = nil
    }

    private func preferredVoice() -> AVSpeechSynthesisVoice? {
        let pref = voicePreference.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pref.isEmpty {
            let matches = AVSpeechSynthesisVoice.speechVoices().filter { voice in
                voice.identifier.caseInsensitiveCompare(pref) == .orderedSame
                    || voice.name.caseInsensitiveCompare(pref) == .orderedSame
            }
            if let best = matches.sorted(by: { $0.quality.rawValue > $1.quality.rawValue }).first {
                return best
            }
        }
        return AVSpeechSynthesisVoice(language: "en-US")
    }

    private func acquireFocus() {
        guard !hasFocus else { return }
        hasFocus = true
        onAudioFocus?(true)
    }

    private func releaseFocus() {
        guard hasFocus else { return }
        hasFocus = false
        onAudioFocus?(false)
    }
}

private final class SpeechDelegateBridge: NSObject, AVSpeechSynthesizerDelegate {
    var onEnd: (@MainActor (ObjectIdentifier) -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onEnd?(id) }
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onEnd?(id) }
        }
    }
}
