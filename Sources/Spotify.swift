import AppKit
import Foundation

/// What the Spotify desktop app is playing.
struct SpotifyTrack: Equatable, Sendable {
    enum State: String, Sendable { case playing, paused, stopped }

    let state: State
    let title: String
    let artist: String
    let album: String
    let length: TimeInterval?
    /// Playhead position when this reading was taken, and when that was.
    let position: TimeInterval?
    let readAt: Date

    /// Where the playhead is now, assuming it kept moving since the reading if the track is playing.
    func elapsed(at now: Date) -> TimeInterval? {
        guard let position else { return nil }
        let moved = state == .playing ? max(0, now.timeIntervalSince(readAt)) : 0
        let at = position + moved
        return length.map { min(at, $0) } ?? at
    }

    /// From the `com.spotify.client.PlaybackStateChanged` notification's userInfo.
    /// "Duration" is in milliseconds; "Playback Position" is in seconds.
    init?(notification info: [AnyHashable: Any], at date: Date = Date()) {
        guard let raw = info["Player State"] as? String,
              let state = State(rawValue: raw.lowercased()) else { return nil }
        self.state = state
        title = (info["Name"] as? String) ?? ""
        artist = (info["Artist"] as? String) ?? ""
        album = (info["Album"] as? String) ?? ""
        length = num(info["Duration"]).flatMap { $0 > 0 ? $0 / 1000 : nil }
        position = num(info["Playback Position"])
        readAt = date
    }

    init(state: State, title: String, artist: String, album: String,
         length: TimeInterval?, position: TimeInterval?, readAt: Date = Date()) {
        self.state = state
        self.title = title
        self.artist = artist
        self.album = album
        self.length = length
        self.position = position
        self.readAt = readAt
    }
}

enum SpotifyError: Error, Equatable {
    case notAuthorized     // the user hasn't allowed Ready Room to control Spotify (Automation)
    case failed(Int)       // any other Apple Events error number
}

enum SpotifyCommand: String {
    case playPause = "playpause"
    case next = "next track"
    case previous = "previous track"
}

/// Talks to the Spotify desktop app on this Mac. Track changes arrive as a distributed notification,
/// which needs no permission; reading the state at launch and sending play/pause/next/previous use
/// Apple Events, which macOS asks about once (Privacy & Security › Automation).
/// Nothing leaves the Mac.
enum SpotifyClient {
    static let bundleID = "com.spotify.client"
    static let changed = Notification.Name("com.spotify.client.PlaybackStateChanged")

    /// AppleScript errAEEventNotPermitted: Automation access was declined.
    private static let notPermitted = -1743
    /// One serial queue: NSAppleScript blocks until Spotify answers, so keep it off the main thread.
    private static let queue = DispatchQueue(label: "ready-room.spotify")

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// The current state, asked over Apple Events. Only call while Spotify is running: a script
    /// addressed to an app that isn't there would launch it.
    static func read() async -> Result<SpotifyTrack, SpotifyError> {
        let source = """
        tell application id "\(bundleID)"
            set s to player state as string
            if s is "stopped" then return {s, "", "", "", 0, 0}
            set t to current track
            return {s, name of t, artist of t, album of t, duration of t, player position}
        end tell
        """
        return await run(source).flatMap { list in
            guard list.numberOfItems >= 6,
                  let state = SpotifyTrack.State(rawValue: (list.atIndex(1)?.stringValue ?? "").lowercased()) else {
                return .failure(.failed(0))
            }
            let ms = list.atIndex(5)?.doubleValue ?? 0
            let position = list.atIndex(6)?.doubleValue
            return .success(SpotifyTrack(state: state,
                                         title: list.atIndex(2)?.stringValue ?? "",
                                         artist: list.atIndex(3)?.stringValue ?? "",
                                         album: list.atIndex(4)?.stringValue ?? "",
                                         length: ms > 0 ? ms / 1000 : nil,
                                         position: position))
        }
    }

    /// Play/pause, next or previous. Spotify answers with a PlaybackStateChanged notification.
    static func send(_ command: SpotifyCommand) async -> Result<Void, SpotifyError> {
        guard isRunning else { return .failure(.failed(-600)) } // procNotFound
        return await run("tell application id \"\(bundleID)\" to \(command.rawValue)").map { _ in () }
    }

    static func readVolume() async -> Result<Int, SpotifyError> {
        guard isRunning else { return .failure(.failed(-600)) }
        return await run("tell application id \"\(bundleID)\" to sound volume").map { Int($0.int32Value) }
    }

    static func setVolume(_ level: Int) async -> Result<Void, SpotifyError> {
        guard isRunning else { return .failure(.failed(-600)) }
        let v = max(0, min(100, level))
        return await run("tell application id \"\(bundleID)\" to set sound volume to \(v)").map { _ in () }
    }

    static func restoreVolume(to original: Int, expectedDucked: Int) async -> Result<Void, SpotifyError> {
        guard isRunning else { return .failure(.failed(-600)) }
        return await run(restoreVolumeScript(to: original, expectedDucked: expectedDucked)).map { _ in () }
    }

    /// Synchronous restore for `applicationWillTerminate` so a quit mid-turn doesn't leave Spotify ducked.
    static func restoreVolumeSync(to original: Int, expectedDucked: Int) {
        guard isRunning else { return }
        let source = restoreVolumeScript(to: original, expectedDucked: expectedDucked)
        queue.sync {
            var info: NSDictionary?
            _ = NSAppleScript(source: source)?.executeAndReturnError(&info)
        }
    }

    private static func restoreVolumeScript(to original: Int, expectedDucked: Int) -> String {
        let orig = max(0, min(100, original))
        let low = max(0, expectedDucked - MediaDuck.spotifyTolerance)
        let high = min(100, expectedDucked + MediaDuck.spotifyTolerance)
        return """
        tell application id "\(bundleID)"
            set v to sound volume
            if v >= \(low) and v <= \(high) then set sound volume to \(orig)
        end tell
        """
    }

    private static func run(_ source: String) async -> Result<NSAppleEventDescriptor, SpotifyError> {
        await withCheckedContinuation { cont in
            queue.async {
                var info: NSDictionary?
                guard let script = NSAppleScript(source: source) else {
                    cont.resume(returning: .failure(.failed(0)))
                    return
                }
                let out = script.executeAndReturnError(&info)
                if let info {
                    let code = (info[NSAppleScript.errorNumber] as? Int) ?? 0
                    cont.resume(returning: .failure(code == notPermitted ? .notAuthorized : .failed(code)))
                } else {
                    cont.resume(returning: .success(out))
                }
            }
        }
    }

    static let automationSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
}
