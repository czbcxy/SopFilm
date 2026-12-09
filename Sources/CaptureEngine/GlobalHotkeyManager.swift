import Carbon.HIToolbox
import Foundation

/// Registers a system-wide Carbon global hotkey (`⌥⇧R`) to toggle SopFilm recording
/// regardless of which application currently has focus.
public final class GlobalHotkeyManager: @unchecked Sendable {

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let onTrigger: @Sendable () -> Void

    public init(onTrigger: @escaping @Sendable () -> Void) {
        self.onTrigger = onTrigger
    }

    deinit {
        unregister()
    }

    /// Registers `⌥⇧R` (Option + Shift + R, ANSI keyCode 15).
    @discardableResult
    public func registerOptionShiftR() -> Bool {
        unregister()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                manager.onTrigger()
                return noErr
            },
            1,
            &eventType,
            userData,
            &handlerRef
        )
        guard status == noErr else { return false }

        let hotKeyID = EventHotKeyID(signature: OSType(0x534F5046), id: 1) // 'SOPF'
        let modifiers = UInt32(optionKey | shiftKey)
        let keyCode = UInt32(kVK_ANSI_R)

        let regStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        return regStatus == noErr
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }
}
