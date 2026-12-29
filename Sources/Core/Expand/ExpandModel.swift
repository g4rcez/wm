import Foundation

/// One text expansion: what the user types (`triggers`, or `regex`) and what takes its place.
public struct ExpandMatch: Sendable, Equatable {
    public var triggers: [String]
    /// A regular expression that must match the end of what was typed. Its named groups are variables.
    public var regex: String?
    public var content: ExpandContent
    /// The placeholders of `content`.
    public var syntax = ExpandSyntax.named
    public var vars: [ExpandVar]
    /// The trigger must start, or end, at the edge of a word. The end needs the separator that follows, which is kept.
    public var leftWord = false
    public var rightWord = false
    /// `Trigger` and `TRIGGER` work too, and the replacement takes the same case.
    public var propagateCase = false
    public var uppercaseStyle = ExpandUppercase.uppercase
    /// How to put the text in the app, whatever the options say.
    public var backend: ExpandBackend?
    public var label: String?
    public var searchTerms: [String] = []

    public init(triggers: [String] = [], regex: String? = nil, content: ExpandContent, vars: [ExpandVar] = []) {
        self.triggers = triggers
        self.regex = regex
        self.content = content
        self.vars = vars
    }

    /// What to call it in a list.
    public var name: String { triggers.first ?? regex ?? "" }
}

public enum ExpandContent: Sendable, Equatable {
    case text(String), html(String), markdown(String)
    /// The path of a picture.
    case image(String)
    /// The id of a Lua function.
    case function(Int)

    /// The text with the variables, when there is one.
    public var template: String? {
        switch self {
        case .text(let text), .html(let text), .markdown(let text), .image(let text): text
        case .function: nil
        }
    }

    func with(template text: String) -> ExpandContent {
        switch self {
        case .text: .text(text)
        case .html: .html(text)
        case .markdown: .markdown(text)
        case .image: .image(text)
        case .function: self
        }
    }
}

public enum ExpandUppercase: String, Sendable, CaseIterable {
    case uppercase, capitalize
    case capitalizeWords = "capitalize_words"
}

public enum ExpandBackend: String, Sendable, CaseIterable {
    /// Short text on one line is typed; the rest is pasted.
    case auto
    case inject, clipboard
}

public struct ExpandVar: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// `format` is that of `strftime`, `offset` is in seconds.
        case date(format: String, offset: Double, locale: String?, zone: String?)
        /// `shell` is `nil` for the login shell of the user.
        case shell(command: String, shell: String?, trim: Bool)
        case script(arguments: [String], trim: Bool)
        case clipboard
        case random([String])
        case choice([ExpandChoice])
        case echo(String)
        case form(layout: String, fields: [String: ExpandField])
        /// The output of another match, by its trigger.
        case match(String)
    }

    public var name: String
    public var kind: Kind
    /// Whether `{{name}}` works in the parameters.
    public var injects = true
    public var dependsOn: [String] = []

    public init(name: String, kind: Kind) {
        self.name = name
        self.kind = kind
    }
}

public struct ExpandChoice: Sendable, Equatable {
    public var id: String
    public var label: String

    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }
}

/// A field of a form: `[[name]]` in its layout.
public struct ExpandField: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case text(multiline: Bool)
        case choice([String])
    }

    public var kind: Kind
    public var initial: String
    /// What to call it in the form, when the name of the field is not for the user.
    public var label: String?

    public init(kind: Kind = .text(multiline: false), initial: String = "", label: String? = nil) {
        self.kind = kind
        self.initial = initial
        self.label = label
    }
}

public enum ExpandValue: Sendable, Equatable {
    case text(String)
    /// The fields of a form.
    case fields([String: String])
}

public struct ExpandError: Error, Sendable, Equatable, CustomStringConvertible {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

/// How expansions behave (`expand` in `wm.config`). Times are in seconds.
public struct ExpandOptions: Sendable, Equatable {
    public var enabled = true
    public var backend = ExpandBackend.auto
    /// Longer text is pasted when the backend is `auto`.
    public var clipboardThreshold = 100
    public var preserveClipboard = true
    public var restoreClipboardDelay = 0.3
    public var prePasteDelay = 0.01
    /// Before the next key after a paste. A web page pastes a moment after Cmd-V, and a key that comes at once would go before the text.
    public var pasteDelay = 0.1
    /// Between two pieces of typed text, and between two key presses. macOS keeps the events in order, so there is none: it is for an
    /// app that loses keys.
    public var injectDelay = 0.0
    public var keyDelay = 0.0
    public var undoBackspace = true
    public var wordSeparators: Set<Character> = [" ", ",", ".", "?", "!", "\r", "\t", "\n", "\u{16}"]
    public var regexBuffer = 50
    public init() {}
}

/// The app in front, to find the options for it.
public struct ExpandApp: Sendable, Equatable {
    public var bundleID: String
    public var path: String
    public var title: String

    public init(bundleID: String, path: String, title: String) {
        self.bundleID = bundleID
        self.path = path
        self.title = title
    }
}

/// Other options for some apps. Every filter that is there must fit.
public struct ExpandAppRule: Sendable, Equatable {
    /// A regular expression, found in the bundle id or in the path of the app.
    public var app: String?
    /// A regular expression, found in the title of the window.
    public var title: String?
    public var enabled: Bool?
    public var backend: ExpandBackend?
    public var clipboardThreshold: Int?

    public init(app: String? = nil, title: String? = nil, enabled: Bool? = nil, backend: ExpandBackend? = nil, clipboardThreshold: Int? = nil) {
        self.app = app
        self.title = title
        self.enabled = enabled
        self.backend = backend
        self.clipboardThreshold = clipboardThreshold
    }

    func fits(_ front: ExpandApp) -> Bool {
        func found(_ pattern: String, _ text: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        if let app, !found(app, front.bundleID), !found(app, front.path) { return false }
        return title.map { found($0, front.title) } ?? true
    }
}

public struct ExpandSettings: Sendable, Equatable {
    public var options = ExpandOptions()
    /// The first rule that fits the app wins.
    public var apps: [ExpandAppRule] = []
    public init() {}

    /// The options in an app. `enabled = false` in the settings turns expansion off everywhere.
    public func options(for app: ExpandApp) -> ExpandOptions {
        var options = options
        guard let rule = apps.first(where: { $0.fits(app) }) else { return options }
        options.enabled = options.enabled && rule.enabled ?? true
        options.backend = rule.backend ?? options.backend
        options.clipboardThreshold = rule.clipboardThreshold ?? options.clipboardThreshold
        return options
    }
}
