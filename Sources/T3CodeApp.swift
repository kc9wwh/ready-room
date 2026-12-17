import Foundation

/// T3 Code's installed locations. The bundle identifier lets LaunchServices find apps outside these
/// paths; the paths are the fallback for a copy the system has never registered.
enum T3CodeApp {
    static let bundleIdentifier = "com.t3tools.t3code"

    static var applicationPaths: [String] {
        let home = NSHomeDirectory()
        return [
            "/Applications/T3 Code.app",
            "/Applications/T3 Code (Beta).app",
            "\(home)/Applications/T3 Code.app",
            "\(home)/Applications/T3 Code (Beta).app",
        ]
    }

    static func existingApplicationURL(fileManager: FileManager = .default) -> URL? {
        for path in applicationPaths where fileManager.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }
}
