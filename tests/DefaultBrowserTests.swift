import Foundation

let defaultBrowserTests: [(String, () throws -> Void)] = [
    ("testInfoPlistDeclaresWebBrowser", testInfoPlistDeclaresWebBrowser),
]

/// macOS only offers an app as the default browser when it says it opens http(s) URLs, so the plist is the
/// feature: a missing scheme silently drops Ready Room from the picker.
func testInfoPlistDeclaresWebBrowser() throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: "Resources/Info.plist"))
    let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    let urlTypes = plist?["CFBundleURLTypes"] as? [[String: Any]] ?? []
    let schemes = urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
    check(schemes.contains("http") && schemes.contains("https"), "http and https are declared: \(schemes)")

    let documents = plist?["CFBundleDocumentTypes"] as? [[String: Any]] ?? []
    let contentTypes = documents.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }
    check(contentTypes.contains("public.html"), "HTML documents are declared: \(contentTypes)")
}
