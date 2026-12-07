import Foundation

let missionPathsTests: [(String, () throws -> Void)] = [
    ("testWriteInsideApproves", testWriteInsideApproves),
    ("testMdBriefAndOtherFoldersApprove", testMdBriefAndOtherFoldersApprove),
    ("testEditAndMultiEditInside", testEditAndMultiEditInside),
    ("testNotebookInside", testNotebookInside),
    ("testOutsideAsks", testOutsideAsks),
    ("testDotDotEscapeAsks", testDotDotEscapeAsks),
    ("testSymlinkEscapeAsks", testSymlinkEscapeAsks),
    ("testRelativePathAsks", testRelativePathAsks),
    ("testDanglingLinkAsks", testDanglingLinkAsks),
    ("testOtherToolsAsk", testOtherToolsAsk),
]

/// A real, empty mission folder under the temp directory.
private func missionFolder() throws -> String {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("mission-paths-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.path
}

/// Named apart from CommsModelTests' global `ask(_:_:)`, which a two-argument call would otherwise pick.
private func writeAsk(_ tool: String, _ path: String, key: String = "file_path") -> PermissionRequest {
    PermissionRequest(requestID: "r1", toolName: tool, toolUseID: "t1", detail: path,
                      input: .object([key: .string(path), "content": .string("x")]))
}

func testWriteInsideApproves() throws {
    let folder = try missionFolder()
    check(MissionPaths.autoApproves(writeAsk("Write", "\(folder)/draft.md"), root: folder), "write inside")
    check(MissionPaths.autoApproves(writeAsk("Write", "\(folder)/sub/new/draft.md"), root: folder), "write in a new subfolder")
}

/// A team's md brief lives at the missions folder's root, beside the other teams' folders: all approved, so
/// creating or editing it never waits on the card.
func testMdBriefAndOtherFoldersApprove() throws {
    let root = try missionFolder()
    check(MissionPaths.autoApproves(writeAsk("Write", "\(root)/80931.5-m1-acme-fr.md"), root: root), "md brief created")
    check(MissionPaths.autoApproves(writeAsk("Edit", "\(root)/80931.5-m1-acme-fr.md"), root: root), "md brief edited")
    check(MissionPaths.autoApproves(writeAsk("Write", "\(root)/another-team/draft.md"), root: root), "another team's folder")
}

func testEditAndMultiEditInside() throws {
    let folder = try missionFolder()
    for tool in ["Edit", "MultiEdit"] {
        check(MissionPaths.autoApproves(writeAsk(tool, "\(folder)/draft.md"), root: folder), "\(tool) inside")
    }
}

func testNotebookInside() throws {
    let folder = try missionFolder()
    check(MissionPaths.autoApproves(writeAsk("NotebookEdit", "\(folder)/n.ipynb", key: "notebook_path"), root: folder), "notebook inside")
    check(!MissionPaths.autoApproves(writeAsk("NotebookEdit", "\(folder)/n.ipynb", key: "file_path"), root: folder), "notebook reads notebook_path")
}

func testOutsideAsks() throws {
    let folder = try missionFolder()
    check(!MissionPaths.autoApproves(writeAsk("Write", "/tmp/x.md"), root: folder), "outside")
    check(!MissionPaths.autoApproves(writeAsk("Write", "\(folder)-other/x.md"), root: folder), "shared prefix")
}

func testDotDotEscapeAsks() throws {
    let folder = try missionFolder()
    check(!MissionPaths.autoApproves(writeAsk("Write", "\(folder)/../escape.md"), root: folder), "dot-dot escape")
}

func testSymlinkEscapeAsks() throws {
    let folder = try missionFolder()
    try FileManager.default.createSymbolicLink(atPath: "\(folder)/link", withDestinationPath: "/tmp")
    check(!MissionPaths.autoApproves(writeAsk("Write", "\(folder)/link/x.md"), root: folder), "symlink escape")
}

func testRelativePathAsks() throws {
    let folder = try missionFolder()
    check(!MissionPaths.autoApproves(writeAsk("Write", "draft.md"), root: folder), "relative path")
}

/// Writing through a link to a file that doesn't exist yet creates that file wherever the link points.
func testDanglingLinkAsks() throws {
    let folder = try missionFolder()
    let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).md").path
    try FileManager.default.createSymbolicLink(atPath: "\(folder)/out.md", withDestinationPath: outside)
    check(!MissionPaths.autoApproves(writeAsk("Write", "\(folder)/out.md"), root: folder), "dangling link")
}

func testOtherToolsAsk() throws {
    let folder = try missionFolder()
    for tool in ["Bash", "WebFetch", "mcp__claude_ai_Gmail__create_draft"] {
        check(!MissionPaths.autoApproves(writeAsk(tool, "\(folder)/draft.md"), root: folder), "\(tool) asks")
    }
}
