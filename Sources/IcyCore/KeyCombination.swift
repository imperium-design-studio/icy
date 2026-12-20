//
//  KeyCombination.swift
//  IcyCore
//

/// Modifier keys in a hotkey. The raw values are Icy's own and are
/// converted to Carbon and AppKit flags by the app.
public struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let shift = KeyModifiers(rawValue: 1 << 2)
    public static let command = KeyModifiers(rawValue: 1 << 3)

    /// The modifiers' symbols in the order macOS displays them.
    public var symbols: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }
}

/// A key and its modifiers, recorded by the user for a global hotkey.
public struct KeyCombination: Codable, Hashable, Sendable, CustomStringConvertible {
    /// The virtual key code (Carbon `kVK_*` value).
    public var keyCode: UInt32
    public var modifiers: KeyModifiers

    public init(keyCode: UInt32, modifiers: KeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var description: String {
        modifiers.symbols + KeyCodes.displayName(for: keyCode)
    }

    /// Reasons a combination can't be used as a global hotkey.
    public enum ValidationError: Error, Equatable, Sendable {
        /// Non-function keys need at least one modifier other than Shift.
        case needsModifier
        /// The combination is reserved by macOS.
        case reservedBySystem
        /// Another Icy hotkey already uses the combination.
        case alreadyInUse(HotkeyAction)

        public var message: String {
            switch self {
            case .needsModifier: "Add a modifier key such as ⌘, ⌥ or ⌃."
            case .reservedBySystem: "This combination is reserved by macOS."
            case .alreadyInUse(let action): "Already used for \u{201C}\(action.displayName)\u{201D}."
            }
        }
    }

    /// Checks the rules that don't depend on the running system. The app
    /// adds a check against the user's current system shortcuts.
    public func validate(
        against existing: [HotkeyAction: KeyCombination],
        for action: HotkeyAction
    ) -> ValidationError? {
        let meaningful = modifiers.subtracting(.shift)
        if meaningful.isEmpty, !KeyCodes.isFunctionKey(keyCode) {
            return .needsModifier
        }
        if KeyCombination.alwaysReserved.contains(self) {
            return .reservedBySystem
        }
        for (other, combination) in existing where other != action && combination == self {
            return .alreadyInUse(other)
        }
        return nil
    }

    /// Combinations macOS always handles itself, regardless of the user's
    /// keyboard shortcut settings.
    public static let alwaysReserved: Set<KeyCombination> = [
        KeyCombination(keyCode: KeyCodes.q, modifiers: .command),
        KeyCombination(keyCode: KeyCodes.tab, modifiers: .command),
        KeyCombination(keyCode: KeyCodes.tab, modifiers: [.command, .shift]),
        KeyCombination(keyCode: KeyCodes.grave, modifiers: .command),
        KeyCombination(keyCode: KeyCodes.escape, modifiers: [.command, .option]),
        KeyCombination(keyCode: KeyCodes.q, modifiers: [.command, .control]),
        KeyCombination(keyCode: KeyCodes.q, modifiers: [.command, .shift]),
        KeyCombination(keyCode: KeyCodes.power, modifiers: []),
    ]
}

/// Actions that can be bound to a global hotkey.
public enum HotkeyAction: String, Codable, CaseIterable, Sendable {
    case toggleHiddenSection
    case toggleAlwaysHiddenSection
    case searchMenuBarItems
    case toggleIceBar
    case toggleApplicationMenus

    public var displayName: String {
        switch self {
        case .toggleHiddenSection: "Toggle the hidden section"
        case .toggleAlwaysHiddenSection: "Toggle the always-hidden section"
        case .searchMenuBarItems: "Search menu bar items"
        case .toggleIceBar: "Enable or disable the Ice Bar"
        case .toggleApplicationMenus: "Toggle application menus"
        }
    }
}

/// The user's recorded hotkeys.
public struct HotkeySettings: Codable, Equatable, Sendable {
    public var bindings: [HotkeyAction: KeyCombination] = [:]

    public init() {}

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Decode leniently so a removed action doesn't drop every binding.
        let raw = try c.decodeIfPresent([String: KeyCombination].self, forKey: .bindings) ?? [:]
        bindings = raw.reduce(into: [:]) { result, pair in
            if let action = HotkeyAction(rawValue: pair.key) {
                result[action] = pair.value
            }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        let raw = bindings.reduce(into: [String: KeyCombination]()) { $0[$1.key.rawValue] = $1.value }
        try c.encode(raw, forKey: .bindings)
    }

    private enum CodingKeys: String, CodingKey {
        case bindings
    }
}

/// Carbon virtual key codes and their display names.
public enum KeyCodes {
    public static let a: UInt32 = 0x00
    public static let q: UInt32 = 0x0C
    public static let tab: UInt32 = 0x30
    public static let space: UInt32 = 0x31
    public static let grave: UInt32 = 0x32
    public static let delete: UInt32 = 0x33
    public static let escape: UInt32 = 0x35
    public static let returnKey: UInt32 = 0x24
    public static let power: UInt32 = 0x7F

    private static let functionKeys: Set<UInt32> = [
        0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F, // F1-F12
        0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A, // F13-F20
    ]

    public static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        functionKeys.contains(keyCode)
    }

    private static let names: [UInt32: String] = [
        0x00: "A", 0x01: "S", 0x02: "D", 0x03: "F", 0x04: "H", 0x05: "G", 0x06: "Z", 0x07: "X",
        0x08: "C", 0x09: "V", 0x0B: "B", 0x0C: "Q", 0x0D: "W", 0x0E: "E", 0x0F: "R", 0x10: "Y",
        0x11: "T", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x16: "6", 0x17: "5", 0x18: "=",
        0x19: "9", 0x1A: "7", 0x1B: "-", 0x1C: "8", 0x1D: "0", 0x1E: "]", 0x1F: "O", 0x20: "U",
        0x21: "[", 0x22: "I", 0x23: "P", 0x24: "↩", 0x25: "L", 0x26: "J", 0x27: "'", 0x28: "K",
        0x29: ";", 0x2A: "\\", 0x2B: ",", 0x2C: "/", 0x2D: "N", 0x2E: "M", 0x2F: ".", 0x30: "⇥",
        0x31: "Space", 0x32: "`", 0x33: "⌫", 0x35: "⎋", 0x41: "Keypad .", 0x43: "Keypad *",
        0x45: "Keypad +", 0x47: "Clear", 0x4B: "Keypad /", 0x4C: "⌤", 0x4E: "Keypad -",
        0x51: "Keypad =", 0x52: "Keypad 0", 0x53: "Keypad 1", 0x54: "Keypad 2", 0x55: "Keypad 3",
        0x56: "Keypad 4", 0x57: "Keypad 5", 0x58: "Keypad 6", 0x59: "Keypad 7", 0x5B: "Keypad 8",
        0x5C: "Keypad 9", 0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6",
        0x62: "F7", 0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12", 0x69: "F13",
        0x6B: "F14", 0x71: "F15", 0x6A: "F16", 0x40: "F17", 0x4F: "F18", 0x50: "F19", 0x5A: "F20",
        0x73: "↖", 0x74: "⇞", 0x75: "⌦", 0x77: "↘", 0x79: "⇟", 0x7B: "←", 0x7C: "→", 0x7D: "↓",
        0x7E: "↑",
    ]

    public static func displayName(for keyCode: UInt32) -> String {
        names[keyCode] ?? "Key \(keyCode)"
    }
}
