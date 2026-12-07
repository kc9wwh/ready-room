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

/// Pure key-mapping helpers for a terminal view.
enum TerminalKeys {
    /// Application cursor mode toggle; used by arrow-key mapping.
    static var applicationCursor = false

    /// Bytes to send for a key-down event.
    static func bytes(for event: TerminalKeyEvent) -> Data? {
        switch event.keyCode {
        case 0x7B: return Data(applicationCursor ? ESC("OD") : ESC("[D"))
        case 0x7C: return Data(applicationCursor ? ESC("OC") : ESC("[C"))
        case 0x7D: return Data(applicationCursor ? ESC("OA") : ESC("[A"))
        case 0x7E: return Data(applicationCursor ? ESC("OB") : ESC("[B"))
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
        if value == 0x20 || value == 0x00 { return Data([0x00]) }
        if value == 0x3F || value == 0x7F { return Data([0x7F]) }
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
