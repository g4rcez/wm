import Foundation

/// A modifier that `card.hold` names.
public enum CardModifier: String, CaseIterable, Sendable {
    case alt, shift, ctrl, cmd

    /// `alt`, `option`, `opt`, `shift`, `ctrl`, `control`, `cmd` or `command`.
    public init?(word: String) {
        switch word.lowercased() {
        case "alt", "option", "opt": self = .alt
        case "shift": self = .shift
        case "ctrl", "control": self = .ctrl
        case "cmd", "command": self = .cmd
        default: return nil
        }
    }
}

/// `card`: the action card of `window card` and of holding some modifiers.
public struct CardSettings: Sendable, Equatable {
    public static let delayRange = 100...2000

    /// The modifiers that open the card when they are held alone. Empty: the card opens with `wm window card` only.
    public var hold: Set<CardModifier> = []
    /// Milliseconds that the modifiers are held before the card opens.
    public var delay = 300

    public init() {}
}

/// What a key does while the card is open.
public enum CardAction: Sendable, Equatable {
    case sendToWorkspace(String)
    case sendToEmptyWorkspace
    case float
    case sticky
    case fullscreen
    case pip
    case swap(Direction)
    case close

    /// The wm command that does it, for the window of the card. `nil` for `close`.
    public var command: [String]? {
        switch self {
        case .sendToWorkspace(let name): ["window", "send", "workspace", name, "--stay"]
        case .sendToEmptyWorkspace: ["window", "send", "workspace", "empty", "--stay"]
        case .float: ["window", "float"]
        case .sticky: ["window", "sticky"]
        case .fullscreen: ["window", "fullscreen"]
        case .pip: ["window", "pip", "toggle"]
        case .swap(let direction): ["swap", direction.rawValue]
        case .close: nil
        }
    }
}

public enum CardKeys {
    /// The action of a key. Any key that has no action closes the card, so a mistyped key never reaches another app.
    public static func action(forKey key: String) -> CardAction {
        switch key {
        case "0", "1", "2", "3", "4", "5", "6", "7", "8", "9": .sendToWorkspace(key)
        case "equal", "plus", "+": .sendToEmptyWorkspace
        case "f": .float
        case "s": .sticky
        case "m": .fullscreen
        case "p": .pip
        case "left": .swap(.left)
        case "right": .swap(.right)
        case "up": .swap(.up)
        case "down": .swap(.down)
        default: .close
        }
    }
}

/// Opens the card when `required` modifiers are held, and only them, for a while. A key that goes down meanwhile is a
/// chord (`alt-shift-x`), not a hold, so it cancels; and holding on after a chord does not open the card until the modifiers
/// have gone and come back.
public struct CardHold: Sendable, Equatable {
    public enum Effect: Sendable, Equatable {
        case none
        /// Start the timer of `card.delay`.
        case arm
        case cancel
        /// The timer ran out with the modifiers still held: open the card.
        case open
        /// The modifiers went while the card was open: close it.
        case release
    }

    public let required: Set<CardModifier>
    private var armed = false
    private var opened = false

    public init(required: Set<CardModifier>) { self.required = required }

    /// Every time the modifiers change, with the ones that are down now.
    public mutating func flagsChanged(_ held: Set<CardModifier>) -> Effect {
        guard !required.isEmpty else { return .none }
        if held == required {
            guard !armed, !opened, !suppressed else { return .none }
            armed = true
            return .arm
        }
        suppressed = false
        let wasArmed = armed, wasOpened = opened
        armed = false
        opened = false
        return wasOpened ? .release : wasArmed ? .cancel : .none
    }

    /// The modifiers are still the same after a key was used: do not arm again until they change.
    private var suppressed = false

    /// A key went down.
    public mutating func keyDown() -> Effect {
        guard armed else { return .none }
        armed = false
        suppressed = true
        return .cancel
    }

    /// The timer ran out.
    public mutating func timerFired() -> Effect {
        guard armed else { return .none }
        armed = false
        opened = true
        return .open
    }

    /// The card closed by itself (a key, a click, the command): the hold is over until the modifiers have gone.
    public mutating func closed() {
        opened = false
        suppressed = true
    }
}
