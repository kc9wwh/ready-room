import Foundation

/// Safari's compatibility user agent. The frozen macOS token is intentional; the version is Safari's, not macOS's.
enum BrowserUserAgent {
    /// Keep in step with /Applications/Safari.app's CFBundleShortVersionString.
    private static let safariVersion = "27.2"

    static let current = make(safariVersion: safariVersion)

    static func make(safariVersion: String) -> String {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) "
            + "Version/\(safariVersion) Safari/605.1.15"
    }
}
