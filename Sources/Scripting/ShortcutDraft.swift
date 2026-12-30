import Foundation

/// The form of a shortcut in the Settings window: what its fields hold while the user types.
public struct ShortcutDraft: Equatable, Sendable {
    public enum When: String, CaseIterable, Sendable {
        case press = "Key down"
        case pressOnce = "Key down, no repeat"
        case hold = "Key repeat (hold)"
        case release = "Key up"
        case longPress = "Long press"
    }

    public var keys = ""
    /// `value` is a key to type, not a command.
    public var typesKey = false
    public var value = ""
    public var note = ""
    public var when = When.press
    /// The time of a long press. Empty: the one of the config.
    public var seconds = ""
    /// Empty: `main`.
    public var mode = ""
    public var universal = false
    public var hidden = false

    public init(action: String = "") { value = action }

    public init(_ shortcut: Shortcut) {
        keys = shortcut.keys
        typesKey = shortcut.remap != nil
        value = shortcut.action ?? shortcut.remap ?? ""
        note = shortcut.description ?? ""
        when = shortcut.release ? .release : shortcut.longPress != nil ? .longPress
            : shortcut.repeating == false ? .pressOnce : shortcut.repeating == true ? .hold : .press
        if case .seconds(let time)? = shortcut.longPress { seconds = String(time) }
        mode = shortcut.mode == "main" ? "" : shortcut.mode
        universal = shortcut.universal
        hidden = shortcut.hidden
    }

    /// Options that are set show at once, so that an edit never hides what the shortcut does.
    public var usesMoreOptions: Bool { when != .press || !mode.isEmpty || universal || hidden }

    /// The shortcut that the fields say, or what is missing. `validateShortcuts` checks the keys and the command.
    public func shortcut() throws -> Shortcut {
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !trim(keys).isEmpty else { throw ConfigError(message: "Enter the keys, like alt-h, or press Record.") }
        guard !trim(value).isEmpty else { throw ConfigError(message: "Enter the command to run, or the key to type.") }
        var shortcut = Shortcut(keys: trim(keys), mode: trim(mode).isEmpty ? "main" : trim(mode))
        if typesKey { shortcut.remap = trim(value) } else { shortcut.action = trim(value) }
        shortcut.description = trim(note).isEmpty ? nil : trim(note)
        switch when {
        case .press: break
        case .pressOnce: shortcut.repeating = false
        case .hold: shortcut.repeating = true
        case .release: shortcut.release = true
        case .longPress:
            if trim(seconds).isEmpty {
                shortcut.longPress = .on
            } else if let number = Double(trim(seconds)) {
                shortcut.longPress = .seconds(number)
            } else {
                throw ConfigError(message: "The long press time must be a number of seconds, like 0.8.")
            }
        }
        shortcut.universal = universal
        shortcut.hidden = hidden
        return shortcut
    }
}
