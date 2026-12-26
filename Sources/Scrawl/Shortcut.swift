import AppKit
import Carbon.HIToolbox

/// A key plus modifiers, identified by physical key code so it survives layout changes.
struct Shortcut: Codable, Hashable {
    var keyCode: UInt16
    var modifiers: UInt

    static let relevantFlags: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
    static let defaultToggle = Shortcut(kVK_ANSI_D, [.option, .shift])

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(Self.relevantFlags).rawValue
    }

    init(_ keyCode: Int, _ modifiers: NSEvent.ModifierFlags = []) {
        self.init(keyCode: UInt16(keyCode), modifiers: modifiers)
    }

    init(event: NSEvent) {
        self.init(keyCode: event.keyCode, modifiers: event.modifierFlags)
    }

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var hasCommandLikeModifier: Bool {
        !flags.intersection([.command, .option, .control]).isEmpty
    }

    var carbonModifiers: UInt32 {
        var result = 0
        if flags.contains(.command) { result |= cmdKey }
        if flags.contains(.option) { result |= optionKey }
        if flags.contains(.control) { result |= controlKey }
        if flags.contains(.shift) { result |= shiftKey }
        return UInt32(result)
    }

    var modifierSymbols: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s
    }

    var keyName: String { Self.name(for: keyCode) }
    var displayString: String { modifierSymbols + keyName }

    /// Used only to display the shortcut next to a menu item.
    var menuKeyEquivalent: String? {
        let name = keyName
        return name.count == 1 ? name.lowercased() : nil
    }

    static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        functionKeys[keyCode] != nil
    }

    static func name(for keyCode: UInt16) -> String {
        if let name = specialKeys[keyCode] ?? functionKeys[keyCode] { return name }
        return layoutName(for: keyCode) ?? "Key \(keyCode)"
    }

    private static let functionKeys: [UInt16: String] = Dictionary(uniqueKeysWithValues: [
        (kVK_F1, "F1"), (kVK_F2, "F2"), (kVK_F3, "F3"), (kVK_F4, "F4"), (kVK_F5, "F5"),
        (kVK_F6, "F6"), (kVK_F7, "F7"), (kVK_F8, "F8"), (kVK_F9, "F9"), (kVK_F10, "F10"),
        (kVK_F11, "F11"), (kVK_F12, "F12"), (kVK_F13, "F13"), (kVK_F14, "F14"), (kVK_F15, "F15"),
        (kVK_F16, "F16"), (kVK_F17, "F17"), (kVK_F18, "F18"), (kVK_F19, "F19"), (kVK_F20, "F20"),
    ].map { (UInt16($0.0), $0.1) })

    private static let specialKeys: [UInt16: String] = Dictionary(uniqueKeysWithValues: [
        (kVK_Space, "Space"), (kVK_Return, "↩"), (kVK_ANSI_KeypadEnter, "⌤"), (kVK_Tab, "⇥"),
        (kVK_Delete, "⌫"), (kVK_ForwardDelete, "⌦"), (kVK_Escape, "Esc"),
        (kVK_LeftArrow, "←"), (kVK_RightArrow, "→"), (kVK_UpArrow, "↑"), (kVK_DownArrow, "↓"),
        (kVK_Home, "↖"), (kVK_End, "↘"), (kVK_PageUp, "⇞"), (kVK_PageDown, "⇟"),
    ].map { (UInt16($0.0), $0.1) })

    private static func layoutName(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, 4, &length, &chars
            )
        }
        guard status == noErr, length > 0 else { return nil }
        let name = String(utf16CodeUnits: chars, count: length).uppercased()
        return name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : name
    }
}
