import Foundation

/// When the COMMS side panel floats over the app in front. It never takes the keyboard when it shows, so at
/// desktop level it would open behind that app. It floats while she's live, and for a linger after her turn ends
/// or after it opens while she's idle, so a reply or a fault can be read before it drops back to the desktop.
/// The linger is `dax.autoCloseSeconds` (0: none). CommsController owns the deadline and re-checks when it passes.
enum CommsSidePanelFloat {
    /// Whether it floats now. `isOpen`: the panel is shown; a hidden panel never floats.
    static func floats(state: CommsState, isOpen: Bool, lingerUntil: Date?, now: Date) -> Bool {
        guard isOpen else { return false }
        if state.isLive { return true }
        guard let until = lingerUntil else { return false }
        return now < until
    }

    /// Whether a change starts the linger: the panel came out while she's idle, or her state moved to an idle one
    /// (standby, needs approval, a fault) while it's out. A repeat with nothing changed, as on a move, doesn't.
    static func startsLinger(wasOpen: Bool, isOpen: Bool, previous: CommsState, state: CommsState) -> Bool {
        guard isOpen, !state.isLive else { return false }
        return !wasOpen || previous != state
    }

    /// Same floating and linger rules for the debrief display.
    static func debriefFloats(isOpen: Bool, state: DebriefState, lingerUntil: Date?, now: Date) -> Bool {
        guard isOpen else { return false }
        if state.isLive { return true }
        guard let until = lingerUntil else { return false }
        return now < until
    }

    static func debriefStartsLinger(wasOpen: Bool, isOpen: Bool, previous: DebriefState, state: DebriefState) -> Bool {
        guard isOpen, !state.isLive else { return false }
        return !wasOpen || previous != state
    }

    /// The Dax ops sub-panel floats while it's open and either an approval is pending or its linger runs.
    static func opsPanelFloats(isOpen: Bool, hasPendingApprovals: Bool, lingerUntil: Date?, now: Date) -> Bool {
        guard isOpen else { return false }
        if hasPendingApprovals { return true }
        guard let until = lingerUntil else { return false }
        return now < until
    }

    /// A change starts the ops panel's linger when it opens idle, an approval resolves, or its content updates.
    static func opsPanelStartsLinger(wasOpen: Bool, isOpen: Bool, hadApprovals: Bool, hasApprovals: Bool,
                                    payloadChanged: Bool) -> Bool {
        guard isOpen, !hasApprovals else { return false }
        return !wasOpen || hadApprovals || payloadChanged
    }

    /// Whether the ops panel may open itself: never over a QUICK pane (Slack, Messages or the TUI) that's out,
    /// since opening takes the left slot and closes it. Its LOG pill and EXPAND bring the content back after.
    static func opsPanelMayAutoOpen(slackOpen: Bool, txtOpen: Bool, tuiOpen: Bool) -> Bool {
        !slackOpen && !txtOpen && !tuiOpen
    }

    /// Whether the side panel floats with its pair: any of them floats, or the pinned TUI stays above other apps.
    static func pairFloats(sideFloats: Bool, debriefFloats: Bool, opsFloats: Bool, focusFloats: Bool,
                           terminalPinned: Bool) -> Bool {
        sideFloats || debriefFloats || opsFloats || focusFloats || terminalPinned
    }
}
