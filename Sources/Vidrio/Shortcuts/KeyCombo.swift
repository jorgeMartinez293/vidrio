import Cocoa

/// One key press with modifiers, written as text like `cmd+shift+p`.
struct KeyCombo: Hashable {
    var key: String
    var command = false
    var option = false
    var control = false
    var shift = false

    private static let namedKeys: Set<String> = [
        "left", "right", "up", "down", "return", "tab", "space", "escape", "delete", "plus",
    ]

    init?(_ text: String) {
        let tokens = text.lowercased().trimmingCharacters(in: .whitespaces)
            .split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let last = tokens.last, Self.isValidKey(last) else { return nil }
        key = last
        for token in tokens.dropLast() {
            switch token {
            case "cmd", "command": command = true
            case "opt", "option", "alt": option = true
            case "ctrl", "control": control = true
            case "shift": shift = true
            default: return nil
            }
        }
    }

    private static func isValidKey(_ key: String) -> Bool {
        key.count == 1 || namedKeys.contains(key)
    }

    /// Normalized text form.
    var text: String {
        var parts: [String] = []
        if control { parts.append("ctrl") }
        if option { parts.append("option") }
        if shift { parts.append("shift") }
        if command { parts.append("cmd") }
        parts.append(key)
        return parts.joined(separator: "+")
    }

    /// As shown in menus, like `⌘⇧P`.
    var symbol: String {
        let modifiers = (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "")
        let names = [
            "left": "←", "right": "→", "up": "↑", "down": "↓", "return": "↩", "tab": "⇥",
            "space": "Space", "escape": "⎋", "delete": "⌫", "plus": "+",
        ]
        return modifiers + (names[key] ?? key.uppercased())
    }

    var keyEquivalent: String {
        switch key {
        case "left": return String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        case "right": return String(UnicodeScalar(NSRightArrowFunctionKey)!)
        case "up": return String(UnicodeScalar(NSUpArrowFunctionKey)!)
        case "down": return String(UnicodeScalar(NSDownArrowFunctionKey)!)
        case "return": return "\r"
        case "tab": return "\t"
        case "space": return " "
        case "escape": return "\u{1B}"
        case "delete": return "\u{8}"
        case "plus": return "+"
        default: return key
        }
    }

    var modifierMask: NSEvent.ModifierFlags {
        var mask: NSEvent.ModifierFlags = []
        if command { mask.insert(.command) }
        if option { mask.insert(.option) }
        if control { mask.insert(.control) }
        if shift { mask.insert(.shift) }
        return mask
    }
}
