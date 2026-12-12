import Cocoa
import Carbon

extension HotkeyPreset {
    var carbonKeyCode: UInt32 {
        switch self {
        case .optionSpace, .controlSpace, .cmdShiftSpace, .ctrlOptionSpace:
            return UInt32(kVK_Space)
        case .optionD:
            return UInt32(kVK_ANSI_D)
        case .f5:
            return UInt32(kVK_F5)
        }
    }

    var carbonModifiers: UInt32 {
        switch self {
        case .optionSpace: return UInt32(optionKey)
        case .controlSpace: return UInt32(controlKey)
        case .optionD: return UInt32(optionKey)
        case .cmdShiftSpace: return UInt32(cmdKey | shiftKey)
        case .ctrlOptionSpace: return UInt32(controlKey | optionKey)
        case .f5: return 0
        }
    }
}

final class HotkeyManager {
    static let shared = HotkeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var callback: (() -> Void)?

    private init() {}

    @discardableResult
    func register(preset: HotkeyPreset, onTrigger: @escaping () -> Void) -> Bool {
        unregister()
        self.callback = onTrigger

        if eventHandlerRef == nil {
            var eventSpec = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            let handler: EventHandlerUPP = { _, _, _ -> OSStatus in
                DispatchQueue.main.async {
                    HotkeyManager.shared.callback?()
                }
                return noErr
            }
            let installStatus = InstallEventHandler(
                GetApplicationEventTarget(),
                handler,
                1,
                &eventSpec,
                nil,
                &eventHandlerRef
            )
            if installStatus != noErr {
                return false
            }
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x54415352), id: 1)
        let regStatus = RegisterEventHotKey(
            preset.carbonKeyCode,
            preset.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        return regStatus == noErr
    }

    func unregister() {
        if let hk = hotKeyRef {
            UnregisterEventHotKey(hk)
            hotKeyRef = nil
        }
    }

    func teardown() {
        unregister()
        if let eh = eventHandlerRef {
            RemoveEventHandler(eh)
            eventHandlerRef = nil
        }
    }
}
