import Foundation

/// Readings from a weewx-lcars station (current.json, or index.html on older deployments).
struct StationReading {
    var title = "STATION"
    var epoch: Double?
    var dataTime = ""
    var temp: Double?
    var hi: Double?
    var lo: Double?
    var humidity: String?
    var wind: Double?
    var windText = ""
    var windDir = ""
    var gust: String?
    var rain: String?
    var feels: Double?
    var lat: Double?
    var lon: Double?
    var amberGust: Double = 40
    var amberPop: Double = 80
}

struct HourForecast { let at: Date; let temp: Double; let code: Int; let pop: Double; let isDay: Bool }
struct DayForecast { let at: Date; let code: Int; let hi: Double; let lo: Double; let pop: Double; let rain: Double; let gust: Double }

struct Forecast {
    var hours: [HourForecast] = []
    var days: [DayForecast] = []
    var code: Int?
    var isDay = true
    var temp: Double?
    var feels: Double?
    var humidity: Double?
    var wind: Double?
    var windDir: Double?
    var gust: Double?
}

struct WxAlert: Equatable, Identifiable {
    var id: String = ""
    let event: String
    let severity: String
    var urgency: String = ""
    var certainty: String = ""
    var headline: String = ""
    var nwsHeadline: String = ""
    var description: String = ""
    var instruction: String = ""
    var areaDesc: String = ""
    var senderName: String = ""
    var sent: Date? = nil
    var effective: Date? = nil
    var onset: Date? = nil
    var expires: Date? = nil
    var ends: Date? = nil
    var eventCode: String = ""
    var awipsID: String = ""
}

/// One field of ATMOS's readout line, so its label can stay dim and its value bright.
struct WxReadout: Equatable {
    let label: String
    let value: String
}

enum Condition {
    case nominal
    case amber(String)
    case red(String)
}

enum Weather {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12
        c.httpAdditionalHeaders = ["User-Agent": "ready-room/1.0 (+https://github.com/kc9wwh/ready-room)"]
        return URLSession(configuration: c)
    }()

    static func get(_ urlString: String, accept: String? = nil) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        if let accept { req.setValue(accept, forHTTPHeaderField: "Accept") }
        guard let result = try? await session.data(for: req),
              let http = result.1 as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        return result.0
    }

    // MARK: Station

    static func fetchStation(base: String) async -> StationReading? {
        guard !base.isEmpty else { return nil }
        let stamp = Int(Date().timeIntervalSince1970)
        if let d = await get("\(base)/current.json?_=\(stamp)"), let root = parseJSON(d) as? [String: Any], root["primary"] != nil {
            return parseStationJSON(root)
        }
        if let d = await get("\(base)/index.html?_=\(stamp)"), let html = String(data: d, encoding: .utf8) {
            return parseStationHTML(html)
        }
        return nil
    }

    static func parseStationJSON(_ root: [String: Any]) -> StationReading {
        var r = StationReading()
        let st = dict(root["station"]), up = dict(root["updated"]), p = dict(root["primary"]), cfg = dict(root["config"])
        r.title = str(st["title"]) ?? r.title
        r.lat = num(st["lat"]) ?? num(dict(root["location"])["lat"])
        r.lon = num(st["lon"]) ?? num(dict(root["location"])["lon"])
        r.epoch = num(up["epoch"])
        r.dataTime = str(up["time"]) ?? ""
        let t = dict(p["outTemp"])
        r.temp = num(t["value"])
        r.hi = num(t["hiFormatted"])
        r.lo = num(t["loFormatted"])
        let h = dict(p["outHumidity"])
        r.humidity = str(h["formatted"])
        let w = dict(p["windSpeed"])
        r.wind = num(w["value"])
        r.windText = str(w["formatted"]) ?? ""
        r.windDir = str(w["dir"]) ?? ""
        r.gust = str(w["gustFormatted"])
        r.rain = str(dict(p["rain"])["formatted"])
        for s in arr(root["secondary"]).map({ dict($0) }) {
            let label = (str(s["label"]) ?? str(s["key"]) ?? "").lowercased()
            if label.contains("apparent") || label.contains("feels") { r.feels = num(s["formatted"]) ?? num(s["value"]); break }
        }
        r.amberGust = num(cfg["amberGust"]) ?? r.amberGust
        r.amberPop = num(cfg["amberPop"]) ?? r.amberPop
        return r
    }

    /// Mirrors parseIndexHtml() in weewx-lcars/widgets/plasma, trimmed to what the panel shows.
    static func parseStationHTML(_ html: String) -> StationReading? {
        var r = StationReading()
        let cfgText = firstMatch(#"<script[^>]*id=["']wx-config["'][^>]*>([\s\S]*?)</script>"#, in: html)
        let cfg = dict(parseJSON(cfgText?.data(using: .utf8)))
        r.lat = num(cfg["lat"])
        r.lon = num(cfg["lon"])
        r.epoch = num(cfg["dataTime"])
        r.amberGust = num(cfg["amberGust"]) ?? r.amberGust
        r.amberPop = num(cfg["amberPop"]) ?? r.amberPop
        if let t = firstMatch(#"<header[^>]*console-head[^>]*>[\s\S]*?<h1[^>]*>([\s\S]*?)</h1>"#, in: html) {
            r.title = stripTags(t)
        }
        let when = stripTags(firstMatch(#"<div[^>]*class=["'][^"']*\bwhen\b[^"']*["'][^>]*>([\s\S]*?)</div>"#, in: html) ?? "")
        r.dataTime = firstMatch(#"Data\s+(\d{1,2}:\d{2})"#, in: when) ?? ""

        struct Card { var scale: String; var v: Double?; var big: String; var unit: String; var spans: [String] }
        var cards: [Card] = []
        for m in allMatches(#"<article[^>]*class=["'][^"']*reading[^"']*["'][^>]*>([\s\S]*?)</article>"#, in: html) {
            let b = m[1]
            let gauge = firstMatch(#"(<div[^>]*class=["'][^"']*gauge[^"']*["'][^>]*>)"#, in: b) ?? ""
            let rangeBlock = firstMatch(#"<div[^>]*class=["'][^"']*range[^"']*["'][^>]*>([\s\S]*?)</div>"#, in: b) ?? ""
            let spans = allMatches(#"<span[^>]*>([\s\S]*?)</span>"#, in: rangeBlock).map { stripTags($0[1]) }
            let bigHTML = firstMatch(#"<div[^>]*class=["'][^"']*big[^"']*["'][^>]*>([\s\S]*?)</div>"#, in: b) ?? ""
            let bigParts = allMatches(#"([\s\S]*?)<small[^>]*>([\s\S]*?)</small>"#, in: bigHTML).first
            cards.append(Card(scale: htmlAttr(gauge, "data-scale"), v: num(htmlAttr(gauge, "data-v")),
                              big: stripTags(bigParts?[1] ?? bigHTML), unit: stripTags(bigParts?[2] ?? ""), spans: spans))
        }
        guard cards.count >= 4 else { return nil }
        func card(_ scale: String, _ fallback: Int) -> Card { cards.first { $0.scale == scale } ?? cards[fallback] }
        // "Lo 32.9 · 04:36" → 32.9
        func rangeValue(_ s: String?) -> String? {
            guard let s else { return nil }
            let cleaned = s.replacingOccurrences(of: #"^(Lo|Hi|Gust|Avg)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
            return cleaned.components(separatedBy: "·").first?.trimmingCharacters(in: .whitespaces)
        }
        let t = card("temp", 0), h = card("pct", 1), w = card("speed", 2), rn = card("rain", 3)
        r.temp = t.v ?? num(t.big)
        r.lo = num(rangeValue(t.spans.first))
        r.hi = num(rangeValue(t.spans.count > 1 ? t.spans[1] : nil))
        r.humidity = h.big
        r.wind = w.v ?? num(w.big)
        r.windText = w.big
        let wParts = w.unit.split(separator: " ").map(String.init)
        r.windDir = wParts.count > 1 ? wParts.last ?? "" : ""
        if r.windDir.lowercased().replacingOccurrences(of: "/", with: "") == "na" { r.windDir = "" }
        r.gust = rangeValue(w.spans.count > 1 ? w.spans[1] : nil)
        r.rain = rn.big

        for m in allMatches(#"<div[^>]*class=["'][^"']*\bsensor\b[^"']*["'][^>]*>([\s\S]*?)</div>"#, in: html) {
            let label = stripTags(firstMatch(#"<span[^>]*class=["'][^"']*\bbtn\b[^"']*["'][^>]*>([\s\S]*?)</span>"#, in: m[1]) ?? "").lowercased()
            if label.contains("apparent") || label.contains("feels") {
                let val = firstMatch(#"<span[^>]*class=["'][^"']*\bval\b[^"']*["'][^>]*>([\s\S]*?)<small"#, in: m[1]) ?? ""
                r.feels = num(stripTags(val))
                break
            }
        }
        return r
    }

    // MARK: Open-Meteo

    static func fetchForecast(lat: Double, lon: Double, cfg: AppConfig) async -> Forecast? {
        var u = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)"
        u += "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,wind_speed_10m,wind_direction_10m,wind_gusts_10m"
        u += "&hourly=temperature_2m,weather_code,precipitation_probability,is_day"
        u += "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,wind_gusts_10m_max"
        u += "&temperature_unit=\(cfg.tempUnit)&wind_speed_unit=\(cfg.windUnit)&precipitation_unit=\(cfg.precipUnit)&timezone=auto&forecast_days=10"
        guard let root = parseJSON(await get(u)) as? [String: Any] else { return nil }

        // Times come back in the location's own zone; utc_offset_seconds turns them into real instants.
        let offset = num(root["utc_offset_seconds"]) ?? 0
        let utc = DateFormatter()
        utc.locale = Locale(identifier: "en_US_POSIX")
        utc.timeZone = TimeZone(secondsFromGMT: 0)
        func at(_ s: Any?) -> Date? {
            guard let s = str(s) else { return nil }
            utc.dateFormat = s.count > 10 ? "yyyy-MM-dd'T'HH:mm" : "yyyy-MM-dd"
            return utc.date(from: s).map { $0.addingTimeInterval(-offset) }
        }

        var f = Forecast()
        let h = dict(root["hourly"])
        let ht = arr(h["time"]), htemp = arr(h["temperature_2m"]), hcode = arr(h["weather_code"]),
            hpop = arr(h["precipitation_probability"]), hday = arr(h["is_day"])
        for i in ht.indices {
            guard let d = at(ht[i]), i < htemp.count, let t = num(htemp[i]) else { continue }
            f.hours.append(HourForecast(at: d, temp: t, code: Int(num(i < hcode.count ? hcode[i] : nil) ?? 3),
                                        pop: num(i < hpop.count ? hpop[i] : nil) ?? 0,
                                        isDay: (num(i < hday.count ? hday[i] : nil) ?? 1) != 0))
        }
        let d = dict(root["daily"])
        let dt = arr(d["time"]), dcode = arr(d["weather_code"]), dhi = arr(d["temperature_2m_max"]), dlo = arr(d["temperature_2m_min"]),
            dpop = arr(d["precipitation_probability_max"]), dsum = arr(d["precipitation_sum"]), dgust = arr(d["wind_gusts_10m_max"])
        func v(_ a: [Any], _ i: Int) -> Double? { i < a.count ? num(a[i]) : nil }
        for i in dt.indices {
            guard let day = at(dt[i]) else { continue }
            f.days.append(DayForecast(at: day, code: Int(v(dcode, i) ?? 3), hi: v(dhi, i) ?? .nan, lo: v(dlo, i) ?? .nan,
                                      pop: v(dpop, i) ?? 0, rain: v(dsum, i) ?? 0, gust: v(dgust, i) ?? 0))
        }
        let c = dict(root["current"])
        f.code = num(c["weather_code"]).map { Int($0) }
        f.isDay = (num(c["is_day"]) ?? 1) != 0
        f.temp = num(c["temperature_2m"])
        f.feels = num(c["apparent_temperature"])
        f.humidity = num(c["relative_humidity_2m"])
        f.wind = num(c["wind_speed_10m"])
        f.windDir = num(c["wind_direction_10m"])
        f.gust = num(c["wind_gusts_10m"])
        return f
    }

    // MARK: NWS alerts (US only; empty elsewhere)

    static func fetchAlerts(lat: Double, lon: Double) async -> [WxAlert] {
        let u = String(format: "https://api.weather.gov/alerts/active?point=%.4f,%.4f", lat, lon)
        return parseAlerts(await get(u, accept: "application/geo+json"))
    }

    static func parseAlerts(_ data: Data?) -> [WxAlert] {
        guard let root = parseJSON(data) as? [String: Any] else { return [] }
        func clean(_ v: Any?) -> String {
            (str(v) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func firstToken(_ v: Any?) -> String {
            arr(v).compactMap { str($0)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""
        }
        let parsed = arr(root["features"]).enumerated().map { idx, raw -> WxAlert in
            let f = dict(raw)
            let p = dict(f["properties"])
            let event = clean(p["event"]).isEmpty ? "WEATHER ALERT" : clean(p["event"])
            let severity = clean(p["severity"]).isEmpty ? "Unknown" : clean(p["severity"])
            let headline = clean(p["headline"])
            let sentRaw = clean(p["sent"])
            let rawID = clean(p["id"])
            let featureID = clean(f["id"])
            let fallback = "\(event)|\(sentRaw)|\(headline)|\(idx)"
            let id = !rawID.isEmpty ? rawID : (!featureID.isEmpty ? featureID : fallback)
            let params = dict(p["parameters"])
            let codes = dict(p["eventCode"])
            let same = firstToken(codes["SAME"])
            let nwsCode = firstToken(codes["NationalWeatherService"])
            return WxAlert(
                id: id,
                event: event,
                severity: severity,
                urgency: clean(p["urgency"]),
                certainty: clean(p["certainty"]),
                headline: headline,
                nwsHeadline: firstToken(params["NWSheadline"]),
                description: clean(p["description"]),
                instruction: clean(p["instruction"]),
                areaDesc: clean(p["areaDesc"]),
                senderName: clean(p["senderName"]),
                sent: iso8601(str(p["sent"])),
                effective: iso8601(str(p["effective"])),
                onset: iso8601(str(p["onset"])),
                expires: iso8601(str(p["expires"])),
                ends: iso8601(str(p["ends"])),
                eventCode: same.isEmpty ? nwsCode : same,
                awipsID: firstToken(params["AWIPSidentifier"])
            )
        }
        return sortedAlerts(parsed)
    }

    static func severityRank(_ severity: String) -> Int {
        switch severity.lowercased() {
        case "extreme": return 3
        case "severe": return 2
        case "moderate": return 1
        default: return 0
        }
    }

    static func sortedAlerts(_ alerts: [WxAlert]) -> [WxAlert] {
        alerts.sorted { severityRank($0.severity) > severityRank($1.severity) }
    }

    // MARK: ATMOS readout

    /// A rough width for the readout text: Antonio's uppercase average is a little over half an em.
    static let readoutCharWidth: CGFloat = 0.58

    static func readoutWidth(_ parts: [WxReadout], fontSize: CGFloat) -> CGFloat {
        let text = parts.map { "\($0.label) \($0.value)" }.joined(separator: "  ·  ")
        return CGFloat(text.count) * fontSize * readoutCharWidth
    }

    /// The readout line, shortened until it fits `width`: FEELS goes first, then CALM (a calm wind
    /// needs no word), then the gust, then RAIN, and WIND last.
    static func readout(humidity: String, wind: String, gust: String?, rain: String?, feels: String?,
                        width: CGFloat, fontSize: CGFloat = 11) -> [WxReadout] {
        var feels = feels
        var wind = wind
        var gust = gust
        var rain = rain

        func parts() -> [WxReadout] {
            var out = [WxReadout(label: "HUM", value: humidity)]
            if !wind.isEmpty {
                out.append(WxReadout(label: "WIND", value: wind + (gust.map { " G\($0)" } ?? "")))
            }
            if let rain { out.append(WxReadout(label: "RAIN", value: rain)) }
            if let feels { out.append(WxReadout(label: "FEELS", value: feels)) }
            return out
        }

        while readoutWidth(parts(), fontSize: fontSize) > width {
            if feels != nil { feels = nil }
            else if wind == "CALM" { wind = "0" }
            else if gust != nil { gust = nil }
            else if rain != nil { rain = nil }
            else if !wind.isEmpty { wind = "" }
            else { break }
        }
        return parts()
    }

    static func condition(station: StationReading?, forecast: Forecast?, alerts: [WxAlert]) -> Condition {
        let sorted = sortedAlerts(alerts)
        if let top = sorted.first {
            let more = sorted.count > 1 ? " (+\(sorted.count - 1))" : ""
            return severityRank(top.severity) >= 2 ? .red("RED ALERT • \(top.event.uppercased())\(more)")
                                                   : .amber("CONDITION AMBER • \(top.event.uppercased())\(more)")
        }
        if let today = forecast?.days.first {
            var why: [String] = []
            if today.pop >= (station?.amberPop ?? 80) { why.append("PRECIP \(Int(today.pop))%") }
            if today.gust >= (station?.amberGust ?? 40) { why.append("GUSTS \(Int(today.gust))") }
            if !why.isEmpty { return .amber("CONDITION AMBER • " + why.joined(separator: " • ")) }
        }
        return .nominal
    }

    static let wmo: [Int: String] = [
        0: "Clear", 1: "Mainly clear", 2: "Partly cloudy", 3: "Overcast", 45: "Fog", 48: "Rime fog",
        51: "Light drizzle", 53: "Drizzle", 55: "Heavy drizzle", 56: "Freezing drizzle", 57: "Freezing drizzle",
        61: "Light rain", 63: "Rain", 65: "Heavy rain", 66: "Freezing rain", 67: "Freezing rain",
        71: "Light snow", 73: "Snow", 75: "Heavy snow", 77: "Snow grains", 80: "Showers", 81: "Showers", 82: "Violent showers",
        85: "Snow showers", 86: "Heavy snow showers", 95: "Thunderstorm", 96: "Storm · hail", 99: "Storm · hail",
    ]

    /// SF Symbol for a WMO weather code.
    static func symbol(_ code: Int?, day: Bool = true) -> String {
        guard let c = code else { return "cloud" }
        switch c {
        case 0, 1: return day ? "sun.max" : "moon"
        case 2: return day ? "cloud.sun" : "cloud.moon"
        case 3: return "cloud"
        case 45, 48: return "cloud.fog"
        case 71...77, 85, 86: return "cloud.snow"
        case 95...99: return "cloud.bolt"
        default: return "cloud.rain"
        }
    }
}
