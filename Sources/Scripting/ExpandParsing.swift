import Core
import Foundation

/// The keys of a match: the same for `wm.expand` and for the YAML files of Espanso. A test checks that `types/wm.lua` describes them.
let expandMatchKeys = [
    "trigger", "triggers", "regex", "replace", "html", "markdown", "image_path", "form", "form_fields", "vars", "word", "left_word",
    "right_word", "propagate_case", "uppercase_style", "force_mode", "force_clipboard", "label", "search_terms", "prefix", "body", "description",
]
/// Keys of Espanso that change nothing here.
private let ignoredMatchKeys = ["comment", "paragraph", "anchor", "anchors"]
private let expandVarKeys = ["name", "type", "params", "inject_vars", "depends_on"]

extension LuaValue {
    /// Text and numbers as text. `nil` for the other kinds.
    var scalarText: String? {
        switch self {
        case .string(let text): text
        case .number(let number): number == number.rounded() && abs(number) < 9e15 ? String(Int(number)) : String(number)
        default: nil
        }
    }
}

private extension Fields {
    func fail(_ message: String) -> ConfigError { ConfigError(message: "\(owner): \(message)") }

    /// Text, or a number or a boolean as it is written.
    func text(_ key: String) throws -> String? {
        switch values[key] {
        case nil: return nil
        case .bool(let flag)?: return String(flag)
        case let value?:
            guard let text = value.scalarText else { throw fail("'\((path + [key]).joined(separator: "."))' must be text") }
            return text
        }
    }

    func texts(_ key: String) throws -> [String]? {
        try list(key)?.map { item in
            if case .bool(let flag) = item { return String(flag) }
            guard let text = item.scalarText else { throw fail("'\((path + [key]).joined(separator: "."))' must be a list of text") }
            return text
        }
    }

    /// A text, or a list of texts.
    func textOrTexts(_ key: String) throws -> [String]? {
        if case .array? = values[key] { return try texts(key) }
        return try text(key).map { [$0] }
    }

    /// A list, or the lines of a text.
    func lines(_ key: String) throws -> [LuaValue]? {
        guard case .string(let text)? = values[key] else { return try list(key) }
        return text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map(LuaValue.string)
    }
}

/// One match. `function` is the `replace` of a `wm.expand` that is a function. `note` gets what is ignored in a YAML file; without it
/// an unknown key is an error.
func parseExpandMatch(_ value: LuaValue, owner: String = "wm.expand", function: Int? = nil, note: ((String) -> Void)? = nil) throws -> ExpandMatch {
    var value = value
    if let note, case .table(var table) = value {
        for key in table.keys.sorted() where !expandMatchKeys.contains(key) {
            if !ignoredMatchKeys.contains(key) { note("\(owner): unknown key '\(key)'") }
            table[key] = nil
        }
        value = .table(table)
    }
    let fields = try Fields(value, owner: owner, allowed: expandMatchKeys)

    let triggers = try fields.text("trigger").map { [$0] } ?? fields.texts("triggers") ?? fields.textOrTexts("prefix") ?? []
    let regex = try fields.string("regex")
    guard !triggers.isEmpty || regex != nil else { throw fields.fail("needs a 'trigger', 'triggers' or 'regex'") }
    guard triggers.allSatisfy({ !$0.isEmpty }) else { throw fields.fail("a trigger must not be empty") }
    let name = triggers.first ?? regex ?? ""
    let named = Fields(fields, owner: "\(owner) '\(name)'")
    if let regex {
        guard triggers.isEmpty else { throw named.fail("takes a trigger or a 'regex', not both") }
        do { _ = try ExpandMatcher.compile(regex) } catch { throw named.fail("'regex' is not a valid regular expression") }
    }

    var vars = try named.list("vars")?.compactMap { try parseExpandVar($0, owner: named.owner) } ?? []
    var contents: [ExpandContent] = []
    if let function { contents.append(.function(function)) }
    if let text = try named.text("replace") { contents.append(.text(text)) }
    let body = try named.textOrTexts("body")
    if let body { contents.append(.text(body.joined(separator: "\n"))) }
    if let text = try named.string("html") { contents.append(.html(text)) }
    if let text = try named.string("markdown") { contents.append(.markdown(text)) }
    if let path = try named.string("image_path") { contents.append(.image(path)) }
    if let layout = try named.string("form") {
        // The name that Espanso gives it.
        vars.insert(ExpandVar(name: "form1", kind: .form(layout: layout, fields: try formFields(named, "form_fields"))), at: 0)
        contents.append(.text(ExpandTemplate.replacement(ofForm: layout, variable: "form1")))
    }
    guard contents.count == 1 else {
        throw named.fail(contents.isEmpty ? "needs a 'replace' (or 'body', 'html', 'markdown', 'image_path', 'form')" : "takes only one of 'replace', 'body', 'html', 'markdown', 'image_path' and 'form'")
    }

    var match = ExpandMatch(triggers: triggers, regex: regex, content: contents[0], vars: vars)
    if body != nil { match.syntax = .vscode }
    let word = try named.bool("word") ?? false
    match.leftWord = try named.bool("left_word") ?? word
    match.rightWord = try named.bool("right_word") ?? word
    match.propagateCase = try named.bool("propagate_case") ?? false
    if let style = try named.choice("uppercase_style", ExpandUppercase.self) { match.uppercaseStyle = style }
    switch try named.choice("force_mode", ["default", "clipboard", "keys"]) {
    case "clipboard": match.backend = .clipboard
    case "keys": match.backend = .inject
    default: if try named.bool("force_clipboard") == true { match.backend = .clipboard }
    }
    match.label = try named.text("label") ?? named.text("description")
    match.searchTerms = try named.texts("search_terms") ?? []
    return match
}

private extension Fields {
    init(_ other: Fields, owner: String) {
        self = try! Fields(.table(other.values), owner: owner, path: other.path, allowed: Array(other.values.keys))
    }
}

private func formFields(_ parent: Fields, _ key: String) throws -> [String: ExpandField] {
    guard case .table(let named)? = parent.values[key] else {
        guard try parent.list(key) == nil else { throw parent.fail("'\(key)' must be a table with the names of the fields") }
        return [:]
    }
    let table = try parent.table(key, allowed: Array(named.keys))!
    return try Dictionary(uniqueKeysWithValues: named.keys.map { name in
        let field = try table.table(name, allowed: ["type", "values", "default", "multiline", "trim_string_values"])!
        let type = try field.choice("type", ["text", "choice", "list"]) ?? "text"
        let kind: ExpandField.Kind
        if type == "text" {
            kind = .text(multiline: try field.bool("multiline") ?? false)
        } else {
            let options = try field.lines("values")?.compactMap(\.scalarText) ?? []
            guard !options.isEmpty else { throw parent.fail("the field '\(name)' needs 'values'") }
            kind = .choice(options)
        }
        return (name, ExpandField(kind: kind, initial: try field.text("default") ?? ""))
    })
}

/// A variable. `nil` for `type: global`, which only names a global variable: those are found when they are used.
func parseExpandVar(_ value: LuaValue, owner: String) throws -> ExpandVar? {
    let fields = try Fields(value, owner: owner, path: ["vars"], allowed: expandVarKeys)
    guard let name = try fields.text("name"), name.wholeMatch(of: /\w+/) != nil else {
        throw fields.fail("a variable needs a 'name' of letters, digits and '_'")
    }
    guard let type = try fields.string("type") else { throw fields.fail("the variable '\(name)' needs a 'type'") }
    if type == "global" { return nil }

    func params(_ allowed: [String]) throws -> Fields {
        try Fields(fields.values["params"] ?? .table([:]), owner: "\(owner) variable '\(name)'", path: ["params"], allowed: allowed)
    }
    func required<T>(_ value: T?, _ key: String) throws -> T {
        guard let value else { throw fields.fail("the variable '\(name)' (\(type)) needs 'params.\(key)'") }
        return value
    }
    let kind: ExpandVar.Kind
    switch type {
    case "date":
        let params = try params(["format", "offset", "locale", "tz"])
        kind = .date(format: try required(params.text("format"), "format"), offset: try params.number("offset") ?? 0,
                     locale: try params.string("locale"), zone: try params.string("tz"))
    case "shell":
        let params = try params(["cmd", "shell", "trim", "debug"])
        kind = .shell(command: try required(params.text("cmd"), "cmd"),
                      shell: try params.choice("shell", ["sh", "bash", "zsh", "fish", "nu", "pwsh"]), trim: try params.bool("trim") ?? true)
    case "script":
        let params = try params(["args", "trim", "debug", "ignore_error"])
        let arguments = try required(params.texts("args"), "args")
        guard !arguments.isEmpty else { throw fields.fail("the variable '\(name)' (script) needs a program in 'params.args'") }
        kind = .script(arguments: arguments, trim: try params.bool("trim") ?? true)
    case "clipboard":
        _ = try params([])
        kind = .clipboard
    case "random":
        kind = .random(try required(params(["choices"]).texts("choices"), "choices"))
    case "echo":
        kind = .echo(try required(params(["echo"]).text("echo"), "echo"))
    case "match":
        kind = .match(try required(params(["trigger"]).text("trigger"), "trigger"))
    case "choice":
        let items = try required(params(["values"]).lines("values"), "values")
        kind = .choice(try items.map { item in
            if let text = item.scalarText { return ExpandChoice(id: text, label: text) }
            let fields = try Fields(item, owner: "\(owner) variable '\(name)'", path: ["params", "values"], allowed: ["id", "label"])
            guard let label = try fields.text("label") ?? fields.text("id") else { throw fields.fail("a choice needs a 'label'") }
            return ExpandChoice(id: try fields.text("id") ?? label, label: label)
        })
    case "form":
        let params = try params(["layout", "fields"])
        kind = .form(layout: try required(params.string("layout"), "layout"), fields: try formFields(params, "fields"))
    default:
        throw fields.fail("the variable '\(name)' has the unknown type '\(type)'")
    }
    var variable = ExpandVar(name: name, kind: kind)
    variable.injects = try fields.bool("inject_vars") ?? true
    variable.dependsOn = try fields.texts("depends_on") ?? []
    return variable
}

let expandConfigKeys = [
    "enabled", "backend", "clipboard_threshold", "preserve_clipboard", "restore_clipboard_delay", "pre_paste_delay", "paste_delay", "inject_delay",
    "key_delay", "undo_backspace", "word_separators", "max_regex_buffer_size", "apps",
]
let expandAppKeys = ["app", "title", "enabled", "backend", "clipboard_threshold"]

func parseExpandSettings(_ fields: Fields, into settings: inout ExpandSettings) throws {
    try parseExpandOptions(fields, into: &settings.options)
    guard let items = try fields.list("apps") else { return }
    settings.apps = try items.enumerated().map { index, item in
        let fields = try Fields(item, owner: fields.owner, path: fields.path + ["apps[\(index + 1)]"], allowed: expandAppKeys)
        let rule = ExpandAppRule(
            app: try fields.string("app"), title: try fields.string("title"), enabled: try fields.bool("enabled"),
            backend: try fields.choice("backend", ExpandBackend.self), clipboardThreshold: try fields.integer("clipboard_threshold", min: 0))
        guard rule.app != nil || rule.title != nil else { throw fields.fail("'expand.apps[\(index + 1)]' needs an 'app' or a 'title'") }
        for pattern in [rule.app, rule.title].compactMap(\.self) where (try? NSRegularExpression(pattern: pattern)) == nil {
            throw fields.fail("'expand.apps[\(index + 1)]': '\(pattern)' is not a valid regular expression")
        }
        return rule
    }
}

/// The options that wm shares with Espanso. Times are in milliseconds.
func parseExpandOptions(_ fields: Fields, into options: inout ExpandOptions) throws {
    if let flag = try fields.bool("enabled") { options.enabled = flag }
    if let backend = try fields.choice("backend", ExpandBackend.self) { options.backend = backend }
    if let count = try fields.integer("clipboard_threshold", min: 0) { options.clipboardThreshold = count }
    if let flag = try fields.bool("preserve_clipboard") { options.preserveClipboard = flag }
    if let flag = try fields.bool("undo_backspace") { options.undoBackspace = flag }
    for (key, path) in expandDelays {
        if let milliseconds = try fields.number(key, min: 0, max: 5000) { options[keyPath: path] = milliseconds / 1000 }
    }
    if let separators = try fields.strings("word_separators") {
        guard separators.allSatisfy({ $0.count == 1 }) else { throw fields.fail("each of 'word_separators' must be one character") }
        options.wordSeparators = Set(separators.compactMap(\.first))
    }
    if let size = try fields.integer("max_regex_buffer_size", min: 1, max: 1000) { options.regexBuffer = size }
}

var expandDelays: [(String, WritableKeyPath<ExpandOptions, Double>)] {
    [("restore_clipboard_delay", \.restoreClipboardDelay), ("pre_paste_delay", \.prePasteDelay), ("paste_delay", \.pasteDelay), ("inject_delay", \.injectDelay), ("key_delay", \.keyDelay)]
}
