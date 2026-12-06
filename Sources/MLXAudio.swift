import Foundation

// VoiceMode's mlx-audio service on this Mac: OpenAI-style speech to text and text to speech. Local only;
// the audio never leaves the machine.

enum MLXAudioError: Error, Equatable {
    /// Nothing listening at `dax.mlxAudioURL`.
    case offline
    case timedOut
    case http(Int)
    case badReply
    /// No default.wav or transcript in the voice folder.
    case noVoice(String)
}

@MainActor
final class MLXAudio: CommsSpeech {
    var config: DaxConfig
    private let session: URLSession

    init(config: DaxConfig, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    func transcribe(_ wav: Data) async throws -> String {
        var req = Self.transcriptionRequest(wav: wav, config: config)
        req.timeoutInterval = 60
        return try Self.transcript(from: try await send(req))
    }

    func speak(_ text: String) async throws -> Data {
        guard let voice = VoiceProfile.load(directory: URL(fileURLWithPath: config.voice, isDirectory: true)) else {
            throw MLXAudioError.noVoice(config.voice)
        }
        return try await speak(text, voice: voice)
    }

    func speak(_ text: String, voice: VoiceProfile) async throws -> Data {
        var req = try Self.speechRequest(text: text, config: config, voice: voice)
        req.timeoutInterval = 120
        let data = try await send(req)
        guard WAV.decode(data) != nil else { throw MLXAudioError.badReply }
        return data
    }

    /// The models mlx-audio has loaded, or nil if it doesn't answer (SpeechWarmup).
    func loadedModels() async -> Set<String>? {
        guard let data = try? await send(SpeechWarmup.listRequest(config: config)) else { return nil }
        return SpeechWarmup.loadedModels(from: data) ?? []
    }

    /// Loads a model ahead of the first turn; false if mlx-audio couldn't.
    func preload(_ model: String) async -> Bool {
        (try? await send(SpeechWarmup.preloadRequest(model: model, config: config))) != nil
    }

    private func send(_ req: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch let e as URLError {
            switch e.code {
            case .timedOut: throw MLXAudioError.timedOut
            case .cancelled: throw CancellationError()
            default: throw MLXAudioError.offline
            }
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw MLXAudioError.http(code) }
        return data
    }

    // MARK: Requests (pure, tested)

    /// `POST /audio/transcriptions`, multipart. mlx-audio answers ndjson unless asked for json.
    nonisolated static func transcriptionRequest(wav: Data, config: DaxConfig, boundary: String = "ReadyRoom-\(UUID().uuidString)") -> URLRequest {
        var req = URLRequest(url: url(config, "/audio/transcriptions"))
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        func field(_ name: String, _ value: String) {
            body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8)
        }
        field("model", config.sttModel)
        field("response_format", "json")
        body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"comms.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
        body += wav
        body += Data("\r\n--\(boundary)--\r\n".utf8)
        req.httpBody = body
        return req
    }

    /// `POST /audio/speech`, JSON, cloning her voice from the profile's clip.
    nonisolated static func speechRequest(text: String, config: DaxConfig, voice: VoiceProfile) throws -> URLRequest {
        var req = URLRequest(url: url(config, "/audio/speech"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": config.ttsModel,
            "input": text,
            "ref_audio": voice.refAudio,
            "ref_text": voice.refText,
            "response_format": "wav",
        ])
        return req
    }

    /// `{"text": "..."}`, trimmed.
    nonisolated static func transcript(from data: Data) throws -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = obj["text"] as? String else {
            throw MLXAudioError.badReply
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func url(_ config: DaxConfig, _ path: String) -> URL {
        URL(string: config.mlxAudioURL + path) ?? URL(string: DaxConfig().mlxAudioURL + path)!
    }
}
