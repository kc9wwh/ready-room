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

    /// A `fleetctl gitops` dry run that names its window and reports its exit through shell integration,
    /// so the bottom bar reads "GITOPS DRY RUN · EXIT 0".
    static func loadGitopsDryRun(_ screen: TerminalScreen) {
        let parser = TerminalParser(screen: screen) { _ in }
        let prompt = "\u{001B}[36m~/repos/it-and-security \u{001B}[35mmain \u{001B}[32m❯\u{001B}[0m "
        func tag(_ mark: String, _ color: Int, _ text: String) -> String {
            "\u{001B}[\(color)m\(mark)\u{001B}[0m\(text)"
        }
        let lines = [
            prompt + "git pull --ff-only",
            "Updating 4c1e2a9..b81f03d",
            "Fast-forward",
            " fleets/workstations.yml                  | 14 \u{001B}[32m+++++++++\u{001B}[31m-----\u{001B}[0m",
            " lib/macos/policies/filevault-escrow.yml  | 22 \u{001B}[32m++++++++++++++++++++++\u{001B}[0m",
            " 2 files changed, 31 insertions(+), 5 deletions(-)",
            "",
            prompt + "fleetctl gitops -f default.yml \\",
            "    -f fleets/workstations.yml -f fleets/servers.yml --dry-run",
            "\u{001B}]2;gitops dry run\u{0007}" + tag("[+]", 32, " would've applied certificate authorities"),
            tag("[+]", 32, " would've created 2 labels"),
            tag("[+]", 32, " would've updated 5 labels"),
            tag("[+]", 32, " would've applied fleet config"),
            tag("[+]", 32, " would've applied MDM profiles"),
            tag("[+]", 32, " would've applied 31 policies for fleet Workstations"),
            tag("[+]", 32, " would've applied 12 reports for fleet Workstations"),
            tag("[+]", 32, " would've applied 9 software packages for fleet Workstations"),
            tag("[-]", 31, " would've deleted report Legacy USB audit"),
            tag("[+]", 32, " would've applied 6 policies for fleet Servers"),
            tag("[!]", 33, " gitops dry run succeeded"),
            "",
            "\u{001B}]133;D;0\u{0007}" + prompt,
        ]
        parser.feed(Data(lines.joined(separator: "\r\n").utf8))
        screen.setCursorVisible(true)
    }
}
