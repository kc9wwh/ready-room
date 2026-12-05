import Foundation

// Keeps her speech models loaded in mlx-audio, so the first turn after a reboot, or after mlx-audio restarts,
// doesn't wait on a cold model load. `GET /models` lists the models mlx-audio has loaded; `POST
// /models?model_name=…` loads one. The rules are here; CommsController runs the timer and the requests.

enum SpeechWarmup {
    /// A model load may mean a download first.
    static let loadTimeout: TimeInterval = 600

    /// The speech-to-text model, then her voice's model, once each.
    static func wanted(_ config: DaxConfig) -> [String] {
        var out: [String] = []
        for m in [config.sttModel, config.ttsModel] where !m.isEmpty && !out.contains(m) { out.append(m) }
        return out
    }

    /// `GET {mlxAudioURL}/models`.
    static func listRequest(config: DaxConfig) -> URLRequest {
        var req = URLRequest(url: url(config, query: nil))
        req.httpMethod = "GET"
        req.timeoutInterval = 3
        return req
    }

    /// `POST {mlxAudioURL}/models?model_name=<id>`.
    static func preloadRequest(model: String, config: DaxConfig) -> URLRequest {
        var req = URLRequest(url: url(config, query: model))
        req.httpMethod = "POST"
        req.timeoutInterval = loadTimeout
        return req
    }

    /// The ids in `{"object":"list","data":[{"id":…}]}`; nil for anything else.
    static func loadedModels(from data: Data) -> Set<String>? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["data"] as? [[String: Any]] else { return nil }
        return Set(list.compactMap { $0["id"] as? String })
    }

    private static func url(_ config: DaxConfig, query model: String?) -> URL {
        let base = URL(string: config.mlxAudioURL + "/models") ?? URL(string: DaxConfig().mlxAudioURL + "/models")!
        guard let model, var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return base }
        parts.queryItems = [URLQueryItem(name: "model_name", value: model)]
        // URLComponents leaves "+" alone, and a server reads it as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url ?? base
    }
}

/// When to look at mlx-audio again, which models to load, and whether the panel should say it's offline.
/// Each look at `GET /models` goes through `saw`; each load's outcome through `loaded`.
struct SpeechServerWatch {
    /// How soon to look again while mlx-audio is down, so the panel notices it coming back.
    static let downInterval: TimeInterval = 20
    /// How soon while it's up, so a restart that dropped the models is noticed before the next turn.
    static let upInterval: TimeInterval = 120

    struct Step: Equatable {
        /// Models to load, in order.
        var load: [String]
        /// MLX-AUDIO OFFLINE should show; false means clear it if it's showing.
        var offline: Bool
        /// Seconds until the next look.
        var next: TimeInterval
    }

    /// nil until the first look.
    private(set) var isUp: Bool?
    /// Models that failed to load, left alone until mlx-audio comes back or the Mac wakes.
    private var failed: Set<String> = []

    /// One look: the loaded models, or nil if mlx-audio didn't answer.
    mutating func saw(_ loaded: Set<String>?, wanted: [String], preload: Bool) -> Step {
        guard let loaded else {
            isUp = false
            failed = []
            return Step(load: [], offline: true, next: Self.downInterval)
        }
        isUp = true
        let load = preload ? wanted.filter { !loaded.contains($0) && !failed.contains($0) } : []
        return Step(load: load, offline: false, next: Self.upInterval)
    }

    mutating func loaded(_ model: String, ok: Bool) {
        if ok { failed.remove(model) } else { failed.insert(model) }
    }

    /// The Mac woke: models that failed get another try.
    mutating func woke() {
        failed = []
    }
}
