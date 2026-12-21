import Foundation

// The level rule every grow-out window shares (FlyoutWindow, CommsSidePanelWindow): floating while it has the
// keyboard or while its owner asks it to float without it, otherwise on the desktop. Pure, so tests/run.sh can
// test it; each window maps the choice to its NSWindow.Level and applies it.
// See .claude/skills/lcars-overlay-windows/SKILL.md.

/// Whether opening a flyout closes the flyout currently using the shared slot. Stacked panes opt out.
enum FlyoutSlot {
    static func displacesCurrent(exclusive: Bool) -> Bool { exclusive }
}

/// Where an overlay window sits: on the desktop (`desktopOverlayLevel`) or over other apps (`.floating`).
enum OverlayLevel: Equatable {
    case desktop, floating

    /// What a window should do now.
    struct Decision: Equatable {
        /// The level it should be at (its current one while it holds).
        let level: OverlayLevel
        /// Order it front: it has just started floating while it's out.
        let raise: Bool
    }

    /// - Parameters:
    ///   - focused: Ready Room is the active app and the window has the keyboard.
    ///   - floats: its owner asks it to float without the keyboard.
    ///   - shown: it's out (open, or revealed and on screen), as opposed to closing or hidden.
    ///   - visible: it's ordered in, a close in progress included.
    ///   - current: the level it's at now.
    /// Whether an overlay holds the focus: Ready Room is active and the window has the keyboard or is
    /// presenting a modal panel (an open/save dialog) that temporarily took it.
    static func isFocused(appActive: Bool, isKeyWindow: Bool, presentingModal: Bool) -> Bool {
        appActive && (isKeyWindow || presentingModal)
    }

    static func decide(focused: Bool, floats: Bool, shown: Bool, visible: Bool, current: OverlayLevel) -> Decision {
        let wanted: OverlayLevel = focused || floats ? .floating : .desktop
        // While it shrinks or clips away it stays where it is, so the close isn't hidden behind other windows.
        if !shown && visible && wanted != .floating { return Decision(level: current, raise: false) }
        return Decision(level: wanted, raise: shown && wanted == .floating && current != .floating)
    }
}
