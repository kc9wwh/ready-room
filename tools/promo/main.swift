import AppKit
import CoreText
import SwiftUI

/// Offline render of the panel with invented demo data, for promo images.
@MainActor
func demoModel() -> Model {
    let m = Model()
    var cfg = AppConfig()
    cfg.registry = "NX-76884"
    cfg.claudeEnabled = true
    cfg.antigravityEnabled = true
    m.cfg = cfg
    let cal = Calendar.current
    let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 14, minute: 22))!
    m.now = now
    m.calendarStatus = .fullAccess

    func at(_ dayOff: Int, _ h: Int, _ min: Int = 0) -> Date {
        let d = cal.date(byAdding: .day, value: dayOff, to: cal.startOfDay(for: now))!
        return cal.date(bySettingHour: h, minute: min, second: 0, of: d)!
    }
    var n = 0
    func ev(_ title: String, _ day: Int, _ sh: Int, _ sm: Int, _ eh: Int, _ em: Int, allDay: Bool = false) -> AgendaEvent {
        n += 1
        let s = allDay ? at(day, 0) : at(day, sh, sm)
        let e = allDay ? at(day + 1, 0) : at(day, eh, em)
        return AgendaEvent(id: "\(n)", title: title, start: s, end: e, allDay: allDay, calendarTitle: "Demo", rsvp: .accepted, link: nil)
    }
    m.events = [
        ev("Deep work: roadmap draft", 0, 13, 30, 15, 30),
        ev("🚀 Launch readiness review", 0, 16, 0, 16, 45),
        ev("👨‍👩‍👧 Family dinner", 0, 18, 0, 19, 30),
        ev("🎲 Board game night", 0, 19, 30, 22, 0),
        ev("🥾 Trail hike", 1, 9, 0, 11, 30),
        ev("Farmers market", 1, 12, 0, 13, 0),
        ev("🎬 Movie night", 1, 19, 0, 21, 30),
        ev("Quarterly planning week", 3, 0, 0, 0, 0, allDay: true),
        ev("☕ Morning focus block", 3, 8, 0, 9, 0),
        ev("💌 Inbox zero", 3, 9, 0, 9, 30),
        ev("Team standup", 3, 9, 30, 9, 45),
        ev("🛠️ Platform sync", 3, 10, 0, 10, 30),
        ev("Customer call: Acme Corp", 3, 11, 0, 11, 30),
        ev("🍱 Lunch", 3, 12, 0, 13, 0),
        ev("1:1 with Sam", 3, 13, 30, 14, 0),
        ev("✨ Design critique", 3, 15, 0, 15, 30),
        ev("🏃 Run club", 3, 17, 30, 18, 30),
        ev("🐕 Dog to daycare", 4, 7, 30, 8, 0),
        ev("☕ Morning focus block", 4, 8, 0, 9, 0),
        ev("Team standup", 4, 9, 30, 9, 45),
        ev("Customer call: Northwind", 4, 10, 0, 10, 30),
        ev("🍱 Lunch", 4, 12, 0, 13, 0),
        ev("Office hours", 4, 13, 0, 14, 0),
        ev("Customer call: Pinecrest", 4, 14, 0, 14, 30),
        ev("▶️ Product demo", 4, 15, 0, 15, 30),
        ev("Release retro", 4, 16, 0, 16, 30),
    ]

    let codes = [3, 3, 61, 3, 2, 0, 3, 71]
    let days = (0..<8).map { i in
        DayForecast(at: at(i, 0), code: codes[i], hi: [47, 44, 42, 40, 45, 48, 43, 38][i], lo: [42, 33, 30, 25, 31, 34, 29, 24][i],
                    pop: i == 0 ? 100 : 20, rain: 0.53, gust: 16)
    }
    let hours = (15...20).enumerated().map { i, h in
        HourForecast(at: at(0, h), temp: [44, 44, 43, 43, 42, 41][i], code: i < 3 ? 61 : 3, pop: 80, isDay: h < 17)
    }
    m.forecast = Forecast(hours: hours, days: days, code: 3, isDay: true, temp: 45, feels: 41, humidity: 99, wind: 0, windDir: 180, gust: 16)

    m.usage = ClaudeUsage(session: UsageWindow(utilization: 43, resetsAt: now.addingTimeInterval(2 * 3600 + 7 * 60)),
                          weekly: UsageWindow(utilization: 57, resetsAt: at(5, 1)), fetchedAt: now)
    m.antigravity = AntigravityUsage(groups: [
        QuotaGroup(name: "GEMINI",
                   session: QuotaWindow(used: 30, resetsAt: now.addingTimeInterval(3600 * 2.5), length: 5 * 3600),
                   weekly: QuotaWindow(used: 31, resetsAt: at(4, 12), length: 7 * 86400)),
        QuotaGroup(name: "CLAUDE-GPT",
                   session: QuotaWindow(used: 0, resetsAt: nil, length: 5 * 3600),
                   weekly: QuotaWindow(used: 0, resetsAt: nil, length: 7 * 86400)),
    ], fetchedAt: now)
    return m
}

struct Banner: View {
    let model: Model
    var body: some View {
        let t = model.theme
        ZStack(alignment: .topLeading) {
            Color.black
            HStack(alignment: .top, spacing: 70) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 8) {
                        Capsule().fill(t("warn")).frame(width: 90, height: 22)
                        Rectangle().fill(t("warn")).frame(width: 150, height: 22)
                        Rectangle().fill(t("railCore")).frame(width: 60, height: 22)
                        Rectangle().fill(t("cap")).frame(width: 110, height: 22)
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 11, topTrailingRadius: 11))
                    }
                    Text("READY ROOM").font(lfont(118, 700)).tracking(4).foregroundColor(t("warn"))
                    Text("THE CAPTAIN'S MORNING BRIEFING FOR YOUR MAC").font(lfont(30)).tracking(2.5).foregroundColor(t("text"))
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(["TIME & NEXT ENGAGEMENT", "WEATHER & ALERTS", "CLAUDE & ANTIGRAVITY USAGE", "A WEEK OF CALENDAR"], id: \.self) { s in
                            HStack(spacing: 12) {
                                Capsule().fill(t("railCore")).frame(width: 34, height: 16)
                                Text(s).font(lfont(22)).tracking(1.5).foregroundColor(t("dim"))
                            }
                        }
                    }.padding(.top, 14)
                    Spacer()
                    Text("NATIVE SWIFTUI · MACOS 14+ · NO THIRD-PARTY CODE").font(lfont(18)).tracking(2).foregroundColor(t("accent"))
                }
                .padding(.top, 60).padding(.bottom, 48)
                RootView(model: model)
                    .frame(width: 360, height: 1120, alignment: .top)
                    .frame(width: 360, height: 640, alignment: .top)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .padding(.top, 24)
            }
            .padding(.leading, 80)
        }
    }
}

@MainActor
func render(_ view: some View, width: CGFloat, height: CGFloat, scale: CGFloat, to path: String) {
    let r = ImageRenderer(content: view.frame(width: width, height: height))
    r.scale = scale
    guard let img = r.cgImage else { print("render failed: \(path)"); exit(1) }
    let rep = NSBitmapImageRep(cgImage: img)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote \(path) \(img.width)x\(img.height)")
}

MainActor.assumeIsolated {
    let fonts = CommandLine.arguments[1]
    let out = CommandLine.arguments[2]
    for f in try! FileManager.default.contentsOfDirectory(atPath: fonts) where f.hasSuffix(".ttf") {
        CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: fonts + "/" + f) as CFURL, .process, nil)
    }
    let m = demoModel()
    render(RootView(model: m), width: 360, height: 1120, scale: 2, to: out + "/panel.png")
    render(Banner(model: m), width: 1280, height: 640, scale: 2, to: out + "/header.png")
}
