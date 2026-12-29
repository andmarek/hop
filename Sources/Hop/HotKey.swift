import AppKit
import Carbon.HIToolbox

enum Shortcut: String, CaseIterable {
    case optionSpace, controlSpace, commandShiftSpace, controlOptionSpace

    var label: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlSpace: return "⌃ Space"
        case .commandShiftSpace: return "⇧⌘ Space"
        case .controlOptionSpace: return "⌃⌥ Space"
        }
    }

    fileprivate var modifiers: Int {
        switch self {
        case .optionSpace: return optionKey
        case .controlSpace: return controlKey
        case .commandShiftSpace: return cmdKey | shiftKey
        case .controlOptionSpace: return controlKey | optionKey
        }
    }
}

/// System-wide shortcut. Carbon's API is old, but it needs no Accessibility permission.
final class HotKey {
    private var ref: EventHotKeyRef?
    private let onPress: () -> Void

    init(onPress: @escaping () -> Void) {
        self.onPress = onPress
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue().onPress()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    /// Returns false if the shortcut could not be registered.
    func register(_ shortcut: Shortcut) -> Bool {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        let id = EventHotKeyID(signature: 0x484F_5021, id: 1)
        return RegisterEventHotKey(UInt32(kVK_Space), UInt32(shortcut.modifiers), id,
                                   GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
