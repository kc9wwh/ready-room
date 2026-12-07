import Foundation

/// Representative terminal content for offline renders. No process or shell is started.
enum TerminalDemo {
    static func representativeScreen() -> TerminalScreen {
        let screen = TerminalScreen(cols: 96, rows: 32)
        load(screen)
        return screen
    }

    static func load(_ screen: TerminalScreen) {
        let parser = TerminalParser(screen: screen) { _ in }
        let lines = [
            "\u{001B}[1;32mready-room\u{001B}[0m \u{001B}[1;34m~\u{001B}[0m % \u{001B}[1mgit status\u{001B}[0m",
            "On branch feat/quick-access",
            "Your branch is up to date with 'origin/feat/quick-access'.",
            "",
            "Changes to be committed:",
            "  (use \"git restore --staged <file>...\" to unstage)",
            "\t\u{001B}[32mnew file:   Sources/TerminalKeys.swift\u{001B}[0m",
            "\t\u{001B}[32mnew file:   Sources/TerminalGeometry.swift\u{001B}[0m",
            "",
            // An oh-my-posh style prompt segment: inverted Powerline notch, colored pills, and Powerline arrows.
            " \u{001B}[7m\u{001B}[38;5;39m\u{E0B0}\u{001B}[27m\u{001B}[48;5;39m \u{001B}[38;5;232mready-room \u{001B}[48;5;156m\u{001B}[38;5;39m\u{E0B0}\u{001B}[38;5;232m \u{E0A0} feat/quick-access 1 \u{001B}[0m\u{001B}[38;5;156m\u{E0B0}\u{001B}[0m",
            "\u{001B}[1;32mready-room\u{001B}[0m \u{001B}[1;34m~\u{001B}[0m % ",
        ]
        parser.feed(Data(lines.joined(separator: "\r\n").utf8))
        screen.setCursorVisible(true)
    }
}
