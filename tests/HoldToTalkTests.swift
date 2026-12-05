import Foundation

let holdToTalkTests: [(String, () throws -> Void)] = [
    ("testHoldBeginsAndFinishes", testHoldBeginsAndFinishes),
    ("testShortTapIsCancelled", testShortTapIsCancelled),
    ("testRepeatsAndStrayReleasesIgnored", testRepeatsAndStrayReleasesIgnored),
    ("testHotkeySpecParses", testHotkeySpecParses),
    ("testHotkeySpecRejects", testHotkeySpecRejects),
]

private let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

func testHoldBeginsAndFinishes() {
    var h = HoldToTalk()
    check(h.press(at: t0) == .begin, "press didn't begin")
    check(h.isHeld, "not held after press")
    check(h.release(at: t0.addingTimeInterval(0.3)) == .finish, "300 ms hold didn't finish")
    check(!h.isHeld, "still held after release")
    check(h.press(at: t0.addingTimeInterval(5)) == .begin, "second hold didn't begin")
    check(h.release(at: t0.addingTimeInterval(9)) == .finish, "long hold didn't finish")
}

func testShortTapIsCancelled() {
    var h = HoldToTalk()
    _ = h.press(at: t0)
    check(h.release(at: t0.addingTimeInterval(0.299)) == .cancel, "a 299 ms tap wasn't cancelled")
    check(!h.isHeld, "held after a tap")
    _ = h.press(at: t0.addingTimeInterval(1))
    check(h.release(at: t0.addingTimeInterval(1)) == .cancel, "a 0 ms tap wasn't cancelled")
}

func testRepeatsAndStrayReleasesIgnored() {
    var h = HoldToTalk()
    check(h.release(at: t0) == nil, "release without a press did something")
    _ = h.press(at: t0)
    // Key repeat sends more presses while held; the hold still counts from the first.
    check(h.press(at: t0.addingTimeInterval(0.2)) == nil, "repeat press began again")
    check(h.press(at: t0.addingTimeInterval(0.25)) == nil, "repeat press began again")
    check(h.release(at: t0.addingTimeInterval(0.35)) == .finish, "hold measured from a repeat, not the first press")
    check(h.release(at: t0.addingTimeInterval(0.4)) == nil, "double release did something")
}

func testHotkeySpecParses() {
    guard let d = HotkeySpec("ctrl+option+d") else { return check(false, "default hotkey didn't parse") }
    check(d.keyCode == 2, "D is key code 2, got \(d.keyCode)")
    check(d.modifiers == HotkeySpec.control | HotkeySpec.option, "modifiers \(d.modifiers)")
    check(d.display == "⌃⌥D", "display \(d.display)")

    check(HotkeySpec(" Cmd + Shift + Space ")?.keyCode == 49, "space")
    check(HotkeySpec("cmd+shift+space")?.modifiers == HotkeySpec.command | HotkeySpec.shift, "cmd+shift")
    check(HotkeySpec("control+alt+f5")?.keyCode == 0x60, "F5")
    check(HotkeySpec("⌃⌥+9")?.keyCode == 0x19, "symbols for modifiers: \(String(describing: HotkeySpec("⌃⌥+9")))")
    check(HotkeySpec("opt+cmd+k")?.display == "⌥⌘K", "display order: \(HotkeySpec("opt+cmd+k")?.display ?? "nil")")
}

func testHotkeySpecRejects() {
    check(HotkeySpec("d") == nil, "a bare key would steal typing")
    check(HotkeySpec("shift+d") == nil, "shift alone would steal capitals")
    check(HotkeySpec("ctrl+option") == nil, "no key")
    check(HotkeySpec("ctrl+option+d+e") == nil, "two keys")
    check(HotkeySpec("ctrl+hyper+d") == nil, "unknown modifier")
    check(HotkeySpec("ctrl+option+ü") == nil, "unknown key")
    check(HotkeySpec("") == nil, "empty")
}
