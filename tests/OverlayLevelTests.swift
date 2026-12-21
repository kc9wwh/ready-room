let overlayLevelTests: [(String, () throws -> Void)] = [
    ("testOverlayLevelFloatsWhileFocusedOrAsked", testOverlayLevelFloatsWhileFocusedOrAsked),
    ("testOverlayLevelHoldsWhileClosing", testOverlayLevelHoldsWhileClosing),
    ("testOverlayLevelRaisesOnlyWhenFloatingStarts", testOverlayLevelRaisesOnlyWhenFloatingStarts),
    ("testOverlayLevelDropsOnceHidden", testOverlayLevelDropsOnceHidden),
    ("testPinnedTerminalFloatsWhileUnfocused", testPinnedTerminalFloatsWhileUnfocused),
    ("testSharedSlotLeavesOtherPanesOpen", testSharedSlotLeavesOtherPanesOpen),
    ("testOverlayLevelFocusHoldsWhilePresentingModal", testOverlayLevelFocusHoldsWhilePresentingModal),
]

private typealias D = OverlayLevel.Decision

func testOverlayLevelFocusHoldsWhilePresentingModal() {
    check(OverlayLevel.isFocused(appActive: true, isKeyWindow: true, presentingModal: false),
          "active and key: focused")
    check(OverlayLevel.isFocused(appActive: true, isKeyWindow: false, presentingModal: true),
          "active while its modal panel has the keyboard: still focused")
    check(!OverlayLevel.isFocused(appActive: true, isKeyWindow: false, presentingModal: false),
          "active, neither key nor presenting: not focused")
    check(!OverlayLevel.isFocused(appActive: false, isKeyWindow: true, presentingModal: true),
          "another app active: not focused even with a modal panel")
}

func testSharedSlotLeavesOtherPanesOpen() {
    check(FlyoutSlot.displacesCurrent(exclusive: true), "ordinary flyouts still replace one another")
    check(!FlyoutSlot.displacesCurrent(exclusive: false), "Slack and the TUI stack instead of displacing each other")
}

func testOverlayLevelFloatsWhileFocusedOrAsked() {
    let open = { (focused: Bool, floats: Bool) in
        OverlayLevel.decide(focused: focused, floats: floats, shown: true, visible: true, current: .desktop).level
    }
    check(open(true, false) == .floating, "focused: floating")
    check(open(false, true) == .floating, "asked to float without focus: floating")
    check(open(true, true) == .floating, "both: floating")
    check(open(false, false) == .desktop, "neither: desktop")
    check(OverlayLevel.decide(focused: false, floats: false, shown: true, visible: true, current: .floating)
          == D(level: .desktop, raise: false), "lost focus while open: drops, no raise")
}

func testOverlayLevelHoldsWhileClosing() {
    // Shrinking or clipping away (no longer shown, still on screen): it keeps its level, so the animation isn't
    // hidden behind other windows.
    check(OverlayLevel.decide(focused: false, floats: false, shown: false, visible: true, current: .floating)
          == D(level: .floating, raise: false), "closing: holds floating")
    check(OverlayLevel.decide(focused: false, floats: false, shown: false, visible: true, current: .desktop)
          == D(level: .desktop, raise: false), "closing: holds desktop")
    // Asked to float while closing: it may go up, but isn't raised, since it's on its way out.
    check(OverlayLevel.decide(focused: false, floats: true, shown: false, visible: true, current: .desktop)
          == D(level: .floating, raise: false), "closing, floats: up without a raise")
}

func testOverlayLevelRaisesOnlyWhenFloatingStarts() {
    check(OverlayLevel.decide(focused: false, floats: true, shown: true, visible: true, current: .desktop)
          == D(level: .floating, raise: true), "starts floating while open: raised once")
    check(OverlayLevel.decide(focused: true, floats: false, shown: true, visible: true, current: .desktop)
          == D(level: .floating, raise: true), "focused while open: raised")
    check(OverlayLevel.decide(focused: false, floats: true, shown: true, visible: true, current: .floating)
          == D(level: .floating, raise: false), "already floating: no raise, so a repeat never lifts it again")
    check(OverlayLevel.decide(focused: false, floats: true, shown: false, visible: false, current: .desktop)
          == D(level: .floating, raise: false), "not shown: never raised")
}

func testOverlayLevelDropsOnceHidden() {
    // After orderOut: nothing to hold for, so it goes back to the desktop level for next time.
    check(OverlayLevel.decide(focused: false, floats: false, shown: false, visible: false, current: .floating)
          == D(level: .desktop, raise: false), "ordered out: back to desktop")
    check(OverlayLevel.decide(focused: false, floats: false, shown: false, visible: false, current: .desktop)
          == D(level: .desktop, raise: false), "ordered out at desktop: stays")
}

func testPinnedTerminalFloatsWhileUnfocused() {
    // Pinning passes floats: true, so the TUI stays in front after focus moves to another app.
    check(OverlayLevel.decide(focused: false, floats: true, shown: true, visible: true, current: .desktop)
          == D(level: .floating, raise: true), "pinned, unfocused: floats and raises")
    check(OverlayLevel.decide(focused: false, floats: true, shown: true, visible: true, current: .floating)
          == D(level: .floating, raise: false), "pinned: stays floating without a repeat raise")
    // Unpinned and unfocused, it drops back to the desktop.
    check(OverlayLevel.decide(focused: false, floats: false, shown: true, visible: true, current: .floating)
          == D(level: .desktop, raise: false), "unpinned, unfocused: drops to desktop")
}
