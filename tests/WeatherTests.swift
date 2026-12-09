import Foundation

let weatherTests: [(String, () throws -> Void)] = [
    ("testAtmosReadoutFitsTheColumn", testAtmosReadoutFitsTheColumn),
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
