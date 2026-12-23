import Foundation

// What `wm config`, `wm rules` and `wm workspaces` do to the text of `settings.toml`. The functions take the text and give the
// new text (and what to say), so the command line tool only reads and writes the file. Each one throws a `ConfigError` for what
// the user can fix, and never gives a text that `settings.toml` could not load.

/// The header of a `settings.toml` that wm makes.
public let settingsFileHeader = "# Written by `wm config` and the Settings window. A `wm.config` call in init.lua wins over this file.\n"

/// A value from the command line: `true`, a number, a list (`0.3,0.5` or `[\"a\", \"b\"]`), or a string.
public func settingsValue(fromText text: String) throws -> SettingsValue {
    let text = text.trimmingCharacters(in: .whitespaces)
    if text.hasPrefix("[") {
        do {
            guard case .entry(_, let value)? = try scanSettings("value = \(text)").first?.kind else { throw ConfigError(message: "'\(text)' is not a list") }
            return value
        } catch let error as TomlError {
            throw ConfigError(message: "'\(text)' is not a list: \(error.message)")
        }
    }
    if text == "true" { return .scalar(.bool(true)) }
    if text == "false" { return .scalar(.bool(false)) }
    if let scalar = plainNumber(text) { return .scalar(scalar) }
    let parts = text.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    if parts.count > 1 {
        let numbers = parts.compactMap(plainNumber)
        if numbers.count == parts.count { return .list(numbers) }
    }
    return .scalar(.string(text))
}

private func plainNumber(_ text: String) -> TomlValue? {
    if let number = Int(text) { return .int(number) }
    if !text.isEmpty, text.allSatisfy({ "0123456789+-.eE".contains($0) }), let number = Double(text), number.isFinite { return .double(number) }
    return nil
}

/// `gaps.inner` as `["gaps", "inner"]`.
public func settingsKeyPath(_ key: String) throws -> [String] {
    let path = key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard !path.isEmpty, path.allSatisfy(isBareKey) else {
        throw ConfigError(message: "'\(key)' is not a setting name like gaps.inner")
    }
    guard !["rule", "workspace"].contains(path[0]) else {
        throw ConfigError(message: "'\(key)' is not a setting: use `wm rules` and `wm workspaces`")
    }
    return path
}

/// `text` after an edit of `old`. A name of `wm.layout` that the file had already stays, and a new word for a layout must be
/// built-in: init.lua does not run here, so nothing else would find a typing error.
private func checked(_ text: String, old: String) throws -> String {
    do {
        let document = try parseSettings(text), known = try parseSettings(old).layoutNames
        do { try document.validate(scripts: known) } catch let error as ConfigError {
            // The rest of the file is fine: only a word for a layout is not known here.
            guard (try? document.validate(scripts: document.layoutNames)) != nil else { throw error }
            throw ConfigError(message: error.message + ". Write a name of wm.layout in \(settingsFileName) by hand")
        }
    } catch let error as TomlError {
        throw ConfigError(message: "\(settingsFileName) \(error)")
    }
    return text
}

public enum SettingsCommands {
    // MARK: config

    /// `wm config set <key> <value>`.
    public static func configSet(_ text: String, key: String, value: String) throws -> String {
        try checked(SettingsEditor.set(text, path: settingsKeyPath(key), value: settingsValue(fromText: value)), old: text)
    }

    /// `wm config reset <key>`: the key, or every key under a table (`gaps`). `removed` lists what went.
    public static func configReset(_ text: String, key: String) throws -> (text: String, removed: [String]) {
        _ = try settingsKeyPath(key)
        let document: SettingsDocument
        do { document = try parseSettings(text) } catch let error as TomlError {
            throw ConfigError(message: "\(settingsFileName) \(error)")
        }
        let removed = document.configKeys.filter { $0 == key || $0.hasPrefix(key + ".") }
        var result = text
        for item in removed { result = try SettingsEditor.reset(result, path: item.split(separator: ".").map(String.init)) }
        return (result, removed)
    }

    public struct Entry: Equatable, Sendable {
        public var key: String
        public var value: LuaValue
        /// `settings.toml` or `init.lua`.
        public var source: String
    }

    /// Every setting that something sets, with where it comes from. `init.lua` wins over `settings.toml`. A setting that
    /// nothing sets is at its default and is not here.
    public static func entries(_ provenance: ConfigProvenance) -> [Entry] {
        var found: [String: Entry] = [:]
        for (key, value) in flattenConfigValues(.table(provenance.file)) { found[key] = Entry(key: key, value: value, source: settingsFileName) }
        for (key, value) in flattenConfigValues(.table(provenance.lua)) { found[key] = Entry(key: key, value: value, source: "init.lua") }
        return found.values.sorted { $0.key < $1.key }
    }

    // MARK: rules

    static let ruleMatchKeys = ["app", "title", "role", "subrole", "identifier"]
    private static let ruleActionKeys = ["float", "workspace", "layout", "monitor", "center", "maximize", "focus", "width", "size", "dim", "dynamic", "stop"]

    /// The keys of a `[[rule]]` from the words of `wm rules add`.
    public static func ruleEntries(_ words: [String]) throws -> [(key: String, value: SettingsValue)] {
        var values: [String: SettingsValue] = [:]
        var rest = words[...]
        let withValue: Set<String> = ["app", "title", "role", "subrole", "identifier", "name", "workspace", "layout", "monitor", "width", "size"]
        let flags: [String: [(String, SettingsValue)]] = [
            "float": [("float", .scalar(.bool(true)))], "tile": [("float", .scalar(.bool(false)))], "center": [("center", .scalar(.bool(true)))],
            "maximize": [("maximize", .scalar(.bool(true)))], "focus": [("focus", .scalar(.bool(true)))], "no-focus": [("focus", .scalar(.bool(false)))],
            "dynamic": [("dynamic", .scalar(.bool(true)))],
        ]
        while let word = rest.popFirst() {
            guard word.hasPrefix("--") else { throw ConfigError(message: "unexpected '\(word)': options start with --") }
            var name = String(word.dropFirst(2))
            var inline: String?
            if let equals = name.firstIndex(of: "=") {
                inline = String(name[name.index(after: equals)...])
                name = String(name[..<equals])
            }
            if let entries = flags[name], inline == nil {
                for (key, value) in entries { values[key] = value }
            } else if withValue.contains(name) {
                guard let given = inline ?? rest.popFirst(), !given.hasPrefix("--") else { throw ConfigError(message: "--\(name) needs a value") }
                switch name {
                case "workspace", "monitor": values[name] = .scalar(.string(given))
                case "width": values[name] = try .scalar(.double(number(given, for: name)))
                case "size":
                    let parts = given.split(separator: ",").map { Double($0) }
                    guard parts.count == 2, let width = parts[0], let height = parts[1] else { throw ConfigError(message: "--size needs <width>,<height>, like 0.5,0.5") }
                    values[name] = .list([.double(width), .double(height)])
                default: values[name] = .scalar(.string(given))
                }
            } else {
                throw ConfigError(message: "unknown option --\(name)")
            }
        }
        guard ruleMatchKeys.contains(where: { values[$0] != nil }) else {
            throw ConfigError(message: "a rule needs --app, --title, --role, --subrole or --identifier")
        }
        guard ruleActionKeys.contains(where: { values[$0] != nil }) else {
            throw ConfigError(message: "a rule needs an action, like --workspace 3, --float or --tile")
        }
        return (ruleMatchKeys + ["name"] + ruleActionKeys).compactMap { key in values[key].map { (key, $0) } }
    }

    private static func number(_ text: String, for option: String) throws -> Double {
        guard let value = Double(text), value.isFinite else { throw ConfigError(message: "--\(option) needs a number") }
        return value
    }

    /// `wm rules add`. A rule with the same matches changes in place, so a second `--workspace` replaces the first.
    public static func addRule(_ text: String, entries: [(key: String, value: SettingsValue)]) throws -> (text: String, number: Int, updated: Bool) {
        let document = try parse(text)
        let match = entries.filter { ruleMatchKeys.contains($0.key) }
        let existing = document.rules.firstIndex { rule in
            guard case .table(let table) = rule.spec else { return false }
            let keys = ruleMatchKeys.filter { table[$0] != nil }
            return keys == match.map(\.key) && match.allSatisfy { table[$0.key] == $0.value.luaValue }
        }
        guard let existing else {
            let result = try checked(SettingsEditor.appendBlock(text, kind: "rule", entries: entries), old: text)
            return (result, document.rules.count + 1, false)
        }
        var result = text
        for entry in entries where !ruleMatchKeys.contains(entry.key) {
            result = try SettingsEditor.setBlockKey(result, kind: "rule", index: existing, key: entry.key, value: entry.value)
        }
        return (try checked(result, old: text), existing + 1, true)
    }

    /// An app dropped on a card of the Settings window: its rule (the rule that matches only the app) sends the app to `workspace`, or
    /// floats it when `workspace` is `nil`. The other action of that rule goes, so an app is on one card. Rules with a title or
    /// another match are not touched.
    public static func routeApp(_ text: String, bundleID: String, workspace: String?) throws -> String {
        let words = ["--app", bundleID] + (workspace.map { ["--workspace", $0] } ?? ["--float"])
        let result = try addRule(text, entries: ruleEntries(words))
        return try checked(SettingsEditor.removeBlockKey(result.text, kind: "rule", index: result.number - 1, key: workspace == nil ? "workspace" : "float"), old: text)
    }

    /// `wm rules remove <number>`, the number that `wm rules list` shows.
    public static func removeRule(_ text: String, number: Int) throws -> String {
        let count = try parse(text).rules.count
        guard (1...max(count, 1)).contains(number), count > 0 else {
            throw ConfigError(message: count == 0 ? "settings.toml has no rules" : "there is no rule \(number): the rules are 1 to \(count)")
        }
        return try checked(SettingsEditor.removeBlock(text, kind: "rule", index: number - 1), old: text)
    }

    /// `wm rules remove --app <name>`: every rule of the file that matches this app. `removed` is how many went.
    public static func removeRules(_ text: String, app: String) throws -> (text: String, removed: Int) {
        var result = text
        var removed = 0
        while let index = try parse(result).rules.firstIndex(where: { rule in
            guard case .table(let table) = rule.spec, case .string(let name)? = table["app"] else { return false }
            return name.caseInsensitiveCompare(app) == .orderedSame
        }) {
            result = try SettingsEditor.removeBlock(result, kind: "rule", index: index)
            removed += 1
        }
        return (try checked(result, old: text), removed)
    }

    /// A rule as two short texts: what it matches and what it does.
    public static func describe(rule spec: LuaValue) -> (match: String, actions: String) {
        guard case .table(let table) = spec else { return ("", "") }
        func text(_ key: String) -> String { table[key].map { displayText($0) } ?? "" }
        let match = ruleMatchKeys.filter { table[$0] != nil }.map { "\($0)=\(text($0))" }.joined(separator: " ")
        let actions = (ruleActionKeys + ["run"]).filter { table[$0] != nil }.map { "\($0)=\(text($0))" }.joined(separator: " ")
        return (match, actions)
    }

    // MARK: workspaces

    /// `key` of the `[[workspace]]` named `name`: set to `value`, or removed when it is `nil`. A workspace with nothing left but
    /// its name goes away.
    public static func setWorkspace(_ text: String, name: String, key: String, value: SettingsValue?) throws -> String {
        let document = try parse(text)
        let index = document.workspaces.firstIndex { $0.name == name }
        var result = text
        if let value {
            if let index {
                result = try SettingsEditor.setBlockKey(text, kind: "workspace", index: index, key: key, value: value)
            } else {
                result = try SettingsEditor.appendBlock(text, kind: "workspace", entries: [("name", .scalar(.string(name))), (key, value)])
            }
        } else if let index {
            result = try SettingsEditor.removeBlockKey(text, kind: "workspace", index: index, key: key)
            if case .table(let spec) = try parse(result).workspaces[index].spec, spec.isEmpty {
                result = try SettingsEditor.removeBlock(result, kind: "workspace", index: index)
            }
        }
        return try checked(result, old: text)
    }

    /// `wm workspaces clear <name>`: the whole `[[workspace]]`. `false` when the file has none of this name.
    public static func clearWorkspace(_ text: String, name: String) throws -> (text: String, found: Bool) {
        guard let index = try parse(text).workspaces.firstIndex(where: { $0.name == name }) else { return (text, false) }
        return (try checked(SettingsEditor.removeBlock(text, kind: "workspace", index: index), old: text), true)
    }

    private static func parse(_ text: String) throws -> SettingsDocument {
        do { return try parseSettings(text) } catch let error as TomlError {
            throw ConfigError(message: "\(settingsFileName) \(error)")
        }
    }
}

/// The dotted path and the value of each leaf of a table. A list is a leaf.
public func flattenConfigValues(_ value: LuaValue, prefix: String = "") -> [(String, LuaValue)] {
    guard case .table(let table) = value else { return prefix.isEmpty ? [] : [(prefix, value)] }
    return table.keys.sorted().flatMap { key -> [(String, LuaValue)] in
        let path = prefix.isEmpty ? key : prefix + "." + key
        guard let inner = table[key] else { return [] }
        if case .table(let nested) = inner { return nested.isEmpty ? [] : flattenConfigValues(inner, prefix: path) }
        return [(path, inner)]
    }
}

/// `a` with the values of `b` over it, table by table.
public func mergeConfigValues(_ a: [String: LuaValue], _ b: [String: LuaValue]) -> [String: LuaValue] {
    var result = a
    for (key, value) in b {
        if case .table(let new) = value, case .table(let old)? = result[key] {
            result[key] = .table(mergeConfigValues(old, new))
        } else {
            result[key] = value
        }
    }
    return result
}

/// A value as one line of text: a string as it is, a list as `[a, b]`.
public func displayText(_ value: LuaValue) -> String {
    switch value {
    case .nil: "nil"
    case .bool(let flag): flag ? "true" : "false"
    case .number(let number): number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)
    case .string(let text): text
    case .array(let items): "[" + items.map(displayText).joined(separator: ", ") + "]"
    case .table(let table): "{" + table.keys.sorted().map { "\($0)=\(displayText(table[$0]!))" }.joined(separator: ", ") + "}"
    }
}

extension LuaValue {
    /// For `JSONSerialization`.
    public var jsonObject: Any {
        switch self {
        case .nil: NSNull()
        case .bool(let flag): flag
        case .number(let number): number == number.rounded() && abs(number) < 1e15 ? Int(number) : number
        case .string(let text): text
        case .array(let items): items.map(\.jsonObject)
        case .table(let table): table.mapValues(\.jsonObject)
        }
    }
}
