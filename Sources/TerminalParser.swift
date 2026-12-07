import Foundation

/// Parses an incremental byte stream of terminal escape sequences and applies them to a `TerminalScreen`.
/// Query responses are sent back via the `output` closure.
final class TerminalParser {
    private let screen: TerminalScreen
    private let output: (Data) -> Void
    private var buffer = [UInt8]()

    init(screen: TerminalScreen, output: @escaping (Data) -> Void = { _ in }) {
        self.screen = screen
        self.output = output
    }

    func feed(_ data: Data) {
        buffer.append(contentsOf: data)
        process()
    }

    private func process() {
        var base = 0
        while base < buffer.count {
            guard let consumed = processOne(at: base) else { break }
            base += consumed
        }
        if base > 0 {
            buffer.removeFirst(base)
        }
    }

    /// Returns the number of bytes consumed, or nil if more input is needed.
    private func processOne(at base: Int) -> Int? {
        let first = buffer[base]

        // UTF-8 multi-byte lead.
        if first & 0x80 != 0 {
            return processUTF8(at: base)
        }

        switch first {
        case 0x1B:
            return processEscape(at: base)
        case 0x0D:
            screen.carriageReturn()
            return 1
        case 0x0A:
            screen.lineFeed()
            return 1
        case 0x08:
            screen.moveCursorLeft(1)
            return 1
        case 0x09:
            screen.tab()
            return 1
        case 0x07:
            return 1
        default:
            if first < 0x20 {
                return 1
            }
            screen.writeScalar(Unicode.Scalar(first))
            return 1
        }
    }

    private func processUTF8(at base: Int) -> Int? {
        let first = buffer[base]
        let expected: Int
        if first & 0b11100000 == 0b11000000 { expected = 2 }
        else if first & 0b11110000 == 0b11100000 { expected = 3 }
        else if first & 0b11111000 == 0b11110000 { expected = 4 }
        else { return 1 }

        if buffer.count - base < expected { return nil }
        let bytes = Data(buffer[base..<(base + expected)])
        if let scalar = String(bytes: bytes, encoding: .utf8)?.unicodeScalars.first {
            screen.writeScalar(scalar)
        }
        return expected
    }

    private func processEscape(at base: Int) -> Int? {
        guard buffer.count - base >= 2 else { return nil }
        let second = buffer[base + 1]

        switch second {
        case 0x37: // ESC 7 save cursor
            screen.saveCursor()
            return 2
        case 0x38: // ESC 8 restore cursor
            screen.restoreCursor()
            return 2
        case 0x63: // ESC c reset
            screen.clearDisplay()
            return 2
        case 0x5B: // CSI
            return processCSI(at: base)
        case 0x5D: // OSC
            return processOSC(at: base)
        case 0x50, 0x5E, 0x5F: // DCS, PM, APC
            return processUntilST(prefix: 2, at: base)
        case 0x1B: // ESC ESC -> ESC byte
            screen.writeScalar(Unicode.Scalar(0x1B)!)
            return 2
        default:
            // Unknown ESC x; consume both.
            return 2
        }
    }

    private func processCSI(at base: Int) -> Int? {
        let start = base + 2
        guard start < buffer.count else { return nil }
        guard let end = buffer[start...].firstIndex(where: { (0x40...0x7E).contains($0) }) else { return nil }
        let command = buffer[end]
        let params = [UInt8](buffer[start..<end])
        let isPrivate = params.first == 0x3F
        let ints = isPrivate ? parseParams(Data(params.dropFirst())) : parseParams(Data(params))

        switch command {
        case 0x41: screen.moveCursorUp(ints.first ?? 1)
        case 0x42: screen.moveCursorDown(ints.first ?? 1)
        case 0x43: screen.moveCursorRight(ints.first ?? 1)
        case 0x44: screen.moveCursorLeft(ints.first ?? 1)
        case 0x45: // CNL
            screen.moveCursorDown(ints.first ?? 1)
            screen.carriageReturn()
        case 0x46: // CPL
            screen.moveCursorUp(ints.first ?? 1)
            screen.carriageReturn()
        case 0x47: screen.moveCursorToColumn(ints.first ?? 1)
        case 0x48, 0x66: // CUP / HVP
            screen.setCursorFromOneBased(row: ints.at(0, default: 1), col: ints.at(1, default: 1))
        case 0x4A: // ED
            switch ints.first ?? 0 {
            case 0: screen.clearToEndOfScreen()
            case 1: screen.clearToStartOfScreen()
            case 2, 3: screen.clearDisplay()
            default: break
            }
        case 0x4B: // EL
            switch ints.first ?? 0 {
            case 0: screen.clearToEndOfLine()
            case 1: screen.clearToStartOfLine()
            case 2: screen.clearLine()
            default: break
            }
        case 0x4C: screen.insertLines(ints.first ?? 1)
        case 0x4D: screen.deleteLines(ints.first ?? 1)
        case 0x40: screen.insertCharacters(ints.first ?? 1)
        case 0x50: screen.deleteCharacters(ints.first ?? 1)
        case 0x58: screen.eraseCharacters(ints.first ?? 1)
        case 0x53: screen.scrollUp()
        case 0x54: screen.scrollDown()
        case 0x72: // DECSTBM
            screen.setScrollRegion(top: ints.at(0, default: 1), bottom: ints.at(1, default: screen.rows))
        case 0x6D: // SGR
            applySGR(ints)
        case 0x6E: // DSR / CPR request
            if ints.first == 6 {
                output(screen.cursorPositionReport())
            } else if ints.first == 5 {
                output(screen.statusReport())
            }
        case 0x63: // DA1; a private DA response is not another query.
            if !isPrivate { output(screen.deviceAttributes()) }
        default:
            break
        }
        if isPrivate && (command == 0x68 || command == 0x6C) {
            feedPrivateCSI(ints, mode: command, enabled: command == 0x68)
        }
        // `end` is an absolute buffer index; the consumed count is relative to `base`.
        return end + 1 - base
    }

    private func processOSC(at base: Int) -> Int? {
        var i = base + 2
        while i < buffer.count {
            let b = buffer[i]
            // Returned counts are relative to `base`.
            if b == 0x07 { return i + 1 - base }
            if b == 0x1B && i + 1 < buffer.count && buffer[i + 1] == 0x5C {
                return i + 2 - base
            }
            i += 1
        }
        return nil
    }

    private func processUntilST(prefix: Int, at base: Int) -> Int? {
        var i = base + prefix
        while i < buffer.count {
            if buffer[i] == 0x1B && i + 1 < buffer.count && buffer[i + 1] == 0x5C {
                return i + 2 - base
            }
            i += 1
        }
        return nil
    }

    private func applySGR(_ params: [Int]) {
        var i = 0
        while i < params.count {
            let p = params[i]
            switch p {
            case 0: screen.resetStyle()
            case 1: screen.setBold(true)
            case 2: screen.setDim(true)
            case 3: screen.setItalic(true)
            case 4: screen.setUnderline(true)
            case 7: screen.setInverse(true)
            case 22:
                screen.setBold(false)
                screen.setDim(false)
            case 23: screen.setItalic(false)
            case 24: screen.setUnderline(false)
            case 27: screen.setInverse(false)
            case 30...37: screen.setForeground(.indexed16(UInt8(p - 30)))
            case 40...47: screen.setBackground(.indexed16(UInt8(p - 40)))
            case 90...97: screen.setForeground(.indexed16(UInt8(p - 90 + 8)))
            case 100...107: screen.setBackground(.indexed16(UInt8(p - 100 + 8)))
            case 39: screen.setForeground(.default)
            case 49: screen.setBackground(.default)
            case 38 where i + 2 < params.count && params[i + 1] == 5:
                screen.setForeground(.indexed256(UInt8(params[i + 2])))
                i += 2
            case 48 where i + 2 < params.count && params[i + 1] == 5:
                screen.setBackground(.indexed256(UInt8(params[i + 2])))
                i += 2
            case 38 where i + 4 < params.count && params[i + 1] == 2:
                screen.setForeground(.trueColor(r: UInt8(params[i + 2]), g: UInt8(params[i + 3]), b: UInt8(params[i + 4])))
                i += 4
            case 48 where i + 4 < params.count && params[i + 1] == 2:
                screen.setBackground(.trueColor(r: UInt8(params[i + 2]), g: UInt8(params[i + 3]), b: UInt8(params[i + 4])))
                i += 4
            default:
                break
            }
            i += 1
        }
    }

    private func parseParams(_ data: Data) -> [Int] {
        var result = [Int]()
        var current: Int?
        func flush() {
            result.append(current ?? 0)
            current = nil
        }
        for b in data {
            if b == 0x3B { // ;
                flush()
            } else if b >= 0x30 && b <= 0x39 {
                current = (current ?? 0) * 10 + Int(b - 0x30)
            }
        }
        flush()
        return result
    }

    /// Feed private-mode CSI sequences such as `ESC[?1049h`.
    func feedPrivateCSI(_ params: [Int], mode: UInt8, enabled: Bool) {
        for p in params {
            switch p {
            case 1: screen.setApplicationCursor(enabled)
            case 7: screen.setAutoWrap(enabled)
            case 25: screen.setCursorVisible(enabled)
            case 1049: screen.useAlternateScreen(enabled)
            case 2004: screen.setBracketedPaste(enabled)
            default:
                break
            }
        }
        _ = mode
    }
}

private extension Array where Element == Int {
    func at(_ index: Int, default def: Int) -> Int {
        guard index < count else { return def }
        return self[index] == 0 ? def : self[index]
    }
}
