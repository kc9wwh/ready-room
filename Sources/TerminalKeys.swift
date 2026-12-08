import Foundation

/// A platform-agnostic key event used by `TerminalKeys`.
struct TerminalKeyEvent {
    var keyCode: UInt16
    var characters: String
    var modifierFlags: TerminalModifierFlags
}

struct TerminalModifierFlags: OptionSet {
    let rawValue: UInt
    static let control = TerminalModifierFlags(rawValue: 1 << 0)
    static let option = TerminalModifierFlags(rawValue: 1 << 1)
    static let command = TerminalModifierFlags(rawValue: 1 << 2)
    static let shift = TerminalModifierFlags(rawValue: 1 << 3)
}

/// Converts fractional trackpad deltas into whole terminal line steps.
struct WheelAccumulator {
    private var remainder: CGFloat = 0

    /// Adds a scroll delta in points and returns the whole lines crossed. Positive means up.
    mutating func lines(delta: CGFloat, step: CGFloat) -> Int {
        guard step > 0 else { return 0 }
        remainder += delta
        let whole = Int(remainder / step)
        remainder -= CGFloat(whole) * step
        return whole
    }

    mutating func reset() {
        remainder = 0
    }
}

/// Pure key-mapping helpers for a terminal view.
enum TerminalKeys {
    /// Bytes to send for a key-down event. `applicationCursor` follows DECCKM.
    static func bytes(for event: TerminalKeyEvent, applicationCursor: Bool = false) -> Data? {
        // Shift+Tab reaches AppKit as backtab (U+0019); TUIs expect CSI Z.
        if event.characters == "\u{19}" { return Data(ESC("[Z")) }

        switch event.keyCode {
        case 0x30 where event.modifierFlags.contains(.shift):
            return Data(ESC("[Z"))
        // macOS key codes: 0x7E is Up and 0x7D is Down.
        case 0x7B: return Data(applicationCursor ? ESC("OD") : ESC("[D"))
        case 0x7C: return Data(applicationCursor ? ESC("OC") : ESC("[C"))
        case 0x7D: return Data(applicationCursor ? ESC("OB") : ESC("[B"))
        case 0x7E: return Data(applicationCursor ? ESC("OA") : ESC("[A"))
        case 0x73: return Data(applicationCursor ? ESC("OH") : ESC("[H")) // Home
        case 0x77: return Data(applicationCursor ? ESC("OF") : ESC("[F")) // End
        case 0x74: return Data(ESC("[5~")) // Page Up
        case 0x79: return Data(ESC("[6~")) // Page Down
        case 0x75: return Data(ESC("[3~")) // Forward Delete
        case 0x72: return Data(ESC("[2~")) // Insert / Help
        default: break
        }

        if event.modifierFlags.contains(.option) {
            return Data([0x1B] + Array(event.characters.utf8))
        }

        if event.modifierFlags.contains(.control) && !event.modifierFlags.contains(.command) {
            return controlBytes(for: event.characters)
        }

        return Data(event.characters.utf8)
    }

    /// SGR mouse event: `ESC [ < button ; col ; row M`, with 1-based cell coordinates.
    static func sgrMouse(button: Int, col: Int, row: Int) -> Data {
        Data("\u{1B}[<\(button);\(max(1, col));\(max(1, row))M".utf8)
    }

    static let returnBytes = Data([0x0D])
    static let backspaceBytes = Data([0x7F])
    static let tabBytes = Data([0x09])
    static let escapeBytes = Data([0x1B])

    private static func ESC(_ s: String) -> [UInt8] {
        return [0x1B] + Array(s.utf8)
    }

    private static func controlBytes(for characters: String) -> Data? {
        guard let scalar = characters.unicodeScalars.first else { return nil }
        let value = scalar.value
        // AppKit already turns Ctrl+letter into its control character (Ctrl+P is U+0010), so pass those through.
        if value < 0x20 || value == 0x7F { return Data([UInt8(value)]) }
        if value == 0x20 { return Data([0x00]) }
        if value == 0x3F { return Data([0x7F]) }
        if value >= 0x40 && value <= 0x5F { return Data([UInt8(value - 0x40)]) }
        if value >= 0x60 && value <= 0x7E { return Data([UInt8(value - 0x60)]) }
        return nil
    }

    static func pasteBytes(_ text: String, bracketedPaste: Bool) -> Data {
        let data = Data(text.utf8)
        guard bracketedPaste else { return data }
        var result = Data(ESC("[200~"))
        result.append(data)
        result.append(contentsOf: ESC("[201~"))
        return result
    }
}
