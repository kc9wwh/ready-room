import Carbon.HIToolbox
import Foundation

// COMMS's global hold-to-talk key. Carbon's RegisterEventHotKey reports both the press and the release and
// needs no Accessibility or Input Monitoring permission, unlike an event tap.

/// 'LCRS': tells this app's hot key apart in the shared handler.
private let hotkeySignature: OSType = 0x4C43_5253

@MainActor
final class GlobalHotkey {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    private(set) var spec: HotkeySpec?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Replaces any key registered before. False when macOS refuses, usually because another app has it.
    @discardableResult
    func register(_ spec: HotkeySpec) -> Bool {
        unregister()
        installHandler()
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(spec.keyCode, spec.modifiers, EventHotKeyID(signature: hotkeySignature, id: 1),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        hotKey = ref
        self.spec = spec
        return true
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        spec = nil
    }

    private func installHandler() {
        guard handler == nil else { return }
        var types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let me = Unmanaged.passUnretained(self).toOpaque()
        // Carbon calls this on the main thread, from the application's event target.
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let read = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                         nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard read == noErr, id.signature == hotkeySignature else { return OSStatus(eventNotHandledErr) }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let hotkey = Unmanaged<GlobalHotkey>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated { pressed ? hotkey.onPress?() : hotkey.onRelease?() }
            return noErr
        }, types.count, &types, me, &handler)
    }
}
