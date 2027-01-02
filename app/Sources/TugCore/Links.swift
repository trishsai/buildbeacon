import Foundation

/// `sleevetug://…` — navigation. A URL can never start or stop anything, and answers a request only with the
/// one-time token the island holds for it (`IslandGate`).
public enum DeepLink: Hashable, Sendable {
    case next, panel, catchup
    case run(String)
    case answer(token: String, allow: Bool)

    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "sleevetug", let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        switch host {
        case "next" where parts.isEmpty: self = .next
        case "panel" where parts.isEmpty: self = .panel
        case "catchup" where parts.isEmpty: self = .catchup
        case "run" where parts.count == 1 && TugStore.isValid(parts[0]): self = .run(parts[0])
        case "island" where parts.count == 2 && UUID(uuidString: parts[0]) != nil && (parts[1] == "allow" || parts[1] == "deny"):
            self = .answer(token: parts[0], allow: parts[1] == "allow")
        default: return nil
        }
    }

    /// What the island's buttons open.
    public static func answerURL(token: String, allow: Bool) -> URL {
        URL(string: "sleevetug://island/\(token)/\(allow ? "allow" : "deny")")!
    }
}

public enum HotkeyAction: String, Codable, Sendable, CaseIterable, Identifiable {
    case next, panel, catchup
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .next: return "Go to what needs you"
        case .panel: return "Open the panel"
        case .catchup: return "Catch me up"
        }
    }
}

/// A global shortcut. `keyCode` is a macOS virtual key code, `modifiers` are Carbon flags.
public struct Hotkey: Codable, Sendable, Hashable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public init(keyCode: UInt32, modifiers: UInt32 = 0) { self.keyCode = keyCode; self.modifiers = modifiers }

    public static let command: UInt32 = 1 << 8, shift: UInt32 = 1 << 9, option: UInt32 = 1 << 11, control: UInt32 = 1 << 12

    /// F13–F20 sit on no standard keyboard row, so they work alone: ideal for macro pads and decks.
    public static let spareFunctionKeys: [UInt32: String] = [105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"]

    public static let keyNames: [UInt32: String] = spareFunctionKeys.merging([
        0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H", 34: "I", 38: "J", 40: "K", 37: "L", 46: "M", 45: "N", 31: "O",
        35: "P", 12: "Q", 15: "R", 1: "S", 17: "T", 32: "U", 9: "V", 13: "W", 7: "X", 16: "Y", 6: "Z",
        29: "0", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        49: "Space", 36: "Return", 48: "Tab", 123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "PageUp", 121: "PageDown",
        27: "-", 24: "=", 33: "[", 30: "]", 41: ";", 39: "'", 43: ",", 47: ".", 44: "/", 42: "\\", 50: "`",
    ]) { a, _ in a }

    /// Plain keys and Shift alone would swallow ordinary typing.
    public var isValid: Bool {
        modifiers & (Self.command | Self.option | Self.control) != 0 || Self.spareFunctionKeys[keyCode] != nil
    }

    public var display: String {
        let mods = [(Self.control, "⌃"), (Self.option, "⌥"), (Self.shift, "⇧"), (Self.command, "⌘")]
            .filter { modifiers & $0.0 != 0 }.map(\.1).joined()
        return mods + (Self.keyNames[keyCode] ?? "key \(keyCode)")
    }

    /// "f19", "ctrl+opt+n", "cmd+shift+space".
    public init?(parsing text: String) {
        var parts = text.lowercased().split(separator: "+").map(String.init)
        guard let key = parts.popLast(),
              let code = Self.keyNames.first(where: { $0.value.lowercased() == key })?.key else { return nil }
        var mods: UInt32 = 0
        for p in parts {
            switch p {
            case "cmd", "command": mods |= Self.command
            case "shift": mods |= Self.shift
            case "opt", "option", "alt": mods |= Self.option
            case "ctrl", "control": mods |= Self.control
            default: return nil
            }
        }
        self.init(keyCode: code, modifiers: mods)
        guard isValid else { return nil }
    }
}

/// All unset until you choose them.
public struct HotkeySettings: Codable, Sendable, Hashable {
    public var next: Hotkey?
    public var panel: Hotkey?
    public var catchup: Hotkey?
    public init() {}
    public subscript(action: HotkeyAction) -> Hotkey? {
        get { action == .next ? next : action == .panel ? panel : catchup }
        set {
            switch action {
            case .next: next = newValue
            case .panel: panel = newValue
            case .catchup: catchup = newValue
            }
        }
    }
}
