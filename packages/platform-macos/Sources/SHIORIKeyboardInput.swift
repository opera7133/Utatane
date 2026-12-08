import AppKit
import Carbon.HIToolbox

public struct SHIORIKeyboardInput {
    private var repeatCounts: [UInt16: Int] = [:]

    public init() {}

    public mutating func keyDown(_ event: NSEvent, scope: Int = 0) -> [Int: String] {
        let keyCode = event.keyCode
        let characters = event.charactersIgnoringModifiers ?? ""
        let key = Self.specialKeys[Int(keyCode)]
        let name = key?.name ?? characters
        let virtualKey = Self.virtualKey(for: event)
        let count = event.isARepeat ? repeatCounts[keyCode, default: 1] + 1 : 1
        repeatCounts[keyCode] = count

        let modifiers = [
            event.modifierFlags.contains(.control) ? "ctrl" : nil,
            event.modifierFlags.contains(.option) ? "alt" : nil,
            event.modifierFlags.contains(.shift) ? "shift" : nil,
            event.modifierFlags.contains(.command) ? "win" : nil
        ].compactMap(\.self).joined(separator: ",")
        return [0: name, 1: String(virtualKey), 2: String(count), 3: String(scope), 4: modifiers]
    }

    public static func virtualKey(for event: NSEvent) -> Int {
        let keyCode = Int(event.keyCode)
        if let modifier = modifierKeys[keyCode] {
            return modifier.key
        }
        if let key = specialKeys[keyCode] {
            return key.virtualKey
        }
        let characters = event.charactersIgnoringModifiers ?? ""
        let characterCode = characters.uppercased().utf8.first.flatMap { code -> Int? in
            if characters.utf8.count == 1, (48 ... 57).contains(code) || (65 ... 90).contains(code) {
                return Int(code)
            }
            return nil
        }
        return characterCode ?? punctuationKeys[characters] ?? 0
    }

    public static func modifierIsPressed(for event: NSEvent, wasPressed: Bool) -> Bool? {
        guard let modifier = modifierKeys[Int(event.keyCode)] else { return nil }
        guard event.modifierFlags.contains(modifier.mask) else { return false }
        if let deviceMask = modifier.deviceMask {
            // IOKit's device-dependent flags distinguish either side of Shift and Control.
            let sideFlags = event.modifierFlags.rawValue & 0x2007
            if sideFlags != 0 {
                return sideFlags & deviceMask != 0
            }
            return !wasPressed
        }
        return true
    }

    static func bindingCodes(for key: String) -> [Int] {
        let name = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.hasPrefix("vk:"), let code = Int(name.dropFirst(3)) {
            return validBindingCodes.contains(code) ? [code] : []
        }
        return bindingNames[name, default: []]
    }

    private static let modifierKeys: [Int: (key: Int, mask: NSEvent.ModifierFlags, deviceMask: UInt?)] = [
        kVK_Shift: (0xA0, .shift, 0x0002), kVK_RightShift: (0xA1, .shift, 0x0004),
        kVK_Control: (0xA2, .control, 0x0001), kVK_RightControl: (0xA3, .control, 0x2000),
        kVK_CapsLock: (0x14, .capsLock, nil)
    ]

    private static let bindingNames: [String: [Int]] = {
        var names = [
            "return": [0x0D], "up": [0x26], "down": [0x28], "left": [0x25], "right": [0x27],
            "shift": [0x10], "control": [0x11], "ctrl": [0x11], "capslock": [0x14],
            "shift-left": [0xA0], "shift-right": [0xA1], "control-left": [0xA2], "control-right": [0xA3],
            "*": [0x6A], "+": [0x6B]
        ]
        for (_, key) in specialKeys where key.virtualKey != 0x79 && key.virtualKey != 0x7A {
            if let name = key.name {
                names[name.lowercased()] = [key.virtualKey]
            }
        }
        for code in 65 ... 90 {
            names[String(UnicodeScalar(UInt8(code))).lowercased()] = [code]
        }
        for digit in 0 ... 9 {
            names[String(digit)] = [0x30 + digit, 0x60 + digit]
        }
        for (name, code) in punctuationKeys {
            names[name] = [code]
        }
        names["-"]?.append(0x6D)
        names["."]?.append(0x6E)
        names["/"]?.append(0x6F)
        return names
    }()

    private static let validBindingCodes = Set(bindingNames.values.flatMap(\.self))

    public mutating func keyUp(_ event: NSEvent) {
        repeatCounts.removeValue(forKey: event.keyCode)
    }

    public mutating func reset() {
        repeatCounts.removeAll()
    }

    private static let punctuationKeys = [
        ";": 0xBA, "=": 0xBB, ",": 0xBC, "-": 0xBD, ".": 0xBE, "/": 0xBF,
        "`": 0xC0, "[": 0xDB, "\\": 0xDC, "]": 0xDD, "'": 0xDE
    ]

    private static let specialKeys: [Int: (name: String?, virtualKey: Int)] = [
        kVK_Return: ("enter", 0x0D), kVK_Tab: ("tab", 0x09), kVK_Space: ("space", 0x20),
        kVK_Delete: ("backspace", 0x08), kVK_ForwardDelete: ("delete", 0x2E),
        kVK_Escape: ("escape", 0x1B), kVK_Help: ("insert", 0x2D),
        kVK_Home: ("home", 0x24), kVK_End: ("end", 0x23),
        kVK_PageUp: ("pageup", 0x21), kVK_PageDown: ("pagedown", 0x22),
        kVK_LeftArrow: ("←", 0x25), kVK_UpArrow: ("↑", 0x26),
        kVK_RightArrow: ("→", 0x27), kVK_DownArrow: ("↓", 0x28),
        kVK_F1: ("F1", 0x70), kVK_F2: ("F2", 0x71), kVK_F3: ("F3", 0x72), kVK_F4: ("F4", 0x73),
        kVK_F5: ("F5", 0x74), kVK_F6: ("F6", 0x75), kVK_F7: ("F7", 0x76), kVK_F8: ("F8", 0x77),
        kVK_F9: ("F9", 0x78), kVK_F10: ("F10", 0x79), kVK_F11: ("F11", 0x7A), kVK_F12: ("F12", 0x7B),
        kVK_F13: ("F13", 0x7C), kVK_F14: ("F14", 0x7D), kVK_F15: ("F15", 0x7E), kVK_F16: ("F16", 0x7F),
        kVK_F17: ("F17", 0x80), kVK_F18: ("F18", 0x81), kVK_F19: ("F19", 0x82), kVK_F20: ("F20", 0x83),
        kVK_ANSI_Keypad0: (nil, 0x60), kVK_ANSI_Keypad1: (nil, 0x61), kVK_ANSI_Keypad2: (nil, 0x62),
        kVK_ANSI_Keypad3: (nil, 0x63), kVK_ANSI_Keypad4: (nil, 0x64), kVK_ANSI_Keypad5: (nil, 0x65),
        kVK_ANSI_Keypad6: (nil, 0x66), kVK_ANSI_Keypad7: (nil, 0x67), kVK_ANSI_Keypad8: (nil, 0x68),
        kVK_ANSI_Keypad9: (nil, 0x69), kVK_ANSI_KeypadMultiply: (nil, 0x6A), kVK_ANSI_KeypadPlus: (nil, 0x6B),
        kVK_ANSI_KeypadMinus: (nil, 0x6D), kVK_ANSI_KeypadDecimal: (nil, 0x6E), kVK_ANSI_KeypadDivide: (nil, 0x6F),
        kVK_ANSI_KeypadEnter: ("enter", 0x0D), kVK_ANSI_KeypadClear: ("clear", 0x0C)
    ]
}
