import Foundation

let weatherTests: [(String, () throws -> Void)] = [
    ("testAtmosReadoutFitsTheColumn", testAtmosReadoutFitsTheColumn),
    ("testParseNWSAlerts", testParseNWSAlerts),
    ("testBulletinReflowAndBlocks", testBulletinReflowAndBlocks),
    ("testBulletinSpeechScript", testBulletinSpeechScript),
    ("testWeatherToneSamples", testWeatherToneSamples),
    ("testAtmosAudioConfigDefaultsAndLoading", testAtmosAudioConfigDefaultsAndLoading),
]

func testAtmosReadoutFitsTheColumn() {
    // A full line is too wide for the column, so FEELS goes before anything can truncate.
    let full = Weather.readout(humidity: "86%", wind: "8 NW", gust: "12", rain: "0.00", feels: "84°", width: 256)
    check(!full.contains { $0.label == "FEELS" }, "drops FEELS first: \(full)")
    check(Weather.readoutWidth(full, fontSize: 11) <= 256, "fits")

    // A calm wind gives up the word CALM before it gives up the gust.
    let calm = Weather.readout(humidity: "86%", wind: "CALM", gust: "9", rain: "0.00", feels: nil, width: 190)
    check(calm.first { $0.label == "WIND" }?.value == "0", "drops CALM when tight: \(calm)")

    // Narrower still: RAIN and then WIND go, but humidity stays.
    let narrow = Weather.readout(humidity: "86%", wind: "8 NW", gust: nil, rain: "0.00", feels: nil, width: 100)
    check(narrow.map(\.label) == ["HUM"], "keeps humidity when nothing else fits: \(narrow)")
}

func testParseNWSAlerts() throws {
    let json = """
    {
      "features": [
        {
          "id": "https://api.weather.gov/alerts/sws-1",
          "properties": {
            "id": "urn:oid:2.49.0.1.840.sws.1",
            "event": "Special Weather Statement",
            "severity": "Moderate",
            "urgency": "Expected",
            "certainty": "Observed",
            "headline": "Special Weather Statement issued December 12 at 3:10PM CST",
            "description": "Snow continues\\ninto this evening.",
            "instruction": "Use extra caution.",
            "areaDesc": "Hennepin; Ramsey",
            "senderName": "NWS Twin Cities/Chanhassen MN",
            "sent": "2026-12-12T15:10:00-06:00",
            "effective": "2026-12-12T15:10:00-06:00",
            "onset": "2026-12-12T15:10:00-06:00",
            "expires": "2026-12-12T18:15:00-06:00",
            "ends": null,
            "parameters": {
              "NWSheadline": ["A BAND OF SNOW CONTINUES..."],
              "AWIPSidentifier": ["SPSMPX"]
            },
            "eventCode": {
              "SAME": ["SPS"],
              "NationalWeatherService": ["SPS"]
            }
          }
        },
        {
          "properties": {
            "event": "Tornado Warning",
            "severity": "Extreme",
            "urgency": "Immediate",
            "certainty": "Observed",
            "headline": "Tornado Warning until 15:45",
            "description": "* HAZARD...Tornado.",
            "instruction": "TAKE COVER NOW!",
            "areaDesc": "Hamilton, OH",
            "senderName": "NWS Wilmington OH",
            "sent": "2026-12-12T15:14:00-05:00",
            "expires": "2026-12-12T15:45:00-05:00",
            "parameters": {
              "AWIPSidentifier": ["TORILN"]
            },
            "eventCode": {
              "NationalWeatherService": ["TOR"]
            }
          }
        }
      ]
    }
    """
    let alerts = Weather.parseAlerts(Data(json.utf8))
    check(alerts.count == 2, "parsed count \(alerts.count)")
    guard alerts.count == 2 else { return }

    // Sorted by severity descending: Extreme before Moderate.
    let tor = alerts[0]
    check(tor.event == "Tornado Warning", "top alert is Tornado Warning: \(tor.event)")
    check(tor.severity == "Extreme", "severity")
    check(!tor.id.isEmpty, "fallback id populated when missing")
    check(tor.eventCode == "TOR", "falls back to NationalWeatherService code: \(tor.eventCode)")
    check(tor.awipsID == "TORILN", "awipsID: \(tor.awipsID)")

    let sws = alerts[1]
    check(sws.id == "urn:oid:2.49.0.1.840.sws.1", "id: \(sws.id)")
    check(sws.nwsHeadline == "A BAND OF SNOW CONTINUES...", "nwsHeadline: \(sws.nwsHeadline)")
    check(sws.eventCode == "SPS", "SAME eventCode: \(sws.eventCode)")
    check(sws.awipsID == "SPSMPX", "awipsID: \(sws.awipsID)")
    check(sws.sent != nil && sws.expires != nil && sws.ends == nil, "timestamps parsed")
    check(sws.areaDesc == "Hennepin; Ramsey", "areaDesc")
    check(sws.senderName == "NWS Twin Cities/Chanhassen MN", "senderName")
}

func testBulletinReflowAndBlocks() {
    let raw = """
    An area of moderate to heavy snow continues
    to move eastward this afternoon.

    * HAZARD...Damaging tornado and golf ball
      size hail.
    * SOURCE...Radar confirmed tornado moving
      northeast at 35 mph.
    * IMPACT...Flying debris will be dangerous
      to those caught without shelter.
    """
    let blocks = WeatherBulletin.parseBlocks(raw)
    check(blocks.count == 4, "block count \(blocks.count)")
    check(blocks[0] == WeatherBulletinBlock(label: nil, text: "An area of moderate to heavy snow continues to move eastward this afternoon."),
          "prose paragraph unwrapped: \(blocks[0])")
    check(blocks[1] == WeatherBulletinBlock(label: "HAZARD", text: "Damaging tornado and golf ball size hail."),
          "hazard block: \(blocks[1])")
    check(blocks[2] == WeatherBulletinBlock(label: "SOURCE", text: "Radar confirmed tornado moving northeast at 35 mph."),
          "source block: \(blocks[2])")
    check(blocks[3] == WeatherBulletinBlock(label: "IMPACT", text: "Flying debris will be dangerous to those caught without shelter."),
          "impact block: \(blocks[3])")

    let instr = WeatherBulletin.reflow("Monitor conditions closely\nif you have travel plans.\n\nCheck 511 for road status.")
    check(instr == ["Monitor conditions closely if you have travel plans.", "Check 511 for road status."],
          "reflowed paragraphs: \(instr)")
}

func testBulletinSpeechScript() {
    let alert = WxAlert(
        id: "1",
        event: "Special Weather Statement",
        severity: "Moderate",
        headline: "Special Weather Statement issued at 3:10 PM CST",
        nwsHeadline: "SNOW CONTINUES THROUGH 6 PM CST...",
        description: "* HAZARD...Gusts to 35 MPH and reduced visibility.\n\nUse caution.",
        instruction: "Check 511.\nSlow down.",
        senderName: "NWS Twin Cities/Chanhassen MN"
    )
    let script = WeatherBulletin.speechScript(for: alert)
    check(script.contains("Special Weather Statement from National Weather Service Twin Cities/Chanhassen MN."),
          "lead-in expands NWS: \(script)")
    check(script.contains("SNOW CONTINUES THROUGH 6 PM Central Standard Time."),
          "headline expands CST and strips ellipses: \(script)")
    check(script.contains("HAZARD: Gusts to 35 miles per hour and reduced visibility."),
          "expands MPH: \(script)")
    check(script.contains("Recommended action. Check 511. Slow down."),
          "includes recommended action at end: \(script)")
    check(!script.contains("..."), "removes raw ellipses: \(script)")

    check(WeatherBulletin.shortOffice("NWS Twin Cities/Chanhassen MN") == "NWS TWIN CITIES", "shortOffice slash")
    check(WeatherBulletin.shortOffice("NWS Wilmington OH") == "NWS WILMINGTON", "shortOffice state")
}

func testWeatherToneSamples() {
    let samples = WeatherTone.samples(frequency: 1050, duration: 0.75, sampleRate: 44_100, amplitude: 0.16, fadeSeconds: 0.025)
    check(samples.count == 33_075, "sample count \(samples.count)")
    check(samples.allSatisfy { $0.isFinite && abs($0) <= 0.160001 }, "samples finite and bounded")
    check(samples.first == 0 && samples.last == 0, "click-free zero endpoints")
    let peak = samples.map { abs($0) }.max() ?? 0
    check(peak > 0.15, "tone reaches expected amplitude: \(peak)")
}

func testAtmosAudioConfigDefaultsAndLoading() {
    let defaults = AppConfig()
    check(defaults.atmosAlertTone == true, "default alertTone true")
    check(defaults.atmosVoice == "", "default voice empty")

    let json = """
    {
      "atmos": {
        "enabled": true,
        "hours": 8,
        "alertTone": false,
        "voice": "Samantha"
      }
    }
    """
    let loaded = AppConfig.load(data: Data(json.utf8))
    check(loaded.atmosEnabled == true, "atmosEnabled")
    check(loaded.atmosHours == 8, "atmosHours")
    check(loaded.atmosAlertTone == false, "atmosAlertTone parsed false")
    check(loaded.atmosVoice == "Samantha", "atmosVoice parsed")
}
