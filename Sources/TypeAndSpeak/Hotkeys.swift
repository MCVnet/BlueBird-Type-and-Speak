import AppKit
import Carbon
import OSLog

@MainActor
final class Hotkeys {
    private static let log = Logger(subsystem: "de.mcvnet.bluebird.typeandspeak", category: "Hotkeys")
    private var handler: EventHandlerRef?
    private var references: [ShortcutAction: EventHotKeyRef] = [:]
    private let signature: OSType = 0x54595350
    var callback: ((ShortcutAction) -> Void)?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr else { return status }
            // Carbon delivers these events on the application's main event loop.
            return MainActor.assumeIsolated {
                let owner = Unmanaged<Hotkeys>.fromOpaque(context).takeUnretainedValue()
                guard id.signature == owner.signature, let shortcut = ShortcutAction(rawValue: id.id) else {
                    return OSStatus(eventNotHandledErr)
                }
                Hotkeys.log.notice("Received global shortcut \(shortcut.rawValue)")
                owner.callback?(shortcut)
                return noErr
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status != noErr { Self.log.error("Installing the shortcut handler failed, OSStatus \(status)") }
    }

    func register(_ binding: KeyBinding?, for shortcut: ShortcutAction, fallback: KeyBinding? = nil) -> Bool {
        if let old = references.removeValue(forKey: shortcut) { UnregisterEventHotKey(old) }
        guard let binding else { return true }
        guard handler != nil else { return false }
        let id = EventHotKeyID(signature: signature, id: shortcut.rawValue)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(binding.code, binding.modifiers, id, GetEventDispatcherTarget(),
                                        OptionBits(kEventHotKeyExclusive), &ref)
        if status == noErr, let ref {
            references[shortcut] = ref
            return true
        }
        Self.log.error("Registration failed for shortcut \(shortcut.rawValue), OSStatus \(status)")
        if let fallback { _ = register(fallback, for: shortcut) }
        return false
    }

    func stop() {
        for ref in references.values { UnregisterEventHotKey(ref) }
        references.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

extension KeyBinding {
    init(event: NSEvent) {
        let flags = event.modifierFlags
        code = UInt32(event.keyCode)
        modifiers = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
    }

    var safe: Bool {
        modifiers & UInt32(cmdKey | optionKey | controlKey) != 0
            && ![54, 55, 56, 57, 58, 59, 60, 61, 62, 63].contains(code)
    }

    var display: String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        let names: [UInt32: String] = [36: "↩", 48: "⇥", 49: "Leertaste", 51: "⌫", 53: "Esc",
                                      123: "←", 124: "→", 125: "↓", 126: "↑"]
        return result + (names[code] ?? keyboardLabel() ?? "Taste \(code)")
    }

    private func keyboardLabel() -> String? {
        let source = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        guard let value = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(value).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        var state: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 8)
        let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0,
                                    UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                    &state, characters.count, &length, &characters)
        guard status == noErr, length > 0 else { return nil }
        let name = String(decoding: characters.prefix(length), as: UTF16.self)
        guard name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return name.uppercased()
    }
}
