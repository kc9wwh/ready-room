import Foundation

let linkTargetTests: [(String, () throws -> Void)] = [
    ("testLinkTargetWeb", testLinkTargetWeb),
    ("testLinkTargetFile", testLinkTargetFile),
    ("testLinkTargetMission", testLinkTargetMission),
    ("testLinkTargetRejectsOtherTargets", testLinkTargetRejectsOtherTargets),
]

func testLinkTargetWeb() {
    let agenda = "https://drive.google.com/open?id=1HotGZwWtsSMJkswdkSHZahKfoFpYixFwzlch-BZT5x4"
    check(LinkTarget(agenda) == .web(URL(string: agenda)!), "a Google Doc link is web")
    check(LinkTarget(" http://example.com ") == .web(URL(string: "http://example.com")!), "trimmed")
}

func testLinkTargetFile() {
    check(LinkTarget("/Users/josh/agenda.md") == .file(URL(fileURLWithPath: "/Users/josh/agenda.md")),
          "an absolute path is a file")
    check(LinkTarget("~/agenda.md") == .file(URL(fileURLWithPath: NSHomeDirectory() + "/agenda.md")),
          "a tilde path is a file")
}

func testLinkTargetMission() {
    check(LinkTarget("mission:M18") == .mission("M18"), "mission id")
    check(LinkTarget("mission:") == nil, "an empty mission id is nothing")
}

func testLinkTargetRejectsOtherTargets() {
    check(LinkTarget("") == nil, "empty")
    check(LinkTarget("ftp://example.com/file") == nil, "ftp")
    check(LinkTarget("javascript:alert(1)") == nil, "javascript")
    check(LinkTarget("https://") == nil, "no host")
    check(LinkTarget("agenda.md") == nil, "relative path")
}
