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
        case 0x44: // ESC D index
            screen.lineFeed()
            return 2
        case 0x45: // ESC E next line
            screen.carriageReturn()
            screen.lineFeed()
            return 2
        case 0x4D: // ESC M reverse index
            screen.reverseIndex()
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
        case 0x20...0x2F: // nF sequences such as ESC ( B or ESC ) 0
            var i = base + 2
            while i < buffer.count && (0x20...0x2F).contains(buffer[i]) { i += 1 }
            guard i < buffer.count else { return nil }
            return i + 1 - base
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
        let rawBody = [UInt8](buffer[start..<end])
        var idx = 0
        var prefix: UInt8?
        if idx < rawBody.count && (0x3C...0x3F).contains(rawBody[idx]) {
            prefix = rawBody[idx]
            idx += 1
        }
        var paramEnd = idx
        while paramEnd < rawBody.count && (0x30...0x3B).contains(rawBody[paramEnd]) {
            paramEnd += 1
        }
        let paramBytes = Data(rawBody[idx..<paramEnd])
        let intermediates = rawBody[paramEnd..<rawBody.count]
        let ints = parseParams(paramBytes)

        if prefix == nil && intermediates.isEmpty {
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
                case 2: screen.clearDisplay()
                case 3:
                    screen.clearDisplay()
                    screen.clearScrollback()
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
            case 0x53: // SU
                for _ in 0..<max(1, ints.first ?? 1) { screen.scrollUp() }
            case 0x54: // SD
                for _ in 0..<max(1, ints.first ?? 1) { screen.scrollDown() }
            case 0x62: screen.repeatLastScalar(ints.first ?? 1)
            case 0x64: screen.setRowFromOneBased(ints.first ?? 1)
            case 0x72: // DECSTBM
                screen.setScrollRegion(top: ints.at(0, default: 1), bottom: ints.at(1, default: screen.rows))
            case 0x73: screen.saveCursor()
            case 0x75: screen.restoreCursor()
            case 0x6D: // SGR
                applySGR(paramBytes: paramBytes)
            case 0x6E: // DSR / CPR request
                if ints.first == 6 {
                    output(screen.cursorPositionReport())
                } else if ints.first == 5 {
                    output(screen.statusReport())
                }
            case 0x63: // DA1
                output(screen.deviceAttributes())
            default:
                break
            }
        } else if prefix == 0x3F && intermediates.isEmpty && (command == 0x68 || command == 0x6C) {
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
            if b == 0x07 {
                applyOSC(buffer[(base + 2)..<i])
                return i + 1 - base
            }
            if b == 0x1B && i + 1 < buffer.count && buffer[i + 1] == 0x5C {
                applyOSC(buffer[(base + 2)..<i])
                return i + 2 - base
            }
            i += 1
        }
        return nil
    }

    /// OSC 0 names both the icon and the window; OSC 2 names the window alone. OSC 133;D;<code> is shell
    /// integration's last exit status. The rest (colors, cwd, clipboard and so on) are consumed silently.
    private func applyOSC(_ payload: ArraySlice<UInt8>) {
        guard let separator = payload.firstIndex(of: 0x3B) else { return }
        let command = String(decoding: payload[payload.startIndex..<separator], as: UTF8.self)
        if command == "133" {
            let fields = String(decoding: payload[(separator + 1)...], as: UTF8.self).split(separator: ";")
            if fields.count >= 2, fields[0] == "D", let code = Int(fields[1]) { screen.setLastExitStatus(code) }
            return
        }
        guard command == "0" || command == "2" else { return }
        let raw = String(decoding: payload[(separator + 1)...], as: UTF8.self)
        let clean = raw.filter { !$0.unicodeScalars.contains { $0.properties.generalCategory == .control } }
        screen.setTitle(clean.trimmingCharacters(in: .whitespaces))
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

    private func applySGR(paramBytes: Data) {
        let tokens = paramBytes.split(separator: 0x3B, omittingEmptySubsequences: false)
        var i = 0
        while i < tokens.count {
            let token = tokens[i]
            if token.contains(0x3A) {
                applyColonSGR(token)
                i += 1
                continue
            }
            let p = parseUnsignedInt(token) ?? 0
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
            case 38 where i + 2 < tokens.count && parseUnsignedInt(tokens[i + 1]) == 5:
                if let idx = parseUnsignedInt(tokens[i + 2]) {
                    screen.setForeground(.indexed256(UInt8(clamping: idx)))
                }
                i += 2
            case 48 where i + 2 < tokens.count && parseUnsignedInt(tokens[i + 1]) == 5:
                if let idx = parseUnsignedInt(tokens[i + 2]) {
                    screen.setBackground(.indexed256(UInt8(clamping: idx)))
                }
                i += 2
            case 38 where i + 4 < tokens.count && parseUnsignedInt(tokens[i + 1]) == 2:
                let r = UInt8(clamping: parseUnsignedInt(tokens[i + 2]) ?? 0)
                let g = UInt8(clamping: parseUnsignedInt(tokens[i + 3]) ?? 0)
                let b = UInt8(clamping: parseUnsignedInt(tokens[i + 4]) ?? 0)
                screen.setForeground(.trueColor(r: r, g: g, b: b))
                i += 4
            case 48 where i + 4 < tokens.count && parseUnsignedInt(tokens[i + 1]) == 2:
                let r = UInt8(clamping: parseUnsignedInt(tokens[i + 2]) ?? 0)
                let g = UInt8(clamping: parseUnsignedInt(tokens[i + 3]) ?? 0)
                let b = UInt8(clamping: parseUnsignedInt(tokens[i + 4]) ?? 0)
                screen.setBackground(.trueColor(r: r, g: g, b: b))
                i += 4
            default:
                break
            }
            i += 1
        }
    }

    private func applyColonSGR(_ token: Data.SubSequence) {
        let parts = token.split(separator: 0x3A, omittingEmptySubsequences: false).map(parseUnsignedInt)
        guard let head = parts.first ?? nil else { return }
        switch head {
        case 4:
            let style = parts.count > 1 ? (parts[1] ?? 0) : 1
            screen.setUnderline(style != 0)
        case 38, 48:
            guard parts.count >= 3, let kind = parts[1] else { return }
            let isFG = head == 38
            if kind == 5, let idx = parts[2] {
                let c = TerminalColor.indexed256(UInt8(clamping: idx))
                if isFG { screen.setForeground(c) } else { screen.setBackground(c) }
            } else if kind == 2 {
                let offset = parts.count >= 6 ? 3 : 2
                guard parts.count >= offset + 3 else { return }
                let r = UInt8(clamping: parts[offset] ?? 0)
                let g = UInt8(clamping: parts[offset + 1] ?? 0)
                let b = UInt8(clamping: parts[offset + 2] ?? 0)
                let c = TerminalColor.trueColor(r: r, g: g, b: b)
                if isFG { screen.setForeground(c) } else { screen.setBackground(c) }
            }
        default:
            break
        }
    }

    private func parseUnsignedInt(_ slice: Data.SubSequence) -> Int? {
        var val: Int?
        for b in slice where b >= 0x30 && b <= 0x39 {
            val = (val ?? 0) * 10 + Int(b - 0x30)
        }
        return val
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
            case 1000, 1002, 1003: screen.setMouseMode(p, enabled: enabled)
            case 1006: screen.setSGRMouse(enabled)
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
