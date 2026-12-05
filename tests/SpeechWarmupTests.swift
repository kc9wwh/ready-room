import Foundation

let speechWarmupTests: [(String, () throws -> Void)] = [
    ("testPreloadRequest", testPreloadRequest),
    ("testLoadedModelsParsing", testLoadedModelsParsing),
    ("testWarmupAtLaunch", testWarmupAtLaunch),
    ("testWarmupOfflineThenBack", testWarmupOfflineThenBack),
    ("testWarmupAfterRestart", testWarmupAfterRestart),
    ("testWarmupFailedLoadWaitsForWake", testWarmupFailedLoadWaitsForWake),
    ("testWarmupPreloadOff", testWarmupPreloadOff),
    ("testWarmupWantedModels", testWarmupWantedModels),
]

private let stt = "mlx-community/parakeet-tdt-0.6b-v3"
private let tts = "mlx-community/Qwen3-TTS-12Hz-1.7B-Base-4bit"

func testPreloadRequest() {
    let req = SpeechWarmup.preloadRequest(model: stt, config: DaxConfig())
    check(req.httpMethod == "POST", "method \(String(describing: req.httpMethod))")
    check(req.url?.absoluteString == "http://127.0.0.1:8890/v1/models?model_name=mlx-community/parakeet-tdt-0.6b-v3",
          "url \(String(describing: req.url))")
    let items = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems
    check(items == [URLQueryItem(name: "model_name", value: stt)], "query \(String(describing: items))")
    // A model load can mean a download: give it time.
    check(req.timeoutInterval >= 300, "timeout \(req.timeoutInterval)")

    // A "+" would read as a space on the server.
    let plus = SpeechWarmup.preloadRequest(model: "me/model+v2", config: DaxConfig())
    check(plus.url?.absoluteString.hasSuffix("model_name=me/model%2Bv2") == true, "plus \(String(describing: plus.url))")

    let list = SpeechWarmup.listRequest(config: DaxConfig())
    check(list.httpMethod == "GET" && list.url?.absoluteString == "http://127.0.0.1:8890/v1/models", "list \(String(describing: list.url))")
}

func testLoadedModelsParsing() {
    let body = Data("""
        {"object":"list","data":[{"id":"\(tts)","object":"model","created":1796485412,"owned_by":"system"},
        {"id":"\(stt)","object":"model","created":1796485412,"owned_by":"system"}]}
        """.utf8)
    check(SpeechWarmup.loadedModels(from: body) == [stt, tts], "loaded \(String(describing: SpeechWarmup.loadedModels(from: body)))")
    check(SpeechWarmup.loadedModels(from: Data(#"{"object":"list","data":[]}"#.utf8)) == [], "empty list")
    check(SpeechWarmup.loadedModels(from: Data("not json".utf8)) == nil, "garbage")
    check(SpeechWarmup.loadedModels(from: Data(#"{"detail":"Not Found"}"#.utf8)) == nil, "no data key")
}

func testWarmupAtLaunch() {
    var w = SpeechServerWatch()
    check(w.isUp == nil, "known before looking")
    let s = w.saw([], wanted: [stt, tts], preload: true)
    check(s == .init(load: [stt, tts], offline: false, next: SpeechServerWatch.upInterval), "cold start \(s)")
    w.loaded(stt, ok: true)
    w.loaded(tts, ok: true)
    // Both loaded now: nothing to do.
    let warm = w.saw([stt, tts], wanted: [stt, tts], preload: true)
    check(warm == .init(load: [], offline: false, next: SpeechServerWatch.upInterval), "warm \(warm)")
    check(w.isUp == true, "up")
}

func testWarmupOfflineThenBack() {
    var w = SpeechServerWatch()
    let down = w.saw(nil, wanted: [stt, tts], preload: true)
    check(down == .init(load: [], offline: true, next: SpeechServerWatch.downInterval), "down \(down)")
    check(w.isUp == false, "not marked down")
    check(SpeechServerWatch.downInterval < SpeechServerWatch.upInterval, "looks more often while down")
    let still = w.saw(nil, wanted: [stt, tts], preload: true)
    check(still.offline && still.next == SpeechServerWatch.downInterval, "still down \(still)")
    // Back, with one model loaded by someone else (VoiceMode itself, say).
    let back = w.saw([stt], wanted: [stt, tts], preload: true)
    check(back == .init(load: [tts], offline: false, next: SpeechServerWatch.upInterval), "back \(back)")
}

func testWarmupAfterRestart() {
    var w = SpeechServerWatch()
    _ = w.saw([stt, tts], wanted: [stt, tts], preload: true)
    // Restarted between two looks: up both times, but the models are gone.
    let s = w.saw([], wanted: [stt, tts], preload: true)
    check(s.load == [stt, tts] && !s.offline, "restart \(s)")
}

func testWarmupFailedLoadWaitsForWake() {
    var w = SpeechServerWatch()
    _ = w.saw([], wanted: [stt, "typo/model"], preload: true)
    w.loaded(stt, ok: true)
    w.loaded("typo/model", ok: false)
    let s = w.saw([stt], wanted: [stt, "typo/model"], preload: true)
    check(s.load.isEmpty, "retried a model that failed to load: \(s)")
    w.woke()
    check(w.saw([stt], wanted: [stt, "typo/model"], preload: true).load == ["typo/model"], "not retried after wake")
    w.loaded("typo/model", ok: false)
    // Down and back also clears it.
    _ = w.saw(nil, wanted: [stt, "typo/model"], preload: true)
    check(w.saw([stt], wanted: [stt, "typo/model"], preload: true).load == ["typo/model"], "not retried after coming back")
}

func testWarmupPreloadOff() {
    var w = SpeechServerWatch()
    let s = w.saw([], wanted: [stt, tts], preload: false)
    check(s == .init(load: [], offline: false, next: SpeechServerWatch.upInterval), "loaded with preload off: \(s)")
    // The offline note still works.
    check(w.saw(nil, wanted: [stt, tts], preload: false).offline, "offline not noted with preload off")
}

func testWarmupWantedModels() {
    var cfg = DaxConfig()
    check(SpeechWarmup.wanted(cfg) == [stt, tts], "wanted \(SpeechWarmup.wanted(cfg))")
    cfg.ttsModel = stt
    check(SpeechWarmup.wanted(cfg) == [stt], "duplicate kept")
    check(DaxConfig().preload, "preload on by default")
    check(!DaxConfig(json: ["preload": false]).preload, "preload: false not read")
}
