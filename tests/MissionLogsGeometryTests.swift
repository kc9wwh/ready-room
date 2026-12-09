import CoreGraphics

let missionLogsGeometryTests: [(String, () throws -> Void)] = [
    ("testMissionLogsListStaysCompact", testMissionLogsListStaysCompact),
    ("testMissionLogsReaderIsLarger", testMissionLogsReaderIsLarger),
    ("testMissionLogsPanelClampsToWindow", testMissionLogsPanelClampsToWindow),
    ("testMissionLogsPanelStaysRightAligned", testMissionLogsPanelStaysRightAligned),
]

func testMissionLogsListStaysCompact() {
    let window = CGSize(width: 3000, height: 1300)
    let size = MissionLogsMetrics.panelSize(reading: false, scale: 1, window: window, connector: LCARSSpec.bridgeGap)
    check(size == CGSize(width: 430, height: 500), "list size \(size)")
    let scaled = MissionLogsMetrics.panelSize(reading: false, scale: 1.25, window: window, connector: LCARSSpec.bridgeGap)
    check(scaled == CGSize(width: 430 * 1.25, height: 500 * 1.25), "scaled list \(scaled)")
}

func testMissionLogsReaderIsLarger() {
    let window = CGSize(width: 3000, height: 1300)
    let list = MissionLogsMetrics.panelSize(reading: false, scale: 1, window: window, connector: LCARSSpec.bridgeGap)
    let reader = MissionLogsMetrics.panelSize(reading: true, scale: 1, window: window, connector: LCARSSpec.bridgeGap)
    check(reader == CGSize(width: MissionLogsMetrics.readerWidth, height: MissionLogsMetrics.readerHeight),
          "reader \(reader)")
    check(reader.width > list.width && reader.height > list.height, "bigger than list: \(reader) vs \(list)")
}

func testMissionLogsPanelClampsToWindow() {
    let size = MissionLogsMetrics.panelSize(reading: true, scale: 1, window: CGSize(width: 700, height: 600), connector: LCARSSpec.bridgeGap)
    check(size == CGSize(width: 674, height: 600), "clamped \(size)")
    let scaled = MissionLogsMetrics.panelSize(reading: true, scale: 2, window: CGSize(width: 700, height: 600), connector: LCARSSpec.bridgeGap)
    check(scaled == CGSize(width: 648, height: 600), "scaled clamp \(scaled)")
}

func testMissionLogsPanelStaysRightAligned() {
    let width = MissionLogsMetrics.panelSize(reading: true, scale: 2,
                                             window: CGSize(width: 700, height: 600), connector: LCARSSpec.bridgeGap).width
    let x = MissionLogsMetrics.panelX(rightEdge: 700, connector: LCARSSpec.bridgeGap, width: width, scale: 2)
    check(x == 700 - 52 - width && x >= 0, "x \(x)")
}
