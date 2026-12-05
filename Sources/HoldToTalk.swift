import Foundation

/// Hold-to-talk on a global hotkey: the press starts listening, the release sends. A tap shorter than
/// `minimumHold` is a stray press, so it's cancelled instead. Key repeat sends more presses while the key
/// is held; those are ignored, and the hold counts from the first.
struct HoldToTalk {
    static let minimumHold: TimeInterval = 0.3

    enum Action: Equatable { case begin, finish, cancel }

    private var pressedAt: Date?
    var isHeld: Bool { pressedAt != nil }

    mutating func press(at now: Date) -> Action? {
        guard pressedAt == nil else { return nil }
        pressedAt = now
        return .begin
    }

    mutating func release(at now: Date) -> Action? {
        guard let start = pressedAt else { return nil }
        pressedAt = nil
        return now.timeIntervalSince(start) >= Self.minimumHold ? .finish : .cancel
    }
}

/// A hotkey written as text in config.json, like "ctrl+option+d", turned into what Carbon's
/// `RegisterEventHotKey` takes: a virtual key code and modifier flags.
struct HotkeySpec: Equatable {
    // Carbon's modifier flags (cmdKey, shiftKey, optionKey, controlKey in HIToolbox's Events.h).
    static let command: UInt32 = 1 << 8
    static let shift: UInt32 = 1 << 9
    static let option: UInt32 = 1 << 11
    static let control: UInt32 = 1 << 12

    let keyCode: UInt32
    let modifiers: UInt32
    /// "⌃⌥D", for the panel and the menu.
    let display: String

    /// nil unless it names exactly one key and at least one of control, option or command. A bare key or
    /// shift+key would take that letter away from every app.
    init?(_ text: String) {
        var mods: UInt32 = 0
        var key: (code: UInt32, name: String)?
        var tokens: [String] = []
        for raw in text.lowercased().components(separatedBy: "+") {
            let t = raw.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { return nil }
            // "⌃⌥" written together is two modifiers.
            if t.allSatisfy({ "⌃⌥⌘⇧".contains($0) }) {
                tokens.append(contentsOf: t.map(String.init))
            } else {
                tokens.append(t)
            }
        }
        for t in tokens {
            if let m = Self.modifierNames[t] {
                mods |= m
            } else if let k = Self.keys[t] {
                guard key == nil else { return nil }
                key = k
            } else {
                return nil
            }
        }
        guard let key, mods & (Self.control | Self.option | Self.command) != 0 else { return nil }
        keyCode = key.code
        modifiers = mods
        var d = ""
        if mods & Self.control != 0 { d += "⌃" }
        if mods & Self.option != 0 { d += "⌥" }
        if mods & Self.shift != 0 { d += "⇧" }
        if mods & Self.command != 0 { d += "⌘" }
        display = d + key.name
    }

    private static let modifierNames: [String: UInt32] = [
        "ctrl": control, "control": control, "⌃": control,
        "option": option, "opt": option, "alt": option, "⌥": option,
        "cmd": command, "command": command, "⌘": command,
        "shift": shift, "⇧": shift,
    ]

    /// ANSI virtual key codes (kVK_* in HIToolbox's Events.h).
    private static let keys: [String: (code: UInt32, name: String)] = {
        var k: [String: (UInt32, String)] = [:]
        let letters: [(String, UInt32)] = [
            ("a", 0x00), ("s", 0x01), ("d", 0x02), ("f", 0x03), ("h", 0x04), ("g", 0x05), ("z", 0x06), ("x", 0x07),
            ("c", 0x08), ("v", 0x09), ("b", 0x0B), ("q", 0x0C), ("w", 0x0D), ("e", 0x0E), ("r", 0x0F), ("y", 0x10),
            ("t", 0x11), ("o", 0x1F), ("u", 0x20), ("i", 0x22), ("p", 0x23), ("l", 0x25), ("j", 0x26), ("k", 0x28),
            ("n", 0x2D), ("m", 0x2E),
        ]
        for (l, c) in letters { k[l] = (c, l.uppercased()) }
        let digits: [(String, UInt32)] = [
            ("1", 0x12), ("2", 0x13), ("3", 0x14), ("4", 0x15), ("6", 0x16), ("5", 0x17), ("9", 0x19), ("7", 0x1A),
            ("8", 0x1C), ("0", 0x1D),
        ]
        for (d, c) in digits { k[d] = (c, d) }
        let fkeys: [UInt32] = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F]
        for (i, c) in fkeys.enumerated() { k["f\(i + 1)"] = (c, "F\(i + 1)") }
        k["space"] = (0x31, "SPACE")
        k["return"] = (0x24, "↩")
        k["tab"] = (0x30, "⇥")
        k["escape"] = (0x35, "⎋")
        for (s, c) in [("-", UInt32(0x1B)), ("=", 0x18), ("[", 0x21), ("]", 0x1E), (";", 0x29), ("'", 0x27),
                       (",", 0x2B), (".", 0x2F), ("/", 0x2C), ("\\", 0x2A), ("`", 0x32)] {
            k[s] = (c, s)
        }
        return k.mapValues { (code: $0.0, name: $0.1) }
    }()
}
