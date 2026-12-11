import Foundation

/// A key the narrator recorded for the Teleprompter (a quiet key, or what a foot pedal or
/// presenter clicker sends): a macOS virtual key code, the modifiers held, and its name.
public struct TeleprompterKey: Codable, Equatable, Sendable {
    public var keyCode: UInt16
    /// `NSEvent.ModifierFlags` raw value, only ⇧ ⌃ ⌥ ⌘ kept (`TeleprompterKeys.modifierMask`).
    public var modifiers: UInt
    public var name: String

    public init(keyCode: UInt16, modifiers: UInt = 0, name: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers & TeleprompterKeys.modifierMask
        self.name = name
    }

    public func matches(keyCode: UInt16, modifiers: UInt) -> Bool {
        self.keyCode == keyCode && self.modifiers == modifiers & TeleprompterKeys.modifierMask
    }

    /// Stored in a default as JSON text.
    public var stored: String { (try? String(data: JSONEncoder().encode(self), encoding: .utf8)) ?? "" }
    public init?(stored: String) {
        guard let data = stored.data(using: .utf8), let key = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = key
    }
}

/// Which keys move the Teleprompter on and back. The choices are stored as short tags
/// ("space", "return", "right", "down", "pagedown" or "custom" for Next; "leftup", "left",
/// "up", "pageup", "none" or "custom" for Back), the recorded keys as `TeleprompterKey`.
/// Right Arrow always moves on too, unless it's the Back key. Windows has the same rules with
/// its own key names (`TeleprompterKeys.cs`).
public enum TeleprompterKeys {
    public enum Action: Equatable, Sendable { case next, back }

    // macOS virtual key codes (Carbon's kVK_…).
    public static let space: UInt16 = 49
    public static let returnKey: UInt16 = 36
    public static let enter: UInt16 = 76
    public static let escape: UInt16 = 53
    public static let left: UInt16 = 123
    public static let right: UInt16 = 124
    public static let down: UInt16 = 125
    public static let up: UInt16 = 126
    public static let pageUp: UInt16 = 116
    public static let pageDown: UInt16 = 121

    /// ⇧ ⌃ ⌥ ⌘ in `NSEvent.ModifierFlags` (arrows also carry the numeric pad and function flags,
    /// which never count).
    public static let shift: UInt = 1 << 17, control: UInt = 1 << 18, option: UInt = 1 << 19, command: UInt = 1 << 20
    public static let modifierMask: UInt = shift | control | option | command

    public static let defaultNext = "space"
    public static let defaultBack = "leftup"
    public static let nextChoices: [(tag: String, name: String)] = [
        ("space", "Space"), ("return", "Return"), ("right", "Right Arrow"), ("down", "Down Arrow"), ("pagedown", "Page Down"),
    ]
    public static let backChoices: [(tag: String, name: String)] = [
        ("leftup", "Left or Up Arrow"), ("left", "Left Arrow"), ("up", "Up Arrow"), ("pageup", "Page Up"), ("none", "None"),
    ]

    /// The key codes a choice stands for (no modifiers).
    public static func codes(next choice: String) -> [UInt16] {
        switch choice {
        case "return": [returnKey, enter]
        case "right": [right]
        case "down": [down]
        case "pagedown": [pageDown]
        case "custom", "none": []
        default: [space]
        }
    }

    public static func codes(back choice: String) -> [UInt16] {
        switch choice {
        case "left": [left]
        case "up": [up]
        case "pageup": [pageUp]
        case "none", "custom": []
        default: [left, up, pageUp]
        }
    }

    /// What a key press does in the Teleprompter, or nil (it goes on to the rest of the app).
    public static func action(keyCode: UInt16, modifiers: UInt, next: String, back: String,
                              customNext: TeleprompterKey?, customBack: TeleprompterKey?) -> Action? {
        let mods = modifiers & modifierMask
        if next == "custom", let customNext, customNext.matches(keyCode: keyCode, modifiers: mods) { return .next }
        if back == "custom", let customBack, customBack.matches(keyCode: keyCode, modifiers: mods) { return .back }
        guard mods == 0 else { return nil }
        if codes(next: next).contains(keyCode) { return .next }
        if codes(back: back).contains(keyCode) { return .back }
        // Right Arrow has always moved on.
        if keyCode == right { return .next }
        return nil
    }

    /// The name shown for the Next or Back choice ("Space", "F13", "⌥B").
    public static func name(next choice: String, custom: TeleprompterKey?) -> String {
        choice == "custom" ? (custom?.name ?? "Space") : nextChoices.first { $0.tag == choice }?.name ?? "Space"
    }

    public static func name(back choice: String, custom: TeleprompterKey?) -> String? {
        if choice == "none" { return nil }
        return choice == "custom" ? custom?.name : backChoices.first { $0.tag == choice }?.name ?? "Left or Up Arrow"
    }

    /// Why a recorded key can't be used, or nil when it can.
    public static func refusal(keyCode: UInt16, modifiers: UInt, otherChoice: String, otherCustom: TeleprompterKey?, recordingNext: Bool) -> String? {
        let mods = modifiers & modifierMask
        if mods & command != 0 { return "Keys with ⌘ are menu shortcuts. Choose a key without ⌘." }
        if recordingNext {
            let back = action(keyCode: keyCode, modifiers: mods, next: "none", back: otherChoice, customNext: nil, customBack: otherCustom)
            if back == .back { return "That key already goes back a paragraph." }
        } else {
            let usedForNext = otherChoice == "custom"
                ? otherCustom?.matches(keyCode: keyCode, modifiers: mods) ?? false
                : mods == 0 && codes(next: otherChoice).contains(keyCode)
            if usedForNext { return "That key already moves on." }
        }
        return nil
    }

    static let names: [UInt16: String] = [
        space: "Space", returnKey: "Return", enter: "Enter", 48: "Tab", 51: "Delete", 117: "Forward Delete",
        left: "Left Arrow", right: "Right Arrow", up: "Up Arrow", down: "Down Arrow", pageUp: "Page Up", pageDown: "Page Down",
        115: "Home", 119: "End", 114: "Help",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]

    /// A recorded key's name: modifiers as symbols, then the key ("F13", "⌥B", "Page Down").
    public static func keyName(keyCode: UInt16, modifiers: UInt, characters: String?) -> String {
        let mods = modifiers & modifierMask
        var prefix = ""
        if mods & control != 0 { prefix += "⌃" }
        if mods & option != 0 { prefix += "⌥" }
        if mods & shift != 0 { prefix += "⇧" }
        if mods & command != 0 { prefix += "⌘" }
        let key = names[keyCode] ?? characters.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }.flatMap { $0.isEmpty ? nil : $0 } ?? "Key \(keyCode)"
        return prefix + key
    }
}
