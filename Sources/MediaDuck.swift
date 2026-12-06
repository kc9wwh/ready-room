import Foundation

// Lowers active media (Spotify or Plex Web) while COMMS is listening or speaking, then restores it.

enum MediaDuck {
    static let defaultVolume: Double = 0.2
    static let spotifyTolerance = 2

    static func clamp(_ factor: Double) -> Double {
        max(0, min(1, factor))
    }

    /// Rounded target Spotify volume (0...100), or nil if ducking wouldn't lower it.
    static func duckedSpotify(from volume: Int, factor: Double) -> Int? {
        let v = max(0, min(100, volume))
        let f = clamp(factor)
        guard v > 0, f < 1 else { return nil }
        let target = Int((Double(v) * f).rounded())
        return target < v ? target : nil
    }

    static func shouldRestoreSpotify(current: Int, expectedDucked: Int) -> Bool {
        abs(current - expectedDucked) <= spotifyTolerance
    }

    /// Lowers playing, unmuted HTML media elements in Plex Web and remembers their original volume.
    static func plexDuckScript(factor: Double) -> String {
        let f = clamp(factor)
        guard f < 1 else { return "true" }
        let formatted = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), f)
        return """
        (() => {
          const factor = \(formatted);
          document.querySelectorAll('video, audio').forEach(function (m) {
            if (m.paused || m.muted || m.volume <= 0) return;
            if (m.dataset.rrDuckOrig === undefined) {
              m.dataset.rrDuckOrig = String(m.volume);
            }
            const orig = parseFloat(m.dataset.rrDuckOrig);
            if (isNaN(orig) || orig <= 0) return;
            const target = Math.max(0, Math.min(1, orig * factor));
            m.dataset.rrDuckSet = String(target);
            m.volume = target;
          });
          return true;
        })()
        """
    }

    /// Restores HTML media elements in Plex Web unless the user changed their volume while ducked.
    static let plexRestoreScript = """
    (() => {
      document.querySelectorAll('video, audio').forEach(function (m) {
        if (m.dataset.rrDuckOrig === undefined) return;
        const orig = parseFloat(m.dataset.rrDuckOrig);
        const set = parseFloat(m.dataset.rrDuckSet);
        delete m.dataset.rrDuckOrig;
        delete m.dataset.rrDuckSet;
        if (!isNaN(orig) && (isNaN(set) || Math.abs(m.volume - set) <= 0.03)) {
          m.volume = Math.max(0, Math.min(1, orig));
        }
      });
      return true;
    })()
    """
}

/// Tracks Spotify's pre-duck volume across the async AppleScript read, cancelling cleanly on early restore.
struct SpotifyDuckState {
    enum Action: Equatable {
        case none
        case readVolume(token: Int)
        case setVolume(Int)
        case restoreVolume(original: Int, expectedDucked: Int)
    }

    private enum State {
        case idle
        case reading(token: Int, factor: Double)
        case ducked(original: Int, target: Int)
    }

    private var state: State = .idle
    private var nextToken = 0

    var isDucked: Bool {
        if case .ducked = state { return true }
        return false
    }

    mutating func duck(factor: Double, spotifyPlaying: Bool) -> Action {
        guard spotifyPlaying, case .idle = state else { return .none }
        nextToken += 1
        state = .reading(token: nextToken, factor: MediaDuck.clamp(factor))
        return .readVolume(token: nextToken)
    }

    mutating func didReadVolume(_ volume: Int?, token: Int) -> Action {
        guard case .reading(let expected, let factor) = state, expected == token else { return .none }
        guard let volume, let target = MediaDuck.duckedSpotify(from: volume, factor: factor) else {
            state = .idle
            return .none
        }
        let original = max(0, min(100, volume))
        state = .ducked(original: original, target: target)
        return .setVolume(target)
    }

    mutating func restore() -> Action {
        switch state {
        case .idle:
            return .none
        case .reading:
            state = .idle
            return .none
        case .ducked(let original, let target):
            state = .idle
            return .restoreVolume(original: original, expectedDucked: target)
        }
    }
}
