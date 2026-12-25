import AppKit
import Carbon.HIToolbox

/// A key with at least Control, Option or Command
struct Shortcut: Codable, Equatable {
    let key: UInt32
    /// NSEvent.ModifierFlags, only the four below
    let flags: UInt
    /// The key as it was when the person pressed it, such as "L"
    let name: String

    static let used: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    /// Nil without Control, Option or Command: the key alone is needed for typing.
    init?(_ event: NSEvent) {
        self.init(key: event.keyCode, flags: event.modifierFlags, characters: event.charactersIgnoringModifiers ?? "")
    }

    init?(key: UInt16, flags: NSEvent.ModifierFlags, characters: String) {
        let flags = flags.intersection(Self.used)
        guard !flags.isDisjoint(with: [.control, .option, .command]), let name = Self.name(key, characters) else { return nil }
        self.key = UInt32(key); self.flags = flags.rawValue; self.name = name
    }

    /// "⌥⌘L", in the order macOS menus use
    var text: String {
        let flags = NSEvent.ModifierFlags(rawValue: flags)
        return (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + name
    }

    /// For VoiceOver: "Option Command L"
    var spoken: String {
        let flags = NSEvent.ModifierFlags(rawValue: flags)
        return [flags.contains(.control) ? "Control" : nil, flags.contains(.option) ? "Option" : nil,
                flags.contains(.shift) ? "Shift" : nil, flags.contains(.command) ? "Command" : nil, name].compactMap(\.self).joined(separator: " ")
    }

    var carbon: UInt32 {
        let flags = NSEvent.ModifierFlags(rawValue: flags)
        return (flags.contains(.control) ? UInt32(controlKey) : 0) | (flags.contains(.option) ? UInt32(optionKey) : 0)
            | (flags.contains(.shift) ? UInt32(shiftKey) : 0) | (flags.contains(.command) ? UInt32(cmdKey) : 0)
    }

    private static let named: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"
    ]

    private static func name(_ key: UInt16, _ characters: String) -> String? {
        if let name = named[Int(key)] { return name }
        let text = characters.uppercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return text.isEmpty ? nil : text
    }

    /// macOS uses this one itself, such as ⌘Space. Registering it would seem to work and then do nothing.
    var takenByMac: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains {
            $0[kHISymbolicHotKeyEnabled] as? Bool == true && ($0[kHISymbolicHotKeyCode] as? Int).map(UInt32.init) == key
                && ($0[kHISymbolicHotKeyModifiers] as? Int).map { UInt32($0) & UInt32(controlKey | optionKey | shiftKey | cmdKey) } == carbon
        }
    }
}

/// Listens for one shortcut in every app. This needs no permission from the person.
@MainActor final class HotKey {
    static let shared = HotKey()
    var pressed: () -> Void = {}
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// False when macOS or another app already uses it. Then nothing is listened for.
    @discardableResult func use(_ shortcut: Shortcut?) -> Bool {
        if let key { UnregisterEventHotKey(key) }
        key = nil
        guard let shortcut else { return true }
        guard !shortcut.takenByMac else { return false }
        if handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
                MainActor.assumeIsolated { HotKey.shared.pressed() }
                return noErr
            }, 1, &kind, nil, &handler)
        }
        let id = EventHotKeyID(signature: 0x4C_4D_54_59, id: 1) // "LMTY"
        return RegisterEventHotKey(shortcut.key, shortcut.carbon, id, GetEventDispatcherTarget(), OptionBits(kEventHotKeyExclusive), &key) == noErr
    }
}
